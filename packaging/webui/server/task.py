"""Driver subprocess execution and the single-task slot.

The WebUI never parses human log text: it runs install-stack.sh in --driver
mode and decodes the NDJSON protocol (ADR-0001). Detect and validate run as
short calls; install and uninstall share the same single-task slot and the
streaming runner below.
"""

import collections
import json
import os
import secrets
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from typing import Optional

PROTOCOL_VERSION = 1
DRIVER_TIMEOUT = 120.0
MAX_FIELD_LENGTH = 4096
SHUTDOWN_GRACE = 4.0
LOG_TAIL_LINES = 100

# Form field -> install-stack.sh flag. The server compiles argv from this table
# and never passes a client string through a shell.
FIELD_FLAGS = (
    ("prefix", "--prefix"),
    ("data_dir", "--data-dir"),
    ("gw_port", "--gw-port"),
    ("ws_port", "--ws-port"),
    ("tts_dir", "--tts-dir"),
    ("tts_port", "--tts-port"),
    ("tts_host", "--tts-host"),
    ("asr_dir", "--asr-dir"),
    ("asr_model_dir", "--asr-model-dir"),
    ("asr_gpu", "--asr-gpu"),
    ("asr_port", "--asr-port"),
    ("resident_mode", "--resident"),
    ("lan_mode", "--lan"),
    ("components", "--components"),
    ("model_api_base", "--model-api-base"),
    ("model_id", "--model-id"),
)
FIELD_NAMES = frozenset(name for name, _ in FIELD_FLAGS)
MODEL_API_KEY_FIELD = "model_api_key"
ALLOWED_FIELD_NAMES = FIELD_NAMES | frozenset({MODEL_API_KEY_FIELD})
MODEL_API_KEY_ENV = "NANOBOT_MODEL_API_KEY"
PORT_FIELDS = frozenset({"gw_port", "ws_port", "tts_port", "asr_port", "asr_gpu"})
COMPONENT_VALUES = ("main", "extras", "tts", "asr")
UNINSTALL_COMPONENT_VALUES = ("gateway", "tts", "stt", "asr")
UNINSTALL_BOOLEAN_FIELDS = frozenset({"purge", "purge_data", "data_confirm"})
UNINSTALL_FIELD_NAMES = frozenset({"components"} | UNINSTALL_BOOLEAN_FIELDS)
ENUM_VALUES = {
    "resident_mode": ("pm2", "manual"),
    "lan_mode": ("on", "off"),
}
STEP_STATES = frozenset({"pending", "running", "done", "already_ready", "failed", "skipped", "aborted"})
TERMINAL_STEP_STATES = frozenset({"done", "already_ready", "skipped", "aborted"})
EXTENSION_KEYS = ("gateway", "tts", "client_id")
ADDRESS_KEYS = ("gateway", "health", "tts", "asr")
MODEL_RESULT_STR_KEYS = ("provider", "preset", "model", "api_base", "config_path")


class FieldError(ValueError):
    """A client form value that does not pass the HTTP boundary allowlist."""


class DriverError(RuntimeError):
    """The driver could not run or broke the NDJSON protocol."""


class TaskConflict(RuntimeError):
    """A task action does not fit the current task state."""


class TaskNotFound(LookupError):
    """No task exists yet."""


class LogOffsetError(ValueError):
    """The log offset is malformed or beyond the buffered log."""


class ReportNotFound(LookupError):
    """The current task has not produced a readable report."""


def clean_model_api_key(value, field=MODEL_API_KEY_FIELD):
    """Validate a model API key without letting it enter argv or snapshots."""
    if isinstance(value, bool) or not isinstance(value, (str, int)):
        raise FieldError("字段 %s 的值必须是字符串或整数" % field)
    text = str(value)
    if not text:
        return ""
    if len(text) > MAX_FIELD_LENGTH:
        raise FieldError("字段 %s 过长" % field)
    if any(ord(char) < 32 or ord(char) == 127 for char in text):
        raise FieldError("字段 %s 含有控制字符" % field)
    return text.strip()


