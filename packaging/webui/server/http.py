"""HTTP surface for the installer WebUI.

Owns routing, static files with a path guard, and the trust checks on
state-changing requests (Content-Type, Origin, Host, Sec-Fetch-Site). Auth,
page state and the driver subprocess live in their own modules.
"""

import http.cookies
import http.server
import ipaddress
import json
import os
import sys
import threading
import time
import urllib.parse
from typing import Protocol, cast

from .auth import Auth, COOKIE_NAME
from .state import PageState
from .task import (
    FIELD_NAMES,
    Driver,
    DriverError,
    FieldError,
    LogOffsetError,
    ReportNotFound,
    TaskConflict,
    TaskNotFound,
    TaskRunner,
    TaskSlot,
    clean_fields,
    clean_model_api_key,
    clean_uninstall_fields,
    model_api_key_from,
    uninstall_targets,
)

SECURITY_HEADERS = {
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "Content-Security-Policy": "default-src 'self'",
}

CONTENT_TYPES = {
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".json": "application/json; charset=utf-8",
    ".svg": "image/svg+xml",
    ".png": "image/png",
    ".ico": "image/x-icon",
}

# Fixed page for an invalid, already used, or missing session. It never
# echoes the token or distinguishes the reason.
ERROR_PAGE = """<!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><title>安装向导</title></head>
<body>
<h1>链接无效或已过期</h1>
<p>请到服务器终端查看最新的访问地址。</p>
</body>
</html>
"""

MAX_BODY = 64 * 1024
DIR_LIST_LIMIT = 500


class DirListError(ValueError):
    """A directory browsing request that cannot be fulfilled safely."""


class ModelRequestError(ValueError):
    """A model-config request that failed boundary validation."""

    def __init__(self, code, message):
        super().__init__(message)
        self.code = code
        self.message = message


def _model_data_dir(payload):
    if not isinstance(payload, dict):
        raise ModelRequestError("bad_json", "请求体必须是 JSON 对象")
    raw = payload.get("data_dir")
    if raw is None or raw == "":
        return None
    if not isinstance(raw, str):
        raise ModelRequestError("bad_path", "数据目录必须是文本")
    if "\x00" in raw:
        raise ModelRequestError("bad_path", "路径不合法")
    if not os.path.isabs(raw):
        raise ModelRequestError("bad_path", "数据目录必须是绝对路径")
    if ".." in raw.split("/"):
        raise ModelRequestError("bad_path", "路径不合法")
    return raw


