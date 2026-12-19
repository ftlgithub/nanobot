"""Driver subprocess execution and the single-task slot.

The WebUI never parses human log text: it runs install-stack.sh in --driver
mode and decodes the NDJSON protocol (ADR-0001). Only detect and validate run
in this ticket; the install/uninstall task grows on the same slot and decoder.
"""

import json
import subprocess
import threading

PROTOCOL_VERSION = 1
DRIVER_TIMEOUT = 120.0
MAX_FIELD_LENGTH = 4096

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
)
FIELD_NAMES = frozenset(name for name, _ in FIELD_FLAGS)
PORT_FIELDS = frozenset({"gw_port", "ws_port", "tts_port", "asr_port", "asr_gpu"})
COMPONENT_VALUES = ("main", "extras", "tts", "asr")
ENUM_VALUES = {
    "resident_mode": ("pm2", "manual"),
    "lan_mode": ("on", "off"),
}


class FieldError(ValueError):
    """A client form value that does not pass the HTTP boundary allowlist."""


class DriverError(RuntimeError):
    """The driver could not run or broke the NDJSON protocol."""


def clean_fields(payload):
    """Validate client form values before they become argv elements."""
    if not isinstance(payload, dict):
        raise FieldError("字段必须是 JSON 对象")
    clean = {}
    for name, value in payload.items():
        if name not in FIELD_NAMES:
            raise FieldError("未知字段：%s" % name)
        if isinstance(value, bool) or not isinstance(value, (str, int)):
            raise FieldError("字段 %s 的值必须是字符串或整数" % name)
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


class TaskSlot:
    """One driver operation at a time.

    Ticket 05 runs short detect/validate calls through it; the install task
    (ticket 07) acquires the same slot, so a second start already answers 409.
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
    return {"action": action, "rc": rc, "items": items, "components": components, "fields": fields}


class Driver:
    """Runs install-stack.sh in --driver mode with an argv array."""

    def __init__(self, binary, timeout=DRIVER_TIMEOUT):
        self._binary = binary
        self._timeout = timeout

    def run(self, action, fields=None):
        argv = [self._binary, "--driver", "--action", action]
        if action == "validate":
            for name, flag in FIELD_FLAGS:
                value = (fields or {}).get(name)
                if value:
                    argv.extend((flag, value))
        try:
            proc = subprocess.run(
                argv,
                capture_output=True,
                text=True,
                timeout=self._timeout,
                check=False,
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