def model_api_key_from(payload):
    if not isinstance(payload, dict) or MODEL_API_KEY_FIELD not in payload:
        return None
    key = clean_model_api_key(payload[MODEL_API_KEY_FIELD])
    return key or None


def clean_fields(payload):
    """Validate client form values before they become argv elements."""
    if not isinstance(payload, dict):
        raise FieldError("字段必须是 JSON 对象")
    clean = {}
    for name, value in payload.items():
        if name not in ALLOWED_FIELD_NAMES:
            raise FieldError("未知字段：%s" % name)
        if isinstance(value, bool) or not isinstance(value, (str, int)):
            raise FieldError("字段 %s 的值必须是字符串或整数" % name)
        if name == MODEL_API_KEY_FIELD:
            clean_model_api_key(value)
            continue
        text = str(value)
        if not text:
            continue
        if len(text) > MAX_FIELD_LENGTH:
            raise FieldError("字段 %s 过长" % name)
        if any(ord(char) < 32 or ord(char) == 127 for char in text):
            raise FieldError("字段 %s 含有控制字符" % name)
        if text.startswith("-"):
            raise FieldError("字段 %s 不能以 - 开头" % name)
        if name in PORT_FIELDS and not text.isdigit():
            raise FieldError("字段 %s 必须是数字" % name)
        if name == "components":
            parts = text.split(",")
            if len(parts) != len(set(parts)) or any(part not in COMPONENT_VALUES for part in parts):
                raise FieldError(
                    "字段 components 只允许 %s，逗号分隔且不重复" % ",".join(COMPONENT_VALUES)
                )
        allowed = ENUM_VALUES.get(name)
        if allowed is not None and text not in allowed:
            raise FieldError("字段 %s 只允许 %s" % (name, "|".join(allowed)))
        clean[name] = text
    return clean


def build_argv(binary, action, fields=None):
    """Build the driver argv array from validated fields."""
    argv = [binary, "--driver", "--action", action]
    for name, flag in FIELD_FLAGS:
        value = (fields or {}).get(name)
        if value not in (None, ""):
            argv.extend((flag, str(value)))
    return argv


def clean_uninstall_fields(payload):
    """Validate uninstall choices: component enums and booleans only, never paths."""
    if not isinstance(payload, dict):
        raise FieldError("字段必须是 JSON 对象")
    clean = {}
    for name, value in payload.items():
        if name not in UNINSTALL_FIELD_NAMES:
            raise FieldError("未知字段：%s" % name)
        if name == "components":
            if not isinstance(value, str):
                raise FieldError("字段 components 必须是字符串")
            if value:
                parts = value.split(",")
                if len(parts) != len(set(parts)) or any(
                    part not in UNINSTALL_COMPONENT_VALUES for part in parts
                ):
                    raise FieldError(
                        "字段 components 只允许 %s，逗号分隔且不重复"
                        % ",".join(UNINSTALL_COMPONENT_VALUES)
                    )
            clean[name] = value
        else:
            if not isinstance(value, bool):
                raise FieldError("字段 %s 必须是布尔值" % name)
            clean[name] = value
    return clean


def build_uninstall_argv(binary, keep=(), purge=False, purge_data=False, report_dir=None):
    """Build the uninstall driver argv from server-held enums and booleans."""
    argv = [binary, "--driver", "--action", "uninstall"]
    kept = [name for name in UNINSTALL_COMPONENT_VALUES if name in keep]
    if kept:
        argv.extend(("--keep", ",".join(kept)))
    if purge or purge_data:
        argv.append("--purge")
    if purge_data:
        argv.append("--purge-data")
    if report_dir:
        argv.extend(("--report-dir", report_dir))
    return argv