def _read_existing_api_key(source, provider):
    if not isinstance(source, str) or not source or not isinstance(provider, str) or not provider:
        return None
    try:
        with open(source, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    providers = data.get("providers")
    if not isinstance(providers, dict):
        return None
    entry = providers.get(provider)
    if not isinstance(entry, dict):
        return None
    key = entry.get("apiKey")
    if key is None:
        key = entry.get("api_key")
    if isinstance(key, str) and key.strip():
        return key.strip()
    return None


def _home_dir():
    home = os.environ.get("HOME") or os.path.expanduser("~")
    return os.path.realpath(home)


def list_dirs(raw_path):
    """Return one directory level: names/paths only, never file contents.

    Absolute paths are allowed (install targets live under /opt, /data, ...).
    Relative paths, NUL bytes and ``..`` segments are rejected; the resolved
    path must be an existing, readable directory. Errors carry a short Chinese
    reason and never echo the raw path.
    """
    raw = "" if raw_path is None else str(raw_path)
    if raw == "":
        raw = _home_dir()
    if "\x00" in raw:
        raise DirListError("路径不合法")
    if not os.path.isabs(raw):
        raise DirListError("路径必须是绝对路径")
    if ".." in raw.split("/"):
        raise DirListError("路径不合法")
    real = os.path.realpath(raw)
    if not os.path.exists(real):
        raise DirListError("目录不存在")
    if not os.path.isdir(real):
        raise DirListError("路径不是目录")
    try:
        with os.scandir(real) as entries:
            dirs = []
            for entry in entries:
                try:
                    if entry.is_dir(follow_symlinks=True):
                        dirs.append({"name": entry.name, "path": os.path.join(real, entry.name)})
                except OSError:
                    continue
    except PermissionError:
        raise DirListError("无法读取目录：权限不足") from None
    except OSError:
        raise DirListError("无法读取目录") from None
    dirs.sort(key=lambda item: item["name"].lower())
    parent = os.path.dirname(real)
    if parent == real:
        parent = None
    return {
        "path": real,
        "parent": parent,
        "home": _home_dir(),
        "dirs": dirs[:DIR_LIST_LIMIT],
        "truncated": len(dirs) > DIR_LIST_LIMIT,
    }


def content_type(path):
    return CONTENT_TYPES.get(os.path.splitext(path)[1].lower(), "application/octet-stream")


def resolve_static(root, url_path):
    """Map a URL path to a file under root, or None when it would escape.

    Decodes exactly once, rejects NUL, backslash and any dot segment, then
    checks that the real path (symlinks resolved) stays under the real root.
    """
    raw = urllib.parse.unquote(url_path)
    if "\x00" in raw or "\\" in raw:
        return None
    parts = [part for part in raw.split("/") if part]
    if any(part in (".", "..") for part in parts):
        return None
    if not parts:
        target = os.path.join(root, "index.html")
    else:
        target = os.path.realpath(os.path.join(root, *parts))
    if os.path.commonpath([root, target]) != root:
        return None
    if not os.path.isfile(target):
        return None
    return target


class RequestLog:
    """Append-only request log; it never receives query strings or headers."""

    def __init__(self, path=None):
        self._lock = threading.Lock()
        self._stream = None
        if path:
            flags = os.O_WRONLY | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW
            self._stream = os.fdopen(os.open(path, flags, 0o600), "a", encoding="utf-8", buffering=1)

    def write(self, line):
        stamp = time.strftime("%Y-%m-%d %H:%M:%S")
        with self._lock:
            if self._stream is None:
                print("%s %s" % (stamp, line), file=sys.stderr, flush=True)
            else:
                self._stream.write("%s %s\n" % (stamp, line))

    def close(self):
        with self._lock:
            if self._stream is not None:
                self._stream.close()
                self._stream = None


class _AppServer(Protocol):
    """What the handler may rely on: InstallerHTTPServer always backs it."""

    auth: Auth
    state: PageState
    tasks: TaskSlot
    runner: TaskRunner
    driver: Driver
    static_dir: str
    log: RequestLog
    server_port: int
    allowed_hosts: frozenset

    def touch(self):
        ...

    def request_shutdown(self):
        ...


class InstallerHTTPServer(http.server.ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address, *, auth, state, tasks, runner, driver, static_dir, log, allowed_hosts):
        self.auth = auth
        self.state = state
        self.tasks = tasks
        self.runner = runner
        self.driver = driver
        self.static_dir = os.path.realpath(static_dir)
        self.log = log
        self.allowed_hosts = frozenset(allowed_hosts)
        self._activity_lock = threading.Lock()
        self._last_activity = time.monotonic()
        self._shutdown_lock = threading.Lock()
        self._shutdown_started = False
        super().__init__(address, InstallerRequestHandler)

    def touch(self):
        with self._activity_lock:
            self._last_activity = time.monotonic()

    def idle_seconds(self):
        if self.runner.is_active():
            return 0.0
        with self._activity_lock:
            return time.monotonic() - self._last_activity

    def request_shutdown(self):
        with self._shutdown_lock:
            if self._shutdown_started:
                return
            self._shutdown_started = True
        threading.Thread(target=self.shutdown, name="installer-shutdown", daemon=True).start()


class InstallerRequestHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "installer-webui"

    def version_string(self):
        return self.server_version

    @property
    def app(self):
        # InstallerHTTPServer constructs this handler, so the cast holds by
        # construction; BaseHTTPRequestHandler only knows BaseServer.
        return cast(_AppServer, self.server)

    # ------------------------------------------------------------ logging
    def log_request(self, code="-", size="-"):
        # The token travels in the query string, so only the path is logged.
        path = urllib.parse.urlsplit(self.path).path
        self.app.log.write("%s %s %s" % (self.command, path, code))

    def log_error(self, format, *args):
        code = args[0] if args and isinstance(args[0], int) else "-"
        self.app.log.write("%s error %s" % (getattr(self, "command", "-"), code))

    def log_message(self, format, *args):
        pass

    # ------------------------------------------------------------ responses
    def _send(self, status, body=b"", content_type="text/html; charset=utf-8", extra=None):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        for name, value in SECURITY_HEADERS.items():
            self.send_header(name, value)
        for name, value in (extra or {}).items():
            self.send_header(name, value)
        self.end_headers()
        if self.command != "HEAD" and body:
            self.wfile.write(body)

    def _json(self, status, payload, extra=None):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self._send(status, body, "application/json; charset=utf-8", extra)

    def _error(self, status, code, message, close=False):
        extra = None
        if close:
            self.close_connection = True
            extra = {"Connection": "close"}
        self._json(status, {"error": code, "message": message}, extra)

    def _page(self, status, html, extra=None):
        self._send(status, html, "text/html; charset=utf-8", extra)

    # ------------------------------------------------------------ guards
    def _session(self):
        header = self.headers.get("Cookie")
        if not header:
            return None
        jar = http.cookies.SimpleCookie()
        try:
            jar.load(header)
        except http.cookies.CookieError:
            return None
        morsel = jar.get(COOKIE_NAME)
        return morsel.value if morsel else None

    def _authorized(self):
        return self.app.auth.session_valid(self._session())

    def _host_ok(self):
        value = (self.headers.get("Host") or "").strip()
        if not value:
            return False
        if value.startswith("["):
            end = value.find("]")
            if end < 0:
                return False
            try:
                ip = ipaddress.IPv6Address(value[1:end])
            except ValueError:
                return False
            rest = value[end + 1:]
            if rest and not (rest.startswith(":") and rest[1:].isdigit()):
                return False
            return str(ip) in self.app.allowed_hosts
        name, sep, port = value.rpartition(":")
        if not sep:
            name, port = value, ""
        if port and not port.isdigit():
            return False
        if name == "localhost":
            return True
        try:
            ip = ipaddress.ip_address(name)
        except ValueError:
            return False
        return str(ip) in self.app.allowed_hosts

    def _host_guard(self, is_api):
        if self._host_ok():
            return True
        # The body has not been read; close so a reused HTTP/1.1 connection
        # cannot parse it as the next request.
        self.close_connection = True
        if is_api:
            self._error(403, "bad_host", "Host 必须是本机 IP 字面量或 localhost", close=True)
        else:
            self._page(403, ERROR_PAGE, {"Connection": "close"})
        return False

    # ------------------------------------------------------------ GET
    def do_GET(self):
        self.app.touch()
        parts = urllib.parse.urlsplit(self.path)
        path = parts.path
        is_api = path.startswith("/api/")
        if not self._host_guard(is_api):
            return
        if path == "/":
            self._get_root(parts.query)
        elif is_api:
            self._get_api(path, parts.query)
        else:
            self._get_static(path)

    def _get_root(self, query):
        token = urllib.parse.parse_qs(query, keep_blank_values=True).get("token", [""])[0]
        if token:
            session = self.app.auth.exchange(token)
            if session is None:
                self._page(403, ERROR_PAGE)
                return
            self._page(
                303,
                "",
                {"Set-Cookie": self.app.auth.cookie(session), "Location": "/"},
            )
            return
        if self._authorized():
            self._serve_file(os.path.join(self.app.static_dir, "index.html"))
        else:
            self._page(403, ERROR_PAGE)

    def _state_payload(self):
        payload = self.app.state.snapshot()
        payload["uninstall"]["targets"] = uninstall_targets()
        task = self.app.runner.snapshot()
        payload["task"] = task
        if task is not None:
            if task["status"] in ("running", "awaiting"):
                payload["screen"] = "progress"
            elif task["status"] in ("succeeded", "failed"):
                payload["screen"] = "result"
        return payload

    def _get_api(self, path, query):
        if not self._authorized():
            self._error(401, "unauthorized", "请先打开终端打印的访问链接")
            return
        if path == "/api/state":
            self._json(200, self._state_payload())
        elif path == "/api/log":
            self._get_log(query)
        elif path == "/api/dirs":
            self._get_dirs(query)
        elif path == "/api/report":
            self._get_report()
        elif path == "/api/task":
            self._json(405, {"error": "method_not_allowed", "message": "请使用 POST"})
        elif path in (
            "/api/detect",
            "/api/validate",
            "/api/mode",
            "/api/form",
            "/api/model-config/detect",
            "/api/model-config/fetch",
        ):
            self._json(405, {"error": "method_not_allowed", "message": "请使用 POST"})
        else:
            self._json(404, {"error": "not_found", "message": "接口不存在"})

    def _get_log(self, query):
        params = urllib.parse.parse_qs(query, keep_blank_values=True)
        if "offset" in params:
            raw = params["offset"][0]
            try:
                offset = int(raw)
            except (TypeError, ValueError):
                self._error(400, "bad_offset", "offset 必须是非负整数")
                return
            if offset < 0:
                self._error(400, "bad_offset", "offset 必须是非负整数")
                return
            try:
                chunk = self.app.runner.log_chunk(offset)
            except TaskNotFound:
                self._error(404, "not_found", "当前没有任务日志")
                return
            except LogOffsetError as exc:
                self._error(400, "bad_offset", str(exc))
                return
            self._json(200, chunk)
            return
        try:
            body = self.app.runner.log_text()
        except TaskNotFound:
            self._error(404, "not_found", "当前没有任务日志")
            return
        self._send(200, body, "text/plain; charset=utf-8")

    def _get_dirs(self, query):
        # Read-only API, but still reject cross-origin/cross-site callers.
        origin = self.headers.get("Origin")
        if origin is not None and origin != "http://" + (self.headers.get("Host") or ""):
            self._error(403, "bad_origin", "Origin 与 Host 不一致")
            return
        site = self.headers.get("Sec-Fetch-Site")
        if site and site.lower() == "cross-site":
            self._error(403, "cross_site", "拒绝跨站请求")
            return
        params = urllib.parse.parse_qs(query, keep_blank_values=True)
        raw = params.get("path", [""])[0]
        try:
            payload = list_dirs(raw)
        except DirListError as exc:
            self._error(400, "bad_path", str(exc))
            return
        except OSError:
            self._error(400, "bad_path", "无法读取目录")
            return
        self._json(200, payload)

    def _get_report(self):
        try:
            body, name = self.app.runner.report()
        except ReportNotFound as exc:
            self._error(404, "not_found", str(exc))
            return
        self._send(
            200,
            body,
            "text/markdown; charset=utf-8",
            {"Content-Disposition": 'attachment; filename="%s"' % name},
        )

    def _get_static(self, path):
        if not self._authorized():
            self._error(403, "forbidden", "请先打开终端打印的访问链接")
            return
        target = resolve_static(self.app.static_dir, path)
        if target is None:
            self._error(404, "not_found", "资源不存在")
            return
        self._serve_file(target)

    def _serve_file(self, target):
        try:
            with open(target, "rb") as handle:
                body = handle.read()
        except OSError:
            self._error(404, "not_found", "资源不存在")
            return
        self._send(200, body, content_type(target))

    # ------------------------------------------------------------ POST
    def do_POST(self):
        self.app.touch()
        path = urllib.parse.urlsplit(self.path).path
        if not self._host_guard(True):
            return
        raw = self._read_body()
        if raw is None:
            return
        if path not in (
            "/api/detect",
            "/api/validate",
            "/api/task",
            "/api/mode",
            "/api/form",
            "/api/model-config/detect",
            "/api/model-config/fetch",
        ):
            self._error(404, "not_found", "接口不存在")
            return
        if not self._authorized():
            self._error(401, "unauthorized", "请先打开终端打印的访问链接")
            return
        origin = self.headers.get("Origin")
        if origin is not None and origin != "http://" + (self.headers.get("Host") or ""):
            self._error(403, "bad_origin", "Origin 与 Host 不一致")
            return
        site = self.headers.get("Sec-Fetch-Site")
        if site and site.lower() == "cross-site":
            self._error(403, "cross_site", "拒绝跨站请求")
            return
        if (self.headers.get("Content-Type") or "").split(";")[0].strip().lower() != "application/json":
            self._error(415, "content_type", "写接口要求 application/json")
            return
        try:
            payload = json.loads(raw.decode("utf-8")) if raw else {}
        except (ValueError, RecursionError):
            # ValueError covers UnicodeDecodeError, JSONDecodeError and the
            # integer-literal digit limit; deep nesting raises RecursionError.
            self._error(400, "bad_json", "请求体不是合法 JSON")
            return
        if path == "/api/task":
            self._post_task(payload)
            return
        if path == "/api/mode":
            self._post_mode(payload)
            return
        if path == "/api/form":
            self._post_form(payload)
            return
        if path == "/api/model-config/detect":
            self._post_model_detect(payload)
            return
        if path == "/api/model-config/fetch":
            self._post_model_fetch(payload)
            return
        mode = self.app.state.snapshot()["mode"]
        if path == "/api/validate" and mode == "uninstall":
            self._error(400, "bad_request", "卸载模式不需要字段校验")
            return
        try:
            if mode == "uninstall":
                fields = clean_uninstall_fields(payload)
                self.app.state.update_uninstall_form(fields)
            else:
                fields = clean_fields(payload)
                # A blank field means "use the driver default"; do not keep a
                # previous override so /api/state reflects what will run.
                self.app.state.set_form(fields)
                secret = model_api_key_from(payload)
                if secret:
                    self.app.state.set_model_api_key(secret)
        except FieldError as exc:
            self._error(400, "bad_field", str(exc))
            return
        if not self.app.tasks.acquire():
            self._error(409, "busy", "已有任务在执行，请等待完成")
            return
        try:
            if mode == "uninstall":
                result = self.app.driver.detect_uninstall()
            else:
                action = "detect" if path == "/api/detect" else "validate"
                result = self.app.driver.run(action, fields)
        except DriverError as exc:
            self.app.log.write("driver error: %s" % str(exc)[:800])
            self._error(502, "driver_error", "驱动脚本执行失败，请查看服务日志")
            return
        finally:
            self.app.tasks.release()
        if mode == "uninstall":
            self.app.state.record_uninstall_detect(result["components"])
            snapshot = self.app.state.snapshot()
            self._json(
                200,
                {
                    "rc": result["rc"],
                    "items": [],
                    "components": result["components"],
                    "uninstall": {"form": snapshot["uninstall"]["form"]},
                },
            )
        elif path == "/api/detect":
            defaults = result.get("defaults", {})
            self.app.state.record_detect(result["items"], result["components"], defaults)
            self._json(
                200,
                {
                    "rc": result["rc"],
                    "items": result["items"],
                    "components": result["components"],
                    "defaults": defaults,
                },
            )
        else:
            self.app.state.record_validation(result["fields"])
            self._json(200, {"rc": result["rc"], "fields": result["fields"]})

    def _model_config_module(self):
        webui_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        if webui_dir not in sys.path:
            sys.path.insert(0, webui_dir)
        import model_config

        return model_config

    def _log_model_category(self, route, code):
        safe = "".join(char for char in str(code) if char.isalnum() or char in "_-")[:40]
        self.app.log.write("%s error=%s" % (route, safe or "error"))

    def _model_detect_error(self, message):
        return {
            "found": False,
            "source": "",
            "api_base": "",
            "provider": "",
            "preset": "",
            "model": "",
            "has_api_key": self.app.state.has_model_api_key(),
            "models": [],
            "selected": "",
            "status": "error",
            "message": message,
        }

    def _post_model_detect(self, payload):
        route = "/api/model-config/detect"
        try:
            data_dir = _model_data_dir(payload)
        except ModelRequestError as exc:
            self._error(400, exc.code, exc.message)
            return
        try:
            model_config = self._model_config_module()
        except ImportError:
            self._log_model_category(route, "module_missing")
            self._error(500, "model_module_missing", "服务端缺少模型配置模块")
            return
        try:
            detected = model_config.detect_config(data_dir)
        except model_config.ModelConfigError as exc:
            self.app.state.record_model_error(exc.message)
            self._log_model_category(route, exc.code)
            self._json(200, self._model_detect_error(exc.message))
            return
        except Exception:
            message = "模型配置检测失败，请稍后重试"
            self.app.state.record_model_error(message)
            self._log_model_category(route, "internal_error")
            self._json(200, self._model_detect_error(message))
            return
        found = bool(detected.get("found"))
        source = detected.get("source") or ""
        api_base = detected.get("api_base") or ""
        provider = detected.get("provider") or ""
        preset = detected.get("preset") or ""
        model_name = detected.get("model") or ""
        detected_key = _read_existing_api_key(source, provider) if found else None
        models = []
        selected = ""
        status = "not_found"
        message = "未检测到已有模型配置"
        if found:
            key_for_fetch = detected_key or self.app.state.session_model_api_key()
            try:
                models = model_config.fetch_models(api_base, key_for_fetch)
                selected = model_name if model_name in models else models[0]
                status = "ok"
                message = "已获取 %d 个模型" % len(models)
            except model_config.ModelConfigError as exc:
                status = "error"
                message = exc.message
                self._log_model_category(route, exc.code)
            except Exception:
                status = "error"
                message = "模型配置操作失败，请稍后重试"
                self._log_model_category(route, "internal_error")
        self.app.state.record_model_detection(
            found=found,
            source=source,
            api_base=api_base,
            provider=provider,
            preset=preset,
            model=model_name,
            has_api_key=bool(detected.get("has_api_key")),
            api_key=detected_key,
            models=models,
            selected=selected,
            status=status,
            message=message,
        )
        self._json(
            200,
            {
                "found": found,
                "source": source,
                "api_base": api_base,
                "provider": provider,
                "preset": preset,
                "model": model_name,
                "has_api_key": self.app.state.has_model_api_key(),
                "models": list(models),
                "selected": selected,
                "status": status,
                "message": message,
            },
        )

    def _post_model_fetch(self, payload):
        route = "/api/model-config/fetch"
        if not isinstance(payload, dict):
            self._error(400, "bad_json", "请求体必须是 JSON 对象")
            return
        api_base_raw = payload.get("api_base")
        if not isinstance(api_base_raw, str):
            self._error(400, "bad_field", "字段 api_base 必须是字符串")
            return
        secret = None
        if "api_key" in payload:
            try:
                secret = clean_model_api_key(payload["api_key"], "api_key") or None
            except FieldError as exc:
                self._error(400, "bad_field", str(exc))
                return
        if secret:
            self.app.state.set_model_api_key(secret)
        try:
            model_config = self._model_config_module()
        except ImportError:
            self._log_model_category(route, "module_missing")
            self._error(500, "model_module_missing", "服务端缺少模型配置模块")
            return
        try:
            normalized = model_config.normalize_api_base(api_base_raw)
        except model_config.ModelConfigError as exc:
            self.app.state.record_model_fetch(
                api_base="", models=[], selected="", status="error", message=exc.message
            )
            self._log_model_category(route, exc.code)
            self._json(
                200,
                {"models": [], "selected": "", "status": "error", "message": exc.message},
            )
            return
        key_for_fetch = self.app.state.model_api_key_for(normalized)
        try:
            models = model_config.fetch_models(normalized, key_for_fetch)
        except model_config.ModelConfigError as exc:
            self.app.state.record_model_fetch(
                api_base=normalized, models=[], selected="", status="error", message=exc.message
            )
            self._log_model_category(route, exc.code)
            self._json(
                200,
                {"models": [], "selected": "", "status": "error", "message": exc.message},
            )
            return
        except Exception:
            self.app.state.record_model_fetch(
                api_base=normalized,
                models=[],
                selected="",
                status="error",
                message="模型配置操作失败，请稍后重试",
            )
            self._log_model_category(route, "internal_error")
            self._json(
                200,
                {
                    "models": [],
                    "selected": "",
                    "status": "error",
                    "message": "模型配置操作失败，请稍后重试",
                },
            )
            return
        existing_model = self.app.state.model_snapshot()["existing_model"]
        selected = existing_model if existing_model in models else models[0]
        message = "已获取 %d 个模型" % len(models)
        self.app.state.record_model_fetch(
            api_base=normalized,
            models=models,
            selected=selected,
            status="ok",
            message=message,
        )
        self._json(
            200,
            {"models": list(models), "selected": selected, "status": "ok", "message": message},
        )

    def _post_mode(self, payload):
        if not isinstance(payload, dict):
            self._error(400, "bad_json", "请求体必须是 JSON 对象")
            return
        mode = payload.get("mode")
        if mode not in ("install", "uninstall"):
            self._error(400, "bad_mode", "mode 只允许 install|uninstall")
            return
        if self.app.runner.snapshot() is not None:
            self._error(409, "busy", "已有任务，不能切换模式")
            return
        self.app.state.set_mode(mode)
        self._json(200, self._state_payload())

    def _post_form(self, payload):
        mode = self.app.state.snapshot()["mode"]
        try:
            if mode == "uninstall":
                clean = clean_uninstall_fields(payload)
                self.app.state.update_uninstall_form(clean)
            else:
                clean = clean_fields(payload)
                self.app.state.update_form(clean)
                blank = [name for name, value in payload.items() if name in FIELD_NAMES and value == ""]
                if blank:
                    self.app.state.drop_form_fields(blank)
                secret = model_api_key_from(payload)
                if secret:
                    self.app.state.set_model_api_key(secret)
        except FieldError as exc:
            self._error(400, "bad_field", str(exc))
            return
        self._json(200, {"ok": True, "form": clean})

    def _post_task(self, payload):
        if not isinstance(payload, dict):
            self._error(400, "bad_json", "请求体必须是 JSON 对象")
            return
        action = payload.get("action")
        if not isinstance(action, str) or action not in ("start", "retry", "skip", "abort", "exit"):
            self._error(400, "bad_action", "action 只允许 start|retry|skip|abort|exit")
            return
        if action == "start":
            self._start_task(payload)
            return
        if action == "exit":
            self._json(200, {"ok": True})
            try:
                self.wfile.flush()
            except OSError:
                pass
            self.app.request_shutdown()
            return
        try:
            snapshot = self.app.runner.send_command(action)
        except TaskConflict as exc:
            self._error(409, "task_state", str(exc))
            return
        self._json(200, {"action": action, "task": snapshot})

    def _start_task(self, payload):
        mode = self.app.state.snapshot()["mode"]
        body = dict(payload)
        body.pop("action", None)
        for name in ("driver_action", "kind", "mode"):
            if name in body:
                value = body.pop(name)
                if value != mode:
                    self._error(400, "bad_action", "任务类型与当前模式不一致")
                    return
        fields = {}
        secret = None
        clean = clean_uninstall_fields if mode == "uninstall" else clean_fields
        try:
            nested = body.pop("fields", None)
            if nested is not None:
                if not isinstance(nested, dict):
                    raise FieldError("fields 必须是 JSON 对象")
                nested_secret = model_api_key_from(nested)
                fields.update(clean(nested))
                if nested_secret:
                    secret = nested_secret
            if body:
                body_secret = model_api_key_from(body)
                fields.update(clean(body))
                if body_secret:
                    secret = body_secret
        except FieldError as exc:
            self._error(400, "bad_field", str(exc))
            return
        if mode == "uninstall":
            self._start_uninstall(fields)
            return
        if secret:
            self.app.state.set_model_api_key(secret)
        if fields:
            self.app.state.update_form(fields)
        stored = self.app.state.snapshot()["form"]
        try:
            snapshot = self.app.runner.start_install(stored, model_api_key=self.app.state.effective_model_api_key())
        except TaskConflict as exc:
            self._error(409, "busy", str(exc))
            return
        except DriverError as exc:
            self.app.log.write("driver error: %s" % str(exc)[:800])
            self._error(502, "driver_error", "驱动脚本执行失败，请查看服务日志")
            return
        self._json(200, {"task": snapshot})

    def _start_uninstall(self, fields):
        if fields:
            self.app.state.update_uninstall_form(fields)
        try:
            plan = self.app.state.uninstall_plan()
        except ValueError as exc:
            self._error(400, "bad_field", str(exc))
            return
        try:
            snapshot = self.app.runner.start_uninstall(
                keep=plan["keep"], purge=plan["purge"], purge_data=plan["purge_data"]
            )
        except TaskConflict as exc:
            self._error(409, "busy", str(exc))
            return
        except DriverError as exc:
            self.app.log.write("driver error: %s" % str(exc)[:800])
            self._error(502, "driver_error", "驱动脚本执行失败，请查看服务日志")
            return
        self._json(200, {"task": snapshot})

    def _read_body(self):
        length = self.headers.get("Content-Length")
        if length is None:
            self._error(411, "length_required", "缺少 Content-Length", close=True)
            return None
        try:
            size = int(length)
        except ValueError:
            self._error(400, "bad_length", "Content-Length 无效", close=True)
            return None
        if size < 0 or size > MAX_BODY:
            self._error(413, "too_large", "请求体过大", close=True)
            return None
        return self.rfile.read(size)
