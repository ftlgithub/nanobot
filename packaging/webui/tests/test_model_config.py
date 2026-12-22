"""Black-box tests for packaging/webui/model_config.py.

The seams are the module CLI (detect / fetch / write), the real local stub
HTTP server, temporary HOME/data directories, and the importable public
functions used by the installer WebUI server.

Run from the repository root:
  python3 -m unittest discover -s packaging/webui/tests -p 'test_model_config.py'
"""

import ast
import http.server
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

WEBUI_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO_ROOT = os.path.dirname(os.path.dirname(WEBUI_DIR))
MODULE_PATH = os.path.join(WEBUI_DIR, "model_config.py")
TEST_KEY = "sk-test-SECRET-model-key-9f3a"
ZH_RE = re.compile(r"[\u4e00-\u9fff]")


def run_cli(args, env=None, timeout=25):
    full_env = {
        "PATH": os.environ.get("PATH", ""),
        "HOME": os.environ.get("HOME", ""),
        "LANG": "C.UTF-8",
        "PYTHONIOENCODING": "utf-8",
    }
    if env:
        full_env.update(env)
    return subprocess.run(
        [sys.executable, MODULE_PATH] + list(args),
        cwd=REPO_ROOT,
        env=full_env,
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def parse_json(proc):
    try:
        return json.loads(proc.stdout)
    except Exception as exc:  # pragma: no cover - assertion helper
        raise AssertionError(
            "stdout is not JSON: %r (stderr=%r)" % (proc.stdout, proc.stderr)
        ) from exc


def respond(status=200, body=None, headers=None, delay=0.0, content_type="application/json"):
    if body is None:
        body = b""
    elif isinstance(body, str):
        body = body.encode("utf-8")

    def handler(req):
        if delay:
            time.sleep(delay)
        req.send_response(status)
        req.send_header("Content-Type", content_type)
        req.send_header("Content-Length", str(len(body)))
        req.send_header("Connection", "close")
        for name, value in (headers or {}).items():
            req.send_header(name, value)
        req.end_headers()
        try:
            req.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    return handler


class StubServer:
    """Local HTTP stub whose routes are per-test handler callables."""

    def __init__(self):
        self.requests = []
        self.routes = {}
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_GET(self):
                headers = {name.lower(): value for name, value in self.headers.items()}
                outer.requests.append({"path": self.path, "headers": headers})
                route = outer.routes.get(self.path)
                if route is None:
                    respond(404, '{"error":"not found"}')(self)
                else:
                    route(self)

            def log_message(self, *args, **kwargs):
                pass

        self.httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.httpd.server_address[1]
        self.base = "http://127.0.0.1:%d" % self.port
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)

    def __enter__(self):
        self.thread.start()
        return self

    def __exit__(self, *exc_info):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=5)


def write_file(path, text):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def write_json(path, obj):
    write_file(path, json.dumps(obj, ensure_ascii=False, indent=2) + "\n")


def read_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def read_bytes(path):
    with open(path, "rb") as handle:
        return handle.read()


class UrlNormalizeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="mc-url-")
        self.addCleanup(self.tmp.cleanup)
        self.home = os.path.join(self.tmp.name, "home")
        os.makedirs(self.home)
        self.config = os.path.join(self.tmp.name, "config.json")

    def run_write(self, api_base, model="qwen3-32b"):
        return run_cli(
            ["write", "--config", self.config, "--api-base", api_base, "--model", model],
            env={"HOME": self.home},
        )

    def test_normalizes_whitespace_trailing_slash_and_models_suffix(self):
        cases = [
            ("  http://10.0.0.10:8000/v1/  ", "http://10.0.0.10:8000/v1"),
            ("http://10.0.0.10:8000/v1///", "http://10.0.0.10:8000/v1"),
            ("http://10.0.0.10:8000/v1/models", "http://10.0.0.10:8000/v1"),
            ("http://10.0.0.10:8000/v1/models/", "http://10.0.0.10:8000/v1"),
            ("https://example.com:8443/models/", "https://example.com:8443"),
        ]
        for raw, expected in cases:
            with self.subTest(raw=raw):
                if os.path.exists(self.config):
                    os.unlink(self.config)
                proc = self.run_write(raw)
                self.assertEqual(proc.returncode, 0, proc.stderr)
                self.assertEqual(parse_json(proc)["api_base"], expected)
                data = read_json(self.config)
                provider = data["agents"]["defaults"]["provider"]
                self.assertEqual(data["providers"][provider]["apiBase"], expected)

    def test_invalid_urls_rejected_in_chinese(self):
        cases = [
            "",
            "   ",
            "ftp://10.0.0.10/v1",
            "file:///etc/passwd",
            "ws://10.0.0.10/v1",
            "10.0.0.10:8000/v1",
            "http://",
            "http://10.0.0.10:notaport/v1",
            "http://10.0.0.10/v1?x=1",
        ]
        for raw in cases:
            with self.subTest(raw=raw):
                proc = self.run_write(raw)
                self.assertNotEqual(proc.returncode, 0)
                payload = parse_json(proc)
                self.assertFalse(payload["ok"])
                self.assertRegex(payload["error"], ZH_RE)
                self.assertRegex(proc.stderr, ZH_RE)
                self.assertFalse(os.path.exists(self.config))


class FetchTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="mc-fetch-")
        self.addCleanup(self.tmp.cleanup)
        self.home = os.path.join(self.tmp.name, "home")
        os.makedirs(self.home)

    def fetch(self, api_base, *, key=None, extra_args=()):
        env = {"HOME": self.home}
        if key:
            env["NANOBOT_MODEL_API_KEY"] = key
        args = ["fetch", "--api-base", api_base, "--timeout", "2"]
        args.extend(extra_args)
        return run_cli(args, env=env)

    def assert_no_key(self, proc, key=TEST_KEY):
        self.assertNotIn(key, proc.stdout)
        self.assertNotIn(key, proc.stderr)

    def test_fetch_data_list_appends_models_once_and_sends_bearer(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                200, '{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}'
            )
            proc = self.fetch(server.base + "/v1/models/", key=TEST_KEY)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            payload = parse_json(proc)
            self.assertTrue(payload["ok"])
            self.assertEqual(payload["models"], ["qwen3-8b", "qwen3-32b"])
            self.assertEqual(payload["api_base"], server.base + "/v1")
            self.assertEqual(payload["endpoint"], server.base + "/v1/models")
            self.assertEqual(len(server.requests), 1)
            self.assertEqual(server.requests[0]["path"], "/v1/models")
            self.assertEqual(
                server.requests[0]["headers"].get("authorization"), "Bearer " + TEST_KEY
            )
            self.assert_no_key(proc)

    def test_fetch_without_key_omits_authorization(self):
        with StubServer() as server:
            server.routes["/models"] = respond(200, '{"data":[{"id":"m1"}]}')
            proc = self.fetch(server.base + "/")
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(parse_json(proc)["models"], ["m1"])
            self.assertEqual(server.requests[0]["path"], "/models")
            self.assertNotIn("authorization", server.requests[0]["headers"])

    def test_fetch_accepts_top_level_array_and_models_object(self):
        bodies = [
            ('["m1", {"id": "m2"}]', ["m1", "m2"]),
            ('{"models": [{"id": "m3"}, "m4"]}', ["m3", "m4"]),
        ]
        for body, expected in bodies:
            with self.subTest(body=body):
                with StubServer() as server:
                    server.routes["/v1/models"] = respond(200, body)
                    proc = self.fetch(server.base + "/v1")
                    self.assertEqual(proc.returncode, 0, proc.stderr)
                    self.assertEqual(parse_json(proc)["models"], expected)

    def test_fetch_error_matrix_is_chinese_and_redacted(self):
        cases = [
            (401, '{"error":"BODY-MARKER unauthorized"}', "401"),
            (403, '{"error":"BODY-MARKER forbidden"}', "403"),
            (500, '{"error":"BODY-MARKER boom"}', "500"),
            (200, "not-json BODY-MARKER", "JSON"),
            (200, '{"data":[]}', "空"),
            (200, '{"unexpected": true}', "结构"),
        ]
        for status, body, expected_fragment in cases:
            with self.subTest(status=status, body=body):
                with StubServer() as server:
                    server.routes["/v1/models"] = respond(status, body)
                    proc = self.fetch(server.base + "/v1", key=TEST_KEY)
                    self.assertNotEqual(proc.returncode, 0)
                    payload = parse_json(proc)
                    self.assertFalse(payload["ok"])
                    self.assertRegex(payload["error"], ZH_RE)
                    self.assertRegex(proc.stderr, ZH_RE)
                    self.assertIn(expected_fragment, payload["error"] + payload.get("code", ""))
                    self.assertNotIn("BODY-MARKER", proc.stdout)
                    self.assertNotIn("BODY-MARKER", proc.stderr)
                    self.assert_no_key(proc)

    def test_fetch_connection_refused_is_chinese(self):
        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
        probe.close()
        proc = self.fetch("http://127.0.0.1:%d/v1" % port)
        self.assertNotEqual(proc.returncode, 0)
        payload = parse_json(proc)
        self.assertFalse(payload["ok"])
        self.assertRegex(payload["error"], ZH_RE)
        self.assertIn("连接", payload["error"])
        self.assertRegex(proc.stderr, ZH_RE)

    def test_fetch_timeout_is_chinese(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                200, '{"data":[{"id":"slow"}]}', delay=1.2
            )
            proc = run_cli(
                ["fetch", "--api-base", server.base + "/v1", "--timeout", "0.2"],
                env={"HOME": self.home, "NANOBOT_MODEL_API_KEY": TEST_KEY},
            )
            self.assertNotEqual(proc.returncode, 0)
            payload = parse_json(proc)
            self.assertIn("超时", payload["error"])
            self.assertRegex(proc.stderr, ZH_RE)
            self.assert_no_key(proc)

    def test_fetch_rejects_invalid_urls_before_network(self):
        for raw in ("ftp://x/v1", "file:///etc/passwd", "http://", ""):
            with self.subTest(raw=raw):
                proc = self.fetch(raw)
                self.assertNotEqual(proc.returncode, 0)
                payload = parse_json(proc)
                self.assertFalse(payload["ok"])
                self.assertRegex(payload["error"], ZH_RE)

    def test_fetch_redirect_to_file_scheme_rejected(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                302, b"", headers={"Location": "file:///etc/passwd"}
            )
            proc = self.fetch(server.base + "/v1", key=TEST_KEY)
            self.assertNotEqual(proc.returncode, 0)
            payload = parse_json(proc)
            self.assertIn("重定向", payload["error"])
            self.assertRegex(payload["error"], ZH_RE)
            self.assertNotIn("root:", proc.stdout + proc.stderr)
            self.assertEqual(len(server.requests), 1)
            self.assert_no_key(proc)

    def test_fetch_redirect_invalid_location_rejected(self):
        for location in ("", "javascript:alert(1)", "http://"):
            with self.subTest(location=location):
                with StubServer() as server:
                    server.routes["/v1/models"] = respond(
                        302, b"", headers={"Location": location}
                    )
                    proc = self.fetch(server.base + "/v1")
                    self.assertNotEqual(proc.returncode, 0)
                    payload = parse_json(proc)
                    self.assertIn("重定向", payload["error"])
                    self.assertRegex(payload["error"], ZH_RE)

    def test_fetch_follows_at_most_three_redirects(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                302, b"", headers={"Location": "/r1"}
            )
            server.routes["/r1"] = respond(302, b"", headers={"Location": "/r2"})
            server.routes["/r2"] = respond(302, b"", headers={"Location": "/final"})
            server.routes["/final"] = respond(200, '{"data":[{"id":"ok"}]}')
            proc = self.fetch(server.base + "/v1", key=TEST_KEY)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(parse_json(proc)["models"], ["ok"])
            self.assertEqual(
                [item["path"] for item in server.requests],
                ["/v1/models", "/r1", "/r2", "/final"],
            )
            for item in server.requests:
                self.assertEqual(
                    item["headers"].get("authorization"), "Bearer " + TEST_KEY
                )

    def test_fetch_rejects_fourth_redirect(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                302, b"", headers={"Location": "/r1"}
            )
            server.routes["/r1"] = respond(302, b"", headers={"Location": "/r2"})
            server.routes["/r2"] = respond(302, b"", headers={"Location": "/r3"})
            server.routes["/r3"] = respond(302, b"", headers={"Location": "/r4"})
            server.routes["/r4"] = respond(200, '{"data":[{"id":"too-far"}]}')
            proc = self.fetch(server.base + "/v1", key=TEST_KEY)
            self.assertNotEqual(proc.returncode, 0)
            payload = parse_json(proc)
            self.assertIn("重定向", payload["error"])
            self.assertRegex(payload["error"], ZH_RE)
            self.assertNotIn("/r4", [item["path"] for item in server.requests])
            self.assert_no_key(proc)

    def test_fetch_drops_authorization_on_cross_host_redirect(self):
        with StubServer() as server:
            server.routes["/v1/models"] = respond(
                302,
                b"",
                headers={"Location": "http://localhost:%d/final" % server.port},
            )
            server.routes["/final"] = respond(200, '{"data":[{"id":"remote"}]}')
            proc = self.fetch(server.base + "/v1", key=TEST_KEY)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(parse_json(proc)["models"], ["remote"])
            self.assertEqual(
                server.requests[0]["headers"].get("authorization"), "Bearer " + TEST_KEY
            )
            self.assertNotIn("authorization", server.requests[1]["headers"])

    def test_fetch_aborts_oversized_response(self):
        huge = '{"data":[{"id":"BODY-MARKER-' + ("x" * 1100000) + '"}]}'
        with StubServer() as server:
            server.routes["/v1/models"] = respond(200, huge)
            proc = self.fetch(server.base + "/v1")
            self.assertNotEqual(proc.returncode, 0)
            payload = parse_json(proc)
            self.assertRegex(payload["error"], ZH_RE)
            self.assertIn("上限", payload["error"] + payload.get("code", ""))
            self.assertNotIn("BODY-MARKER", proc.stdout + proc.stderr)
            self.assertLess(len(proc.stdout), 2000)

    def test_fetch_limits_model_count(self):
        ids = ",".join('{"id":"model-%d"}' % i for i in range(650))
        with StubServer() as server:
            server.routes["/v1/models"] = respond(200, '{"data":[' + ids + "]}")
            proc = self.fetch(server.base + "/v1")
            self.assertEqual(proc.returncode, 0, proc.stderr)
            payload = parse_json(proc)
            self.assertLessEqual(len(payload["models"]), 500)
            self.assertEqual(len(payload["models"]), 500)

    def test_fetch_cli_has_no_api_key_option(self):
        proc = run_cli(
            ["fetch", "--api-base", "http://127.0.0.1:1/v1", "--api-key", TEST_KEY],
            env={"HOME": self.home},
        )
        self.assertNotEqual(proc.returncode, 0)
        self.assertNotIn(TEST_KEY, proc.stdout)
        self.assertNotIn(TEST_KEY, proc.stderr)


class DetectTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="mc-detect-")
        self.addCleanup(self.tmp.cleanup)
        self.home = os.path.join(self.tmp.name, "home")
        self.data_dir = os.path.join(self.tmp.name, "data")
        os.makedirs(self.home)
        os.makedirs(self.data_dir)
        self.data_config = os.path.join(self.data_dir, "config.json")
        self.home_config = os.path.join(self.home, ".nanobot", "config.json")

    def detect(self, data_dir=True):
        args = ["detect"]
        if data_dir:
            args += ["--data-dir", self.data_dir]
        proc = run_cli(args, env={"HOME": self.home})
        return proc

    def test_no_existing_config(self):
        proc = self.detect()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertTrue(payload["ok"])
        self.assertFalse(payload["found"])
        self.assertIsNone(payload["source"])
        self.assertIsNone(payload["api_base"])
        self.assertFalse(payload["has_api_key"])

    def test_detects_preset_path_and_never_returns_key(self):
        write_json(
            self.data_config,
            {
                "agents": {"defaults": {"modelPreset": "fast"}},
                "modelPresets": {
                    "fast": {"model": "qwen3-32b", "provider": "local"}
                },
                "providers": {
                    "local": {
                        "apiBase": "http://10.0.0.10:8000/v1/",
                        "apiKey": "SECRET-DETECT-KEY",
                    }
                },
            },
        )
        proc = self.detect()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertTrue(payload["found"])
        self.assertEqual(payload["source"], self.data_config)
        self.assertEqual(payload["api_base"], "http://10.0.0.10:8000/v1")
        self.assertEqual(payload["provider"], "local")
        self.assertEqual(payload["preset"], "fast")
        self.assertEqual(payload["model"], "qwen3-32b")
        self.assertIs(payload["has_api_key"], True)
        self.assertNotIn("SECRET-DETECT-KEY", proc.stdout)
        self.assertNotIn("SECRET-DETECT-KEY", proc.stderr)

    def test_falls_back_to_defaults_model_and_provider(self):
        write_json(
            self.data_config,
            {
                "agents": {
                    "defaults": {"model": "qwen3-8b", "provider": "p1"}
                },
                "providers": {"p1": {"apiBase": "http://10.0.0.10:8000/v1"}},
            },
        )
        proc = self.detect()
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertEqual(payload["provider"], "p1")
        self.assertEqual(payload["model"], "qwen3-8b")
        self.assertIsNone(payload["preset"])
        self.assertEqual(payload["api_base"], "http://10.0.0.10:8000/v1")
        self.assertIs(payload["has_api_key"], False)

    def test_missing_preset_entry_falls_back_to_defaults(self):
        write_json(
            self.data_config,
            {
                "agents": {
                    "defaults": {
                        "modelPreset": "missing",
                        "model": "qwen3-8b",
                        "provider": "p1",
                    }
                },
                "modelPresets": {},
                "providers": {
                    "p1": {"apiBase": "http://10.0.0.10:8000/v1", "apiKey": "k"}
                },
            },
        )
        payload = parse_json(self.detect())
        self.assertEqual(payload["provider"], "p1")
        self.assertEqual(payload["model"], "qwen3-8b")
        self.assertIsNone(payload["preset"])

    def test_data_dir_preferred_over_home(self):
        write_json(
            self.data_config,
            {
                "agents": {
                    "defaults": {"model": "data-model", "provider": "data-p"}
                },
                "providers": {
                    "data-p": {"apiBase": "http://10.0.0.10:8000/v1"}
                },
            },
        )
        write_json(
            self.home_config,
            {
                "agents": {
                    "defaults": {"model": "home-model", "provider": "home-p"}
                },
                "providers": {
                    "home-p": {"apiBase": "http://10.0.0.20:8000/v1"}
                },
            },
        )
        payload = parse_json(self.detect())
        self.assertEqual(payload["source"], self.data_config)
        self.assertEqual(payload["provider"], "data-p")
        self.assertEqual(payload["model"], "data-model")

    def test_home_used_when_data_config_missing(self):
        write_json(
            self.home_config,
            {
                "agents": {
                    "defaults": {"model": "home-model", "provider": "home-p"}
                },
                "providers": {
                    "home-p": {"apiBase": "http://10.0.0.20:8000/v1"}
                },
            },
        )
        payload = parse_json(self.detect())
        self.assertEqual(payload["source"], self.home_config)
        self.assertEqual(payload["provider"], "home-p")

    def test_provider_without_api_base_is_not_fillable(self):
        write_json(
            self.data_config,
            {
                "agents": {
                    "defaults": {"model": "data-model", "provider": "no-base"}
                },
                "providers": {"no-base": {"apiKey": "SECRET"}},
            },
        )
        payload = parse_json(self.detect())
        self.assertFalse(payload["found"])
        self.assertIsNone(payload["api_base"])

        write_json(
            self.home_config,
            {
                "agents": {
                    "defaults": {"model": "home-model", "provider": "home-p"}
                },
                "providers": {
                    "home-p": {"apiBase": "http://10.0.0.20:8000/v1"}
                },
            },
        )
        payload = parse_json(self.detect())
        self.assertTrue(payload["found"])
        self.assertEqual(payload["source"], self.home_config)
        self.assertEqual(payload["provider"], "home-p")

    def test_corrupt_json_returns_error(self):
        write_file(self.data_config, "{broken json")
        write_json(
            self.home_config,
            {
                "agents": {
                    "defaults": {"model": "home-model", "provider": "home-p"}
                },
                "providers": {
                    "home-p": {"apiBase": "http://10.0.0.20:8000/v1"}
                },
            },
        )
        proc = self.detect()
        self.assertNotEqual(proc.returncode, 0)
        payload = parse_json(proc)
        self.assertFalse(payload["ok"])
        self.assertRegex(payload["error"], ZH_RE)
        self.assertRegex(proc.stderr, ZH_RE)
        self.assertEqual(read_json(self.home_config)["agents"]["defaults"]["model"], "home-model")

    def test_non_object_json_is_error(self):
        write_file(self.data_config, "[1, 2, 3]")
        proc = self.detect()
        self.assertNotEqual(proc.returncode, 0)
        payload = parse_json(proc)
        self.assertFalse(payload["ok"])
        self.assertRegex(payload["error"], ZH_RE)


class WriteTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="mc-write-")
        self.addCleanup(self.tmp.cleanup)
        self.home = os.path.join(self.tmp.name, "home")
        self.data_dir = os.path.join(self.tmp.name, "data")
        os.makedirs(self.home)
        os.makedirs(self.data_dir)
        self.config = os.path.join(self.data_dir, "config.json")

    def write_cli(self, api_base, model, *, key=None, config=None):
        env = {"HOME": self.home}
        if key is not None:
            env["NANOBOT_MODEL_API_KEY"] = key
        path = config or self.config
        return run_cli(
            ["write", "--config", path, "--api-base", api_base, "--model", model],
            env=env,
        )

    def backups(self):
        return sorted(
            name for name in os.listdir(self.data_dir) if name.startswith("config.json.bak.")
        )

    def test_writes_new_config_and_never_leaks_key(self):
        proc = self.write_cli(
            "  http://10.0.0.10:8000/v1/  ", "qwen3-32b", key=TEST_KEY
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertTrue(payload["ok"])
        self.assertTrue(payload["changed"])
        self.assertEqual(payload["provider"], "custom-10-0-0-10")
        self.assertEqual(payload["preset"], "qwen3-32b")
        self.assertEqual(payload["model"], "qwen3-32b")
        self.assertEqual(payload["api_base"], "http://10.0.0.10:8000/v1")
        self.assertEqual(payload["config_path"], self.config)
        self.assertIsNone(payload["backup_path"])
        self.assertNotIn(TEST_KEY, proc.stdout)
        self.assertNotIn(TEST_KEY, proc.stderr)
        self.assertEqual(self.backups(), [])

        data = read_json(self.config)
        provider = data["providers"]["custom-10-0-0-10"]
        self.assertEqual(provider["apiBase"], "http://10.0.0.10:8000/v1")
        self.assertEqual(provider["displayName"], "10.0.0.10")
        self.assertEqual(provider["apiKey"], TEST_KEY)
        self.assertEqual(
            provider["api"], {"supportedApis": ["chat_completions"], "preferredApi": "chat_completions"}
        )
        self.assertEqual(
            data["modelPresets"]["qwen3-32b"],
            {"model": "qwen3-32b", "provider": "custom-10-0-0-10"},
        )
        self.assertEqual(
            data["agents"]["defaults"],
            {
                "modelPreset": "qwen3-32b",
                "model": "qwen3-32b",
                "provider": "custom-10-0-0-10",
            },
        )

    def test_new_provider_without_key_omits_api_key(self):
        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        data = read_json(self.config)
        provider = data["providers"]["custom-10-0-0-10"]
        self.assertNotIn("apiKey", provider)

    def test_write_preserves_existing_config_shape(self):
        original = {
            "gateway": {"port": 18790, "heartbeat": {"enabled": True}},
            "channels": {"websocket": {"host": "0.0.0.0", "port": 8765}},
            "transcription": {"enabled": True, "provider": "siliconflow"},
            "mcp": {"servers": {"demo": {"command": "echo"}}},
            "extras": {"foo": "bar"},
            "unknownTop": {"keep": True},
            "providers": {
                "existing": {
                    "displayName": "Existing",
                    "apiBase": "http://other:1/v1",
                    "apiKey": "keep-key",
                    "extraHeaders": {"X-A": "B"},
                },
                "custom-10-0-0-10": {
                    "apiBase": "http://different:1/v1",
                    "apiKey": "other-key",
                },
            },
            "modelPresets": {
                "old-preset": {
                    "model": "old-model",
                    "provider": "existing",
                    "temperature": 0.7,
                },
                "qwen3-32b": {"model": "conflict-model", "provider": "existing"},
            },
            "agents": {
                "defaults": {
                    "workspace": "/tmp/ws",
                    "model": "old-model",
                    "provider": "existing",
                    "temperature": 0.2,
                },
                "other": {"x": 1},
            },
        }
        write_json(self.config, original)
        original_bytes = read_bytes(self.config)

        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertEqual(payload["provider"], "custom-10-0-0-10-2")
        self.assertEqual(payload["preset"], "qwen3-32b-2")
        self.assertTrue(payload["changed"])

        data = read_json(self.config)
        for key in ("gateway", "channels", "transcription", "mcp", "extras", "unknownTop"):
            self.assertEqual(data[key], original[key])
        self.assertEqual(data["providers"]["existing"], original["providers"]["existing"])
        self.assertEqual(
            data["providers"]["custom-10-0-0-10"],
            original["providers"]["custom-10-0-0-10"],
        )
        self.assertEqual(
            data["modelPresets"]["old-preset"], original["modelPresets"]["old-preset"]
        )
        self.assertEqual(
            data["modelPresets"]["qwen3-32b"], original["modelPresets"]["qwen3-32b"]
        )
        self.assertEqual(
            data["modelPresets"]["qwen3-32b-2"],
            {"model": "qwen3-32b", "provider": "custom-10-0-0-10-2"},
        )
        self.assertEqual(data["agents"]["other"], {"x": 1})
        self.assertEqual(data["agents"]["defaults"]["workspace"], "/tmp/ws")
        self.assertEqual(data["agents"]["defaults"]["temperature"], 0.2)
        self.assertEqual(data["agents"]["defaults"]["modelPreset"], "qwen3-32b-2")
        self.assertEqual(data["agents"]["defaults"]["model"], "qwen3-32b")
        self.assertEqual(data["agents"]["defaults"]["provider"], "custom-10-0-0-10-2")

        self.assertEqual(len(self.backups()), 1)
        backup_path = os.path.join(self.data_dir, self.backups()[0])
        self.assertRegex(self.backups()[0], r"^config\.json\.bak\.\d{8}-\d{6}(-\d+)?$")
        self.assertEqual(read_bytes(backup_path), original_bytes)

    def test_reuses_provider_same_api_base_keeps_and_overrides_key(self):
        write_json(
            self.config,
            {
                "providers": {
                    "my-local": {
                        "displayName": "Local",
                        "apiBase": "http://10.0.0.10:8000/v1/",
                        "apiKey": "OLD-KEY-VALUE",
                        "api": {
                            "supportedApis": ["chat_completions"],
                            "preferredApi": "chat_completions",
                            "extra": "keep",
                        },
                    }
                }
            },
        )
        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertEqual(payload["provider"], "my-local")
        data = read_json(self.config)
        self.assertEqual(data["providers"]["my-local"]["apiKey"], "OLD-KEY-VALUE")
        self.assertEqual(data["providers"]["my-local"]["displayName"], "Local")
        self.assertEqual(data["providers"]["my-local"]["api"]["extra"], "keep")
        self.assertNotIn("OLD-KEY-VALUE", proc.stdout + proc.stderr)

        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b", key="NEW-KEY-123")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertEqual(payload["provider"], "my-local")
        self.assertEqual(payload["preset"], "qwen3-32b")
        data = read_json(self.config)
        self.assertEqual(data["providers"]["my-local"]["apiKey"], "NEW-KEY-123")
        self.assertNotIn("NEW-KEY-123", proc.stdout + proc.stderr)
        self.assertNotIn("OLD-KEY-VALUE", proc.stdout + proc.stderr)

        backups_before = self.backups()
        bytes_before = read_bytes(self.config)
        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertFalse(payload["changed"])
        self.assertEqual(read_json(self.config)["providers"]["my-local"]["apiKey"], "NEW-KEY-123")
        self.assertEqual(self.backups(), backups_before)
        self.assertEqual(read_bytes(self.config), bytes_before)

    def test_preset_avoids_default_and_conflicts(self):
        proc = self.write_cli("http://10.0.0.10:8000/v1", "default")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertNotEqual(payload["preset"], "default")
        self.assertEqual(payload["preset"], "default-2")
        data = read_json(self.config)
        self.assertIn("default-2", data["modelPresets"])
        self.assertNotIn("default", data["modelPresets"])
        self.assertEqual(data["agents"]["defaults"]["modelPreset"], "default-2")
        self.assertEqual(data["agents"]["defaults"]["model"], "default")

        write_json(
            self.config,
            {
                "modelPresets": {
                    "qwen3-32b": {"model": "other-model", "provider": "other"}
                }
            },
        )
        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(parse_json(proc)["preset"], "qwen3-32b-2")
        data = read_json(self.config)
        self.assertEqual(
            data["modelPresets"]["qwen3-32b"],
            {"model": "other-model", "provider": "other"},
        )
        self.assertEqual(data["modelPresets"]["qwen3-32b-2"]["model"], "qwen3-32b")

    def test_reuses_existing_matching_preset_idempotently(self):
        first = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(parse_json(first)["preset"], "qwen3-32b")
        second = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b")
        self.assertEqual(second.returncode, 0, second.stderr)
        payload = parse_json(second)
        self.assertEqual(payload["preset"], "qwen3-32b")
        self.assertFalse(payload["changed"])
        self.assertEqual(len(self.backups()), 0)

    def test_host_sanitized_builtin_avoided_and_conflict_suffix(self):
        proc = self.write_cli("http://My-Host.local:8000/v1", "m1")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        payload = parse_json(proc)
        self.assertEqual(payload["provider"], "custom-my-host-local")
        self.assertEqual(payload["preset"], "m1")

        proc = self.write_cli("http://openai/v1", "m2")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        provider = parse_json(proc)["provider"]
        builtin = {
            "custom", "azure_openai", "bedrock", "anthropic", "openai",
            "openrouter", "deepseek", "gemini", "zhipu", "dashscope",
            "vllm", "ollama", "lm_studio", "groq", "mistral", "moonshot",
        }
        self.assertNotIn(provider, builtin)
        self.assertTrue(provider.startswith("custom-openai"))

        proc = self.write_cli("http://10.0.0.10:8000/v1", "m3")
        self.assertEqual(parse_json(proc)["provider"], "custom-10-0-0-10")
        proc = self.write_cli("http://10.0.0.10:9000/v1", "m4")
        self.assertEqual(parse_json(proc)["provider"], "custom-10-0-0-10-2")
        proc = self.write_cli("http://10.0.0.10:7000/v1", "m5")
        self.assertEqual(parse_json(proc)["provider"], "custom-10-0-0-10-3")

    def test_invalid_json_is_not_overwritten(self):
        write_file(self.config, "{broken config")
        before = read_bytes(self.config)
        proc = self.write_cli("http://10.0.0.10:8000/v1", "qwen3-32b", key=TEST_KEY)
        self.assertNotEqual(proc.returncode, 0)
        payload = parse_json(proc)
        self.assertFalse(payload["ok"])
        self.assertRegex(payload["error"], ZH_RE)
        self.assertRegex(proc.stderr, ZH_RE)
        self.assertEqual(read_bytes(self.config), before)
        self.assertEqual(self.backups(), [])
        leftovers = [
            name
            for name in os.listdir(self.data_dir)
            if name not in ("config.json",) and not name.startswith("config.json.bak.")
        ]
        self.assertEqual(leftovers, [])
        self.assertNotIn(TEST_KEY, proc.stdout + proc.stderr)

    def test_atomic_replace_contains_preset_and_defaults_together(self):
        sys.path.insert(0, WEBUI_DIR)
        self.addCleanup(lambda: sys.path.remove(WEBUI_DIR))
        import model_config

        original = {
            "extras": {"kept": True},
            "modelPresets": {"old": {"model": "old", "provider": "p"}},
        }
        write_json(self.config, original)
        calls = []
        real_replace = os.replace

        def spy_replace(src, dst):
            staged = read_json(src)
            listing = sorted(os.listdir(self.data_dir))
            calls.append((src, dst, listing, staged))
            return real_replace(src, dst)

        with mock.patch.object(model_config.os, "replace", side_effect=spy_replace):
            result = model_config.write_config(
                self.config,
                api_base="http://10.0.0.10:8000/v1",
                model="qwen3-32b",
                api_key="ATOMIC-SECRET",
            )

        self.assertTrue(result["changed"])
        self.assertEqual(len(calls), 1)
        src, dst, listing, staged = calls[0]
        self.assertEqual(dst, self.config)
        self.assertEqual(os.path.dirname(src), self.data_dir)
        temp_files = [
            name
            for name in listing
            if name != "config.json" and not name.startswith("config.json.bak.")
        ]
        self.assertEqual(temp_files, [os.path.basename(src)])
        preset_name = staged["agents"]["defaults"]["modelPreset"]
        self.assertIn(preset_name, staged["modelPresets"])
        self.assertEqual(staged["modelPresets"][preset_name]["model"], "qwen3-32b")
        self.assertEqual(
            staged["modelPresets"][preset_name]["provider"],
            staged["agents"]["defaults"]["provider"],
        )
        self.assertEqual(staged["modelPresets"][preset_name]["provider"], result["provider"])
        self.assertEqual(staged["agents"]["defaults"]["model"], "qwen3-32b")
        self.assertEqual(staged, read_json(self.config))
        self.assertEqual(len(self.backups()), 1)
        self.assertEqual(
            [n for n in os.listdir(self.data_dir) if n.startswith(".config")], []
        )

    def test_write_cli_has_no_api_key_option(self):
        proc = run_cli(
            [
                "write",
                "--config",
                self.config,
                "--api-base",
                "http://10.0.0.10:8000/v1",
                "--model",
                "qwen3-32b",
                "--api-key",
                TEST_KEY,
            ],
            env={"HOME": self.home},
        )
        self.assertNotEqual(proc.returncode, 0)
        self.assertFalse(os.path.exists(self.config))
        self.assertNotIn(TEST_KEY, proc.stdout)
        self.assertNotIn(TEST_KEY, proc.stderr)

    def test_write_accepts_data_dir_target(self):
        proc = run_cli(
            [
                "write",
                "--data-dir",
                self.data_dir,
                "--api-base",
                "http://10.0.0.10:8000/v1",
                "--model",
                "qwen3-32b",
            ],
            env={"HOME": self.home},
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(parse_json(proc)["config_path"], self.config)
        self.assertTrue(os.path.exists(self.config))


class ModuleHygieneTests(unittest.TestCase):
    def test_module_imports_only_stdlib_and_never_nanobot(self):
        with open(MODULE_PATH, encoding="utf-8") as handle:
            tree = ast.parse(handle.read(), filename=MODULE_PATH)
        roots = set()
        for node in ast.walk(tree):
            if isinstance(node, ast.Import):
                for alias in node.names:
                    roots.add(alias.name.split(".")[0])
            elif isinstance(node, ast.ImportFrom):
                if node.level:
                    raise AssertionError("relative imports are not allowed")
                if node.module:
                    roots.add(node.module.split(".")[0])
        self.assertNotIn("nanobot", roots)
        allowed = {
            "__future__", "argparse", "copy", "datetime", "errno", "json",
            "os", "re", "shutil", "socket", "stat", "sys", "tempfile",
            "time", "typing", "urllib", "http", "ssl", "pathlib",
        }
        self.assertTrue(roots <= allowed, "unexpected imports: %r" % (roots - allowed))

    def test_public_functions_are_importable(self):
        sys.path.insert(0, WEBUI_DIR)
        self.addCleanup(lambda: sys.path.remove(WEBUI_DIR))
        import model_config

        for name in ("normalize_api_base", "fetch_models", "detect_config", "write_config"):
            self.assertTrue(callable(getattr(model_config, name, None)), name)
        self.assertEqual(
            model_config.normalize_api_base("  http://10.0.0.10:8000/v1/models/ "),
            "http://10.0.0.10:8000/v1",
        )


if __name__ == "__main__":
    unittest.main()