def uninstall_targets(environ=None, isfile=None):
    """Display-only mirror of the uninstall targets the driver defaults to.

    The driver owns the real deletion and ignores client paths; this mirrors
    install-stack.sh's init_defaults and name defaults so the summary can show
    the absolute paths the uninstall run will act on. Session form paths are
    never accepted here, so the client cannot steer deletion targets.
    """
    env = os.environ if environ is None else environ
    exists = os.path.isfile if isfile is None else isfile
    home = env.get("HOME") or os.path.expanduser("~")
    prefix = os.path.join(home, "dct-ai")
    if exists(os.path.join(prefix, "data", "config.json")):
        data_dir = os.path.join(prefix, "data")
    elif exists(os.path.join(home, ".nanobot", "config.json")):
        data_dir = os.path.join(home, ".nanobot")
    else:
        data_dir = os.path.join(prefix, "data")
    namespace = env.get("PM2_NS") or "nanobot"
    pm2 = {
        "gateway": namespace + "-gateway",
        "tts": env.get("TTS_NAME") or namespace + "-tts",
        "stt": env.get("STT_NAME") or namespace + "-stt",
    }
    return {
        "prefix": prefix,
        "data_dir": data_dir,
        "tts_dir": env.get("TTS_DIR") or "/opt/nanobot-tts-linux-x64-metax-v0.4.2",
        "stt_dir": env.get("STT_DIR") or "/opt/nanobot-stt",
        "asr_dir": env.get("ASR_DIR") or "/opt/nanobot-asr-linux-x64-metax-v0.4.2",
        "pm2": pm2,
        "units": {key: name + ".service" for key, name in pm2.items()},
        "container": "qwen3-asr",
    }


class TaskSlot:
    """One driver operation at a time.

    Detect/validate hold it for the duration of their short call; the install
    task holds the same slot while its driver subprocess runs, so a second
    start while it runs answers 409.
    """

    def __init__(self):
        self._lock = threading.Lock()
        self._busy = False

    def acquire(self):
        with self._lock:
            if self._busy:
                return False
            self._busy = True
            return True

    def release(self):
        with self._lock:
            self._busy = False


def decode_events(stdout, action, returncode=0):
    """Turn driver NDJSON lines into the structured result the WebUI stores."""
    hello = None
    end = None
    items = []
    components = []
    fields = []
    defaults = {}
    for number, line in enumerate(stdout.splitlines(), 1):
        line = line.strip()
        if not line:
            continue
        if end is not None:
            raise DriverError("驱动在 end 之后还有输出（第 %d 行）" % number)
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            raise DriverError("驱动第 %d 行不是合法 JSON" % number) from None
        if not isinstance(event, dict) or event.get("v") != PROTOCOL_VERSION:
            raise DriverError("驱动第 %d 行协议版本不符" % number)
        kind = event.get("type")
        if hello is None:
            if kind != "hello":
                raise DriverError("驱动首行不是 hello")
            if event.get("action") not in (None, action):
                raise DriverError("驱动 hello 的 action 不符")
            hello = event
        elif kind == "end":
            end = event
        elif kind == "items":
            item = {key: event.get(key, "") for key in ("id", "label", "value", "state", "reason")}
            if "component" in event:
                item["component"] = event["component"]
            items.append(item)
        elif kind == "components":
            components.append(
                {"id": event.get("id", ""), "ok": bool(event.get("ok")), "reason": event.get("reason", "")}
            )
        elif kind == "field":
            fields.append(
                {"field": event.get("field", ""), "ok": bool(event.get("ok")), "reason": event.get("reason", "")}
            )
        elif kind == "defaults":
            raw_defaults = event.get("defaults")
            if not isinstance(raw_defaults, dict):
                raise DriverError("驱动第 %d 行 defaults 不是对象" % number)
            defaults = {
                str(key): "" if value is None else str(value)
                for key, value in raw_defaults.items()
                if isinstance(key, str) and isinstance(value, (str, int, float))
            }
        elif kind in ("plan", "step", "log", "result"):
            # Valid v1 events that only the install/uninstall task produces.
            continue
        else:
            raise DriverError("驱动第 %d 行事件类型未知：%r" % (number, kind))
    if hello is None:
        raise DriverError("驱动没有输出 hello")
    if end is None:
        raise DriverError("驱动没有输出 end")
    try:
        rc = int(end.get("rc", returncode))
    except (TypeError, ValueError):
        raise DriverError("驱动 end 的 rc 不是整数") from None
    return {
        "action": action,
        "rc": rc,
        "items": items,
        "components": components,
        "fields": fields,
        "defaults": defaults,
    }


class Driver:
    """Runs install-stack.sh in --driver mode with an argv array."""

    def __init__(self, binary, timeout=DRIVER_TIMEOUT):
        self._binary = binary
        self._timeout = timeout

    def run(self, action, fields=None):
        argv = build_argv(self._binary, action, fields if action == "validate" else None)
        return self._run_argv(argv, action)

    def detect_uninstall(self):
        """Read installed stack components without deleting anything.

        The uninstall action reports detected components before it would run
        any step; keeping every component and leaving purge off means there is
        no step to run, so the probe only answers what is installed.
        """
        probe_dir = tempfile.mkdtemp(prefix="installer-detect-")
        try:
            argv = build_uninstall_argv(
                self._binary,
                keep=UNINSTALL_COMPONENT_VALUES,
                report_dir=probe_dir,
            )
            env = dict(os.environ, INSTALL_STACK_LOG=os.path.join(probe_dir, "detect.log"))
            result = self._run_argv(argv, "uninstall", env=env)
        finally:
            shutil.rmtree(probe_dir, ignore_errors=True)
        if result["rc"] != 0:
            raise DriverError("卸载检测失败（rc=%s）" % result["rc"])
        return result

    def _run_argv(self, argv, action, env=None):
        try:
            proc = subprocess.run(
                argv,
                capture_output=True,
                text=True,
                timeout=self._timeout,
                check=False,
                env=env,
            )
        except subprocess.TimeoutExpired:
            raise DriverError("驱动超时（%.0f 秒）" % self._timeout) from None
        except OSError as exc:
            raise DriverError("无法运行驱动脚本：%s" % exc) from exc
        try:
            return decode_events(proc.stdout, action, proc.returncode)
        except DriverError as exc:
            detail = (proc.stderr or "").strip()
            if detail:
                raise DriverError("%s；stderr: %s" % (exc, detail[:800])) from None
            raise


def _text(value):
    return "" if value is None else str(value)


def _decode_model_result(raw):
    if not isinstance(raw, dict):
        return {"configured": False, **{key: "" for key in MODEL_RESULT_STR_KEYS}}
    return {
        "configured": raw.get("configured") is True,
        **{key: _text(raw.get(key)) for key in MODEL_RESULT_STR_KEYS},
    }


def _string_list(value):
    if not isinstance(value, list):
        return []
    out = []
    for item in value:
        if isinstance(item, str) and item:
            out.append(item)
    return out


def _descendant_pids(root_pid):
    """Best-effort child pid walk using POSIX ps; empty when ps is missing."""
    try:
        output = subprocess.run(
            ["ps", "-eo", "pid=,ppid="],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    children = {}
    for line in output.splitlines():
        parts = line.split()
        if len(parts) != 2:
            continue
        try:
            pid, ppid = int(parts[0]), int(parts[1])
        except ValueError:
            continue
        children.setdefault(ppid, []).append(pid)
    found = []
    stack = [root_pid]
    seen = {root_pid}
    while stack:
        parent = stack.pop()
        for child in children.get(parent, []):
            if child in seen:
                continue
            seen.add(child)
            found.append(child)
            stack.append(child)
    return found


def _kill_pids(pids, sig):
    me = os.getpid()
    for pid in pids:
        if pid <= 1 or pid == me:
            continue
        try:
            os.kill(pid, sig)
        except OSError:
            pass


class TaskRunner:
    """Runs one install task subprocess and keeps its observable state.

    All state transitions happen under one re-entrant lock so snapshots and the
    log file are always at a consistent line boundary. The subprocess is
    started in its own session/process group; abort sends the protocol command
    and shutdown falls back to killing that process tree.
    """

    def __init__(self, binary, slot, on_finish=None):
        self._binary = binary
        self._slot = slot
        self._on_finish = on_finish
        self._lock = threading.RLock()
        self._task = None
        self._sequence = 0

    # ------------------------------------------------------------ lifecycle
    def start_install(self, fields=None, model_api_key=None):
        argv = build_argv(self._binary, "install", fields)
        env = dict(os.environ)
        env.pop(MODEL_API_KEY_ENV, None)
        if isinstance(model_api_key, str) and model_api_key.strip():
            env[MODEL_API_KEY_ENV] = model_api_key.strip()
        return self._start("install", argv, env=env)

    def start_uninstall(self, keep=(), purge=False, purge_data=False):
        argv = build_uninstall_argv(self._binary, keep=keep, purge=purge, purge_data=purge_data)
        return self._start("uninstall", argv)

    def _start(self, kind, argv, env=None):
        with self._lock:
            if self._task is not None:
                raise TaskConflict("已有任务在执行，请等待完成")
            if not self._slot.acquire():
                raise TaskConflict("已有任务在执行，请等待完成")
        log_stream = None
        tmpdir = None
        try:
            tmpdir = tempfile.mkdtemp(prefix="installer-task-")
            log_path = os.path.join(tmpdir, "task.log")
            fd = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            log_stream = os.fdopen(fd, "wb", buffering=0)
            try:
                proc = subprocess.Popen(
                    argv,
                    stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    bufsize=1,
                    start_new_session=True,
                    env=env,
                )
            except OSError as exc:
                raise DriverError("无法运行驱动脚本：%s" % exc) from exc
        except Exception:
            if log_stream is not None:
                try:
                    log_stream.close()
                except OSError:
                    pass
            if tmpdir is not None:
                try:
                    os.remove(os.path.join(tmpdir, "task.log"))
                    os.rmdir(tmpdir)
                except OSError:
                    pass
            self._slot.release()
            raise
        with self._lock:
            self._sequence += 1
            task = _TaskState("task-%d" % self._sequence, kind, proc, log_stream, log_path)
            self._task = task
        worker = threading.Thread(target=self._run, args=(task,), name="install-task", daemon=True)
        task.worker = worker
        worker.start()
        return self.snapshot()

    def snapshot(self):
        with self._lock:
            return self._task.snapshot() if self._task is not None else None

    def is_active(self):
        with self._lock:
            if self._task is None:
                return False
            return self._task.status in ("running", "awaiting")

    def send_command(self, action):
        if action not in ("retry", "skip", "abort"):
            raise TaskConflict("未知任务指令：%s" % action)
        with self._lock:
            task = self._task
            if task is None or task.status not in ("running", "awaiting"):
                raise TaskConflict("当前没有运行中的任务")
            if action in ("retry", "skip") and not (task.status == "awaiting" and task.failed_step):
                raise TaskConflict("当前没有失败的步骤")
            proc = task.proc
            if proc is None or proc.poll() is not None or proc.stdin is None:
                raise TaskConflict("驱动进程已结束")
            try:
                proc.stdin.write(json.dumps({"cmd": action}, ensure_ascii=False, separators=(",", ":")) + "\n")
                proc.stdin.flush()
            except (OSError, ValueError) as exc:
                raise TaskConflict("无法向驱动发送指令：%s" % exc) from exc
            return task.snapshot()

    def shutdown(self):
        """Stop a running task and reap its process tree; safe to call twice."""
        with self._lock:
            task = self._task
            active = task is not None and task.status in ("running", "awaiting")
            proc = task.proc if task is not None else None
            worker = task.worker if task is not None else None
        if active and proc is not None and proc.poll() is None:
            try:
                if proc.stdin is not None and not proc.stdin.closed:
                    proc.stdin.write(json.dumps({"cmd": "abort"}, separators=(",", ":")) + "\n")
                    proc.stdin.flush()
            except (OSError, ValueError):
                pass
            if worker is not None and worker is not threading.current_thread():
                worker.join(timeout=SHUTDOWN_GRACE)
            if worker is not None and worker.is_alive() and proc.poll() is None:
                self._kill_process_tree(proc, term_grace=1.0)
                if worker is not threading.current_thread():
                    worker.join(timeout=3.0)
        with self._lock:
            if task is not None and task.log_open and (worker is None or not worker.is_alive()):
                try:
                    task.log_stream.close()
                except OSError:
                    pass
                task.log_open = False

    # ------------------------------------------------------------ log/report
    def _append_log(self, task, line):
        parts = str(line).splitlines() or [""]
        with self._lock:
            if task.log_open:
                for part in parts:
                    data = (part + "\n").encode("utf-8", "replace")
                    task.log_stream.write(data)
                    task.log_offset += len(data)
                    task.log_tail.append(part)

    def log_chunk(self, offset):
        if isinstance(offset, bool) or not isinstance(offset, int) or offset < 0:
            raise LogOffsetError("offset 必须是非负整数")
        with self._lock:
            task = self._task
            if task is None:
                raise TaskNotFound("当前没有任务")
            if offset > task.log_offset:
                raise LogOffsetError("offset 超出日志长度")
            total = task.log_offset
            try:
                with open(task.log_path, "rb") as handle:
                    handle.seek(offset)
                    data = handle.read(max(0, total - offset))
            except OSError:
                data = b""
            terminal = task.status not in ("running", "awaiting")
        complete_len = len(data)
        if data and not data.endswith(b"\n"):
            marker = data.rfind(b"\n")
            complete_len = marker + 1 if marker >= 0 else 0
        consumed = data[:complete_len]
        lines = consumed.decode("utf-8", "replace").splitlines()
        next_offset = offset + complete_len
        return {
            "offset": offset,
            "next_offset": next_offset,
            "lines": lines,
            "complete": bool(terminal and next_offset >= total),
        }

    def log_text(self):
        with self._lock:
            task = self._task
            if task is None:
                raise TaskNotFound("当前没有任务")
            path = task.log_path
        try:
            with open(path, "rb") as handle:
                return handle.read()
        except OSError:
            return b""

    def report(self):
        with self._lock:
            task = self._task
            if task is None or not task.report_path:
                raise ReportNotFound("报告尚未生成")
            path = task.report_path
        if not os.path.isfile(path):
            raise ReportNotFound("报告文件不存在")
        try:
            with open(path, "rb") as handle:
                data = handle.read()
        except OSError as exc:
            raise ReportNotFound("无法读取报告文件") from exc
        name = os.path.basename(path) or "install-report.md"
        safe = "".join(char for char in name if char.isalnum() or char in "._-") or "install-report.md"
        return data, safe

    # ------------------------------------------------------------ worker
    def _read_stderr(self, task):
        proc = task.proc
        if proc is None or proc.stderr is None:
            return
        try:
            for raw in proc.stderr:
                line = raw.rstrip("\r\n")
                if line:
                    self._append_log(task, line)
        except (OSError, ValueError):
            pass

    def _consume_events(self, task):
        proc = task.proc
        seen_hello = False
        ended = False
        for number, raw in enumerate(proc.stdout, 1):
            line = raw.strip()
            if not line:
                continue
            if ended:
                raise DriverError("驱动在 end 之后还有输出（第 %d 行）" % number)
            try:
                event = json.loads(line)
            except json.JSONDecodeError:
                raise DriverError("驱动第 %d 行不是合法 JSON" % number) from None
            if not isinstance(event, dict) or event.get("v") != PROTOCOL_VERSION:
                raise DriverError("驱动第 %d 行协议版本不符" % number)
            kind = event.get("type")
            if not seen_hello:
                if kind != "hello":
                    raise DriverError("驱动首行不是 hello")
                if event.get("action") not in (None, task.kind):
                    raise DriverError("驱动 hello 的 action 不符")
                seen_hello = True
                continue
            if kind == "plan":
                self._apply_plan(task, event)
            elif kind == "components":
                # Uninstall reports detected components before its plan.
                continue
            elif kind == "step":
                self._apply_step(task, event)
            elif kind == "log":
                self._append_log(task, _text(event.get("line")))
            elif kind == "result":
                self._apply_result(task, event)
            elif kind == "end":
                raw_rc = event.get("rc")
                if isinstance(raw_rc, bool) or not isinstance(raw_rc, (int, str)):
                    raise DriverError("驱动 end 的 rc 不是整数")
                try:
                    rc = int(raw_rc)
                except ValueError:
                    raise DriverError("驱动 end 的 rc 不是整数") from None
                with self._lock:
                    task.end_rc = rc
                ended = True
            else:
                raise DriverError("驱动第 %d 行事件类型未知：%r" % (number, kind))
        if not seen_hello:
            raise DriverError("驱动没有输出 hello")
        if not ended:
            raise DriverError("驱动没有输出 end")

    def _apply_plan(self, task, event):
        steps = event.get("steps")
        if not isinstance(steps, list):
            raise DriverError("plan 的 steps 不是数组")
        built = []
        seen = set()
        for item in steps:
            if not isinstance(item, dict):
                raise DriverError("plan 的步骤不是对象")
            sid = item.get("id")
            if not isinstance(sid, str) or not sid or sid in seen:
                raise DriverError("plan 的步骤 id 无效")
            seen.add(sid)
            built.append(
                {
                    "id": sid,
                    "title": _text(item.get("title") or sid),
                    "detail": _text(item.get("detail")),
                    "state": "pending",
                    "duration_ms": 0,
                }
            )
        with self._lock:
            if task.steps:
                raise DriverError("驱动重复输出 plan")
            task.steps = built

    def _apply_step(self, task, event):
        sid = event.get("id")
        state = event.get("state")
        if not isinstance(sid, str) or not sid:
            raise DriverError("step 缺少 id")
        if state not in STEP_STATES:
            raise DriverError("step 状态未知：%r" % (state,))
        duration = event.get("duration_ms", 0)
        try:
            duration_ms = max(0, int(duration or 0))
        except (TypeError, ValueError):
            raise DriverError("step 的 duration_ms 不是整数") from None
        with self._lock:
            step = next((item for item in task.steps if item["id"] == sid), None)
            if step is None:
                step = {"id": sid, "title": sid, "detail": "", "state": "pending", "duration_ms": 0}
                task.steps.append(step)
            step["state"] = state
            step["duration_ms"] = duration_ms
            if state == "failed":
                task.status = "awaiting"
                task.failed_step = sid
            elif sid == task.failed_step and state != "failed":
                task.failed_step = None
                if task.status == "awaiting":
                    task.status = "running"

    def _apply_result(self, task, event):
        with self._lock:
            if task.result is not None:
                raise DriverError("驱动重复输出 result")
        raw_exit = event.get("exit_code")
        exit_code = None
        if raw_exit is not None:
            try:
                exit_code = int(raw_exit)
            except (TypeError, ValueError):
                raise DriverError("result 的 exit_code 不是整数") from None
        raw_ext = event.get("extension_values")
        extension_values = raw_ext if isinstance(raw_ext, dict) else {}
        raw_addresses = event.get("addresses")
        addresses = raw_addresses if isinstance(raw_addresses, dict) else {}
        result = {
            "exit_code": exit_code,
            "addresses": {
                key: _text(addresses.get(key))
                for key in ADDRESS_KEYS
                if addresses.get(key) not in (None, "")
            },
            "extension_values": {key: _text(extension_values.get(key)) for key in EXTENSION_KEYS},
            "transcript_json": _text(event.get("transcript_json")),
            "kept": _string_list(event.get("kept")),
            "failed": _string_list(event.get("failed")),
            "model": _decode_model_result(event.get("model")),
        }
        with self._lock:
            task.result = result
            if exit_code is not None:
                task.exit_code = exit_code
            task.report_path = _text(event.get("report_path"))
            task.driver_log_path = _text(event.get("log_path"))

    def _read_timeout_wait(self, proc):
        try:
            proc.wait(timeout=5.0)
        except subprocess.TimeoutExpired:
            self._kill_process_tree(proc, term_grace=0.5)
            try:
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                pass

    def _kill_process_tree(self, proc, term_grace=1.0):
        if proc is None:
            return
        descendants = _descendant_pids(proc.pid)
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except OSError:
            pass
        _kill_pids(descendants, signal.SIGTERM)
        deadline = time.monotonic() + term_grace
        while time.monotonic() < deadline:
            if proc.poll() is not None and not any(self._pid_alive(pid) for pid in descendants):
                break
            time.sleep(0.05)
        extra = _descendant_pids(proc.pid)
        descendants = list(dict.fromkeys(descendants + extra))
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
        _kill_pids(descendants, signal.SIGKILL)
        try:
            proc.wait(timeout=2.0)
        except subprocess.TimeoutExpired:
            pass

    @staticmethod
    def _pid_alive(pid):
        try:
            os.kill(pid, 0)
        except OSError:
            return False
        return True

    def _run(self, task):
        proc = task.proc
        stderr_thread = threading.Thread(target=self._read_stderr, args=(task,), daemon=True)
        stderr_thread.start()
        error = None
        try:
            self._consume_events(task)
        except DriverError as exc:
            error = str(exc)
            self._append_log(task, "协议错误：%s" % error)
        except Exception as exc:  # pragma: no cover - unexpected driver/runtime fault
            error = "任务执行失败：%s" % exc
            self._append_log(task, error)
        finished_payload = None
        try:
            if error is not None:
                self._kill_process_tree(proc, term_grace=0.5)
            self._read_timeout_wait(proc)
            stderr_thread.join(timeout=2.0)
            with self._lock:
                task.finished = time.monotonic()
                exit_code = None
                if task.result is not None and task.result.get("exit_code") is not None:
                    exit_code = task.result["exit_code"]
                elif task.end_rc is not None:
                    exit_code = task.end_rc
                elif proc.returncode is not None:
                    exit_code = proc.returncode
                if exit_code is None:
                    exit_code = 1
                if proc.returncode not in (0, None) and exit_code == 0:
                    exit_code = proc.returncode
                if error is not None and exit_code == 0:
                    exit_code = 1
                task.exit_code = exit_code
                if task.result is not None:
                    task.result["exit_code"] = exit_code
                task.error = error
                task.status = "succeeded" if exit_code == 0 and error is None else "failed"
                task.failed_step = None
                for stream in (proc.stdin, proc.stdout, proc.stderr):
                    try:
                        if stream is not None:
                            stream.close()
                    except (OSError, ValueError):
                        pass
                try:
                    task.log_stream.close()
                except OSError:
                    pass
                task.log_open = False
            finished_payload = self.snapshot()
        finally:
            self._slot.release()
        callback = self._on_finish
        if callback is not None and finished_payload is not None:
            try:
                callback(finished_payload)
            except Exception:
                pass


class _TaskState:
    def __init__(self, task_id, kind, proc, log_stream, log_path):
        self.id = task_id
        self.kind = kind
        self.proc = proc
        self.log_stream = log_stream
        self.log_open = True
        self.log_path = log_path
        self.log_offset = 0
        self.log_tail = collections.deque(maxlen=LOG_TAIL_LINES)
        self.status = "running"
        self.steps = []
        self.error = None
        self.exit_code = None
        self.result = None
        self.report_path = ""
        self.driver_log_path = ""
        self.started = time.monotonic()
        self.finished = None
        self.failed_step = None
        self.end_rc = None
        self.worker: Optional[threading.Thread] = None

    def snapshot(self):
        steps = [dict(step) for step in self.steps]
        total = len(steps)
        done = sum(1 for step in steps if step["state"] in TERMINAL_STEP_STATES)
        if total:
            percent = int(round(done * 100 / total))
        else:
            percent = 100 if self.status == "succeeded" else 0
        elapsed = (self.finished or time.monotonic()) - self.started
        result = None
        if self.result is not None:
            result = {
                "exit_code": self.result.get("exit_code"),
                "addresses": dict(self.result.get("addresses", {})),
                "extension_values": dict(self.result.get("extension_values", {})),
                "transcript_json": self.result.get("transcript_json", ""),
                "kept": list(self.result.get("kept", [])),
                "failed": list(self.result.get("failed", [])),
                "model": _decode_model_result(self.result.get("model")),
            }
        return {
            "id": self.id,
            "kind": self.kind,
            "status": self.status,
            "steps": steps,
            "progress": {"done": done, "total": total, "percent": max(0, min(100, percent))},
            "elapsed_ms": max(0, int(elapsed * 1000)),
            "log_offset": self.log_offset,
            "log_tail": list(self.log_tail),
            "exit_code": self.exit_code,
            "failed_step": self.failed_step,
            "result": result,
            "error": self.error,
        }
