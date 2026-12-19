"""Black-box HTTP tests for the installer WebUI server.

The seam is the real server over HTTP: a random port, a stub driver through
INSTALL_STACK_BIN, and a temp static directory. Nothing imports server code.

Run from the repository root:
  python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'
"""

import http.client
import json
import os
import queue
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.parse

WEBUI_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LAUNCHER = os.path.join(WEBUI_DIR, "start-installer-webui.sh")
STUB_DRIVER = os.path.join(WEBUI_DIR, "tests", "stub-driver.sh")
TOKEN = "test-token-0123456789abcdef"
SECRET = "TOP-SECRET-OUTSIDE-ROOT"

INDEX_HTML = "<!doctype html><title>index</title><p>INDEX-MARKER</p>\n"
PAGE_HTML = "<!doctype html><p>SUB-MARKER</p>\n"
STYLE_CSS = "body { color: #123456; }\n"


def write(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def read_ready(proc, timeout=15):
    """Collect stdout lines until the READY line, then return them."""
    lines = []
    stream = queue.Queue()
    threading.Thread(
        target=lambda: [stream.put(line.rstrip("\n")) for line in proc.stdout],
        daemon=True,
    ).start()
    deadline = time.monotonic() + timeout
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise AssertionError("no READY line within %ss; got %r" % (timeout, lines))
        try:
            line = stream.get(timeout=remaining)
        except queue.Empty:
            continue
        lines.append(line)
        if line.startswith("READY "):
            return lines


class Response:
    def __init__(self, status, headers, body):
        self.status = status
        self.headers = {name.lower(): value for name, value in headers.items()}
        self.body = body

    def text(self):
        return self.body.decode("utf-8", "replace")

    def json(self):
        return json.loads(self.body.decode("utf-8"))


class InstallerServer:
    """The real server process on 127.0.0.1 with a random port."""

    def __init__(self, *, token=TOKEN, env=None, keep_alive=False, idle_timeout=None):
        self.token = token
        self.extra_env = env or {}
        self.keep_alive = keep_alive
        self.idle_timeout = idle_timeout

    def __enter__(self):
        self.tmp = tempfile.mkdtemp(prefix="installer-webui-test-")
        self.static_dir = os.path.join(self.tmp, "static")
        os.makedirs(os.path.join(self.static_dir, "sub"))
        write(os.path.join(self.static_dir, "index.html"), INDEX_HTML)
        write(os.path.join(self.static_dir, "style.css"), STYLE_CSS)
        write(os.path.join(self.static_dir, "sub", "page.html"), PAGE_HTML)
        write(os.path.join(self.tmp, "secret.txt"), SECRET)
        os.symlink(os.path.join(self.tmp, "secret.txt"), os.path.join(self.static_dir, "escape-link"))
        self.stub_dir = os.path.join(self.tmp, "stub")
        os.makedirs(self.stub_dir)
        self.log_path = os.path.join(self.tmp, "requests.log")
        env = dict(os.environ)
        env.update(
            {
                "INSTALLER_WEBUI_TOKEN": self.token,
                "INSTALL_STACK_BIN": STUB_DRIVER,
                "STUB_DIR": self.stub_dir,
            }
        )
        env.update(self.extra_env)
        argv = [
            sys.executable,
            "-m",
            "server",
            "--bind",
            "127.0.0.1",
            "--port",
            "0",
            "--static-dir",
            self.static_dir,
            "--log-file",
            self.log_path,
        ]
        if self.keep_alive:
            argv.append("--keep-alive")
        if self.idle_timeout is not None:
            argv.extend(("--idle-timeout", str(self.idle_timeout)))
        self.proc = subprocess.Popen(
            argv,
            cwd=WEBUI_DIR,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        lines = read_ready(self.proc)
        ready = [line for line in lines if line.startswith("READY ")][0]
        self.url = ready.split(" ", 1)[1].strip()
        self.port = urllib.parse.urlsplit(self.url).port
        return self

    def __exit__(self, *exc_info):
        if self.proc.poll() is None:
            self.proc.terminate()
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        self.proc.stdout.close()
        self.proc.stderr.close()
        shutil.rmtree(self.tmp, ignore_errors=True)
        return False

    def request(self, method, path, *, headers=None, body=None, cookie=None):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        try:
            sent = dict(headers or {})
            if cookie:
                sent["Cookie"] = cookie
            if body is not None and "Content-Type" not in sent:
                sent["Content-Type"] = "application/json"
            payload = body.encode("utf-8") if isinstance(body, str) else body
            connection.request(method, path, body=payload, headers=sent)
            raw = connection.getresponse()
            return Response(raw.status, dict(raw.getheaders()), raw.read())
        finally:
            connection.close()

    def exchange(self):
        response = self.request("GET", "/?token=" + self.token)
        assert response.status == 303, response.text()
        return response.headers["set-cookie"].split(";")[0]

    def stub(self, name):
        path = os.path.join(self.stub_dir, name)
        if not os.path.exists(path):
            return None
        with open(path, encoding="utf-8") as handle:
            return handle.read()

    def stub_argv(self):
        text = self.stub("argv.last")
        return text.splitlines() if text else []

    def set_mode(self, mode):
        write(os.path.join(self.stub_dir, "mode"), mode)


class LauncherTests(unittest.TestCase):
    def test_missing_python3_is_actionable(self):
        with tempfile.TemporaryDirectory() as empty_bin:
            env = dict(os.environ, PATH=empty_bin)
            proc = subprocess.run(
                ["/bin/bash", LAUNCHER, "--port", "0"],
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
        self.assertEqual(proc.returncode, 1)
        self.assertIn("python3", proc.stderr)
        self.assertIn("apt install python3", proc.stderr)

    def _banner(self, bind):
        env = dict(os.environ, INSTALL_STACK_BIN=STUB_DRIVER)
        proc = subprocess.Popen(
            [LAUNCHER, "--port", "0", "--bind", bind],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            return read_ready(proc)
        finally:
            proc.terminate()
            proc.wait(timeout=10)
            proc.stdout.close()
            proc.stderr.close()

    def test_banner_shows_address_lan_warning_and_log(self):
        lines = self._banner("0.0.0.0")
        text = "\n".join(lines)
        self.assertIn("访问地址: http://", text)
        self.assertIn("警告", text)
        self.assertIn("仅限可信内网", text)
        log_line = [line for line in lines if "日志: " in line][0]
        log_path = log_line.split("日志: ", 1)[1].strip()
        try:
            self.assertTrue(os.path.isfile(log_path), log_path)
        finally:
            shutil.rmtree(os.path.dirname(log_path), ignore_errors=True)

    def test_loopback_bind_has_no_lan_warning(self):
        lines = self._banner("127.0.0.1")
        self.assertFalse([line for line in lines if "警告" in line])
        self.assertTrue([line for line in lines if "访问地址: http://127.0.0.1:" in line])


class HttpTests(unittest.TestCase):
    def test_token_exchange_sets_strict_cookie_and_redirects(self):
        with InstallerServer() as server:
            response = server.request("GET", "/?token=" + server.token)
            self.assertEqual(response.status, 303)
            self.assertEqual(response.headers["location"], "/")
            cookie = response.headers["set-cookie"]
            self.assertIn("HttpOnly", cookie)
            self.assertIn("SameSite=Strict", cookie)
            self.assertIn("Path=/", cookie)
            page = server.request("GET", "/", cookie=cookie.split(";")[0])
            self.assertEqual(page.status, 200)
            self.assertIn("INDEX-MARKER", page.text())

    def test_token_is_single_use_with_identical_error_page(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            reused = server.request("GET", "/?token=" + server.token, cookie=cookie)
            bogus = server.request("GET", "/?token=not-the-token")
            self.assertEqual(reused.status, 403)
            self.assertEqual(reused.status, bogus.status)
            self.assertEqual(reused.text(), bogus.text())
            self.assertNotIn(server.token, reused.text())
            self.assertNotIn("not-the-token", bogus.text())
            self.assertNotIn("INDEX-MARKER", reused.text())

    def test_non_ascii_token_gets_error_page_instead_of_disconnect(self):
        with InstallerServer() as server:
            response = server.request("GET", "/?token=%C3%A9")
            self.assertEqual(response.status, 403)
            self.assertEqual(response.headers["content-type"], "text/html; charset=utf-8")

    def test_api_requires_session(self):
        with InstallerServer() as server:
            self.assertEqual(server.request("POST", "/api/detect", body="{}").status, 401)
            self.assertEqual(server.request("GET", "/api/state").status, 401)
            self.assertEqual(server.request("GET", "/").status, 403)

    def test_write_requires_json_content_type(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            response = server.request(
                "POST",
                "/api/detect",
                body="{}",
                headers={"Content-Type": "text/plain"},
                cookie=cookie,
            )
            self.assertEqual(response.status, 415)

    def test_write_rejects_untrusted_origin_host_and_fetch_site(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            bad_origin = server.request(
                "POST", "/api/detect", body="{}", headers={"Origin": "http://evil.example"}, cookie=cookie
            )
            self.assertEqual(bad_origin.status, 403)
            cross_site = server.request(
                "POST", "/api/detect", body="{}", headers={"Sec-Fetch-Site": "cross-site"}, cookie=cookie
            )
            self.assertEqual(cross_site.status, 403)
            bad_host = server.request(
                "POST", "/api/detect", body="{}", headers={"Host": "evil.example"}, cookie=cookie
            )
            self.assertEqual(bad_host.status, 403)
            same_origin = server.request(
                "POST",
                "/api/detect",
                body="{}",
                headers={
                    "Origin": "http://127.0.0.1:%d" % server.port,
                    "Sec-Fetch-Site": "same-origin",
                },
                cookie=cookie,
            )
            self.assertEqual(same_origin.status, 200)

    def test_host_must_be_local_ip_literal_or_localhost(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            external = "8.8.8.8:%d" % server.port
            rejected = server.request(
                "POST",
                "/api/detect",
                body="{}",
                headers={"Host": external, "Origin": "http://" + external},
                cookie=cookie,
            )
            self.assertEqual(rejected.status, 403)
            localhost = "localhost:%d" % server.port
            accepted = server.request(
                "POST",
                "/api/detect",
                body="{}",
                headers={"Host": localhost, "Origin": "http://" + localhost},
                cookie=cookie,
            )
            self.assertEqual(accepted.status, 200)

    def test_bad_host_post_closes_connection_instead_of_reparsing_body(self):
        with InstallerServer() as server:
            smuggled = "GET /api/state HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n\r\n" % server.port
            request = (
                "POST /api/detect HTTP/1.1\r\nHost: evil.example\r\n"
                "Content-Type: application/json\r\nContent-Length: %d\r\n\r\n%s"
                % (len(smuggled), smuggled)
            )
            with socket.create_connection(("127.0.0.1", server.port), timeout=5) as sock:
                sock.sendall(request.encode("ascii"))
                data = b""
                while True:
                    chunk = sock.recv(4096)
                    if not chunk:
                        break
                    data += chunk
            self.assertEqual(data.count(b"HTTP/1.1 "), 1)
            self.assertIn(b"HTTP/1.1 403", data)

    def test_detect_returns_structured_result_and_stores_it(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            response = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(response.status, 200)
            payload = response.json()
            self.assertEqual(payload["rc"], 0)
            self.assertEqual([item["id"] for item in payload["items"]], ["os", "gpu"])
            self.assertEqual(
                payload["components"][1],
                {"id": "asr", "ok": False, "reason": "ASR 需要 docker"},
            )
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "detect"])
            self.assertNotIn("--gw-port", argv)
            state = server.request("GET", "/api/state", cookie=cookie).json()
            self.assertEqual(state["detect"]["items"][0]["id"], "os")
            env_dump = server.stub("env.last") or ""
            self.assertNotIn("INSTALLER_WEBUI_TOKEN", env_dump)
            self.assertNotIn(server.token, env_dump)

    def test_validate_stores_form_and_results_for_refresh(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            body = json.dumps({"gw_port": "0", "prefix": "/tmp/prefix"})
            response = server.request("POST", "/api/validate", body=body, cookie=cookie)
            self.assertEqual(response.status, 200)
            payload = response.json()
            self.assertEqual(payload["rc"], 1)
            self.assertEqual(
                payload["fields"][0],
                {"field": "gw_port", "ok": False, "reason": "无效端口：0"},
            )
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "validate"])
            self.assertEqual(argv[argv.index("--gw-port") + 1], "0")
            self.assertEqual(argv[argv.index("--prefix") + 1], "/tmp/prefix")
            first = server.request("GET", "/api/state", cookie=cookie).json()
            second = server.request("GET", "/api/state", cookie=cookie).json()
            self.assertEqual(first, second)
            self.assertEqual(first["form"], {"gw_port": "0", "prefix": "/tmp/prefix"})
            self.assertEqual(first["validation"]["gw_port"], {"ok": False, "reason": "无效端口：0"})
            self.assertEqual(first["validation"]["prefix"], {"ok": True, "reason": ""})

    def test_malformed_fields_are_rejected_before_the_driver(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            for payload in (
                {"gw_port": "-1"},
                {"gw_port": "80\n--evil"},
                {"nope": "x"},
                {"prefix": ["/tmp"]},
            ):
                response = server.request(
                    "POST", "/api/validate", body=json.dumps(payload), cookie=cookie
                )
                self.assertEqual(response.status, 400, payload)
            self.assertIsNone(server.stub("argv.last"))

    def test_enum_fields_accept_only_known_values(self):
        with InstallerServer() as server:
            cookie = server.exchange()

            def post(payload):
                return server.request("POST", "/api/validate", body=json.dumps(payload), cookie=cookie)

            accepted = post({"resident_mode": "pm2", "components": "main,tts", "lan_mode": "off"})
            self.assertEqual(accepted.status, 200)
            argv = server.stub_argv()
            self.assertEqual(argv[argv.index("--resident") + 1], "pm2")
            self.assertEqual(argv[argv.index("--components") + 1], "main,tts")
            self.assertEqual(argv[argv.index("--lan") + 1], "off")
            for payload in (
                {"resident_mode": "zzz"},
                {"components": ",,,"},
                {"components": "zzz"},
                {"components": "main,main"},
                {"lan_mode": "maybe"},
            ):
                self.assertEqual(post(payload).status, 400, payload)

    def test_hostile_json_bodies_get_400_without_dropping_connection(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            for body in ("1" * 5000, "[" * 10000 + "]" * 10000):
                response = server.request("POST", "/api/detect", body=body, cookie=cookie)
                self.assertEqual(response.status, 400, body[:8])
                self.assertEqual(response.json()["error"], "bad_json")

    def test_static_files_are_served_within_root(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            index = server.request("GET", "/", cookie=cookie)
            self.assertEqual(index.status, 200)
            self.assertIn("INDEX-MARKER", index.text())
            css = server.request("GET", "/style.css", cookie=cookie)
            self.assertEqual(css.headers["content-type"], "text/css; charset=utf-8")
            self.assertIn("#123456", css.text())
            sub = server.request("GET", "/sub/page.html", cookie=cookie)
            self.assertIn("SUB-MARKER", sub.text())

    def test_static_guard_blocks_traversal_and_symlink_escape(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            for path in (
                "/../secret.txt",
                "/%2e%2e/secret.txt",
                "/..%2fsecret.txt",
                "/sub/%2e%2e/%2e%2e/secret.txt",
                "/%2e%2e%2fsecret.txt",
                "/..%00/secret.txt",
                "/secret.txt%00",
                "/escape-link",
            ):
                response = server.request("GET", path, cookie=cookie)
                self.assertEqual(response.status, 404, path)
                self.assertNotIn(SECRET, response.text(), path)

    def test_security_headers_on_every_response(self):
        with InstallerServer() as server:
            redirect = server.request("GET", "/?token=" + server.token)
            cookie = redirect.headers["set-cookie"].split(";")[0]
            responses = [
                redirect,
                server.request("GET", "/", cookie=cookie),
                server.request("GET", "/api/state"),
                server.request("GET", "/?token=used", cookie=cookie),
                server.request("GET", "/%2e%2e/secret.txt", cookie=cookie),
            ]
            for response in responses:
                for name in (
                    "cache-control",
                    "referrer-policy",
                    "x-content-type-options",
                    "content-security-policy",
                ):
                    self.assertIn(name, response.headers)
                self.assertEqual(response.headers["cache-control"], "no-store")
                self.assertEqual(response.headers["content-security-policy"], "default-src 'self'")
                self.assertEqual(response.headers["x-content-type-options"], "nosniff")
                self.assertEqual(response.headers["referrer-policy"], "no-referrer")

    def test_request_log_omits_token_query_and_cookie(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            server.request("POST", "/api/detect", body="{}", cookie=cookie)
            server.request("GET", "/api/state", cookie=cookie)
            time.sleep(0.1)
            with open(server.log_path, encoding="utf-8") as handle:
                log = handle.read()
            self.assertNotIn(server.token, log)
            self.assertNotIn("token=", log)
            self.assertNotIn("?", log)
            self.assertNotIn("Cookie", log)
            self.assertNotIn(cookie.split("=", 1)[1], log)
            self.assertIn("GET / 303", log)
            self.assertIn("POST /api/detect 200", log)
            self.assertIn("GET /api/state 200", log)

    def test_log_file_refuses_symlinks_and_is_private(self):
        with tempfile.TemporaryDirectory() as tmp:
            victim = os.path.join(tmp, "victim.txt")
            write(victim, "KEEP")
            link = os.path.join(tmp, "requests.log")
            os.symlink(victim, link)
            env = dict(os.environ, INSTALLER_WEBUI_TOKEN=TOKEN, INSTALL_STACK_BIN=STUB_DRIVER)
            proc = subprocess.run(
                [sys.executable, "-m", "server", "--port", "0", "--log-file", link],
                cwd=WEBUI_DIR,
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(proc.returncode, 1, proc.stderr)
            with open(victim, encoding="utf-8") as handle:
                self.assertEqual(handle.read(), "KEEP")
        with InstallerServer() as server:
            self.assertEqual(os.stat(server.log_path).st_mode & 0o777, 0o600)

    def test_concurrent_driver_start_returns_409(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            server.set_mode("sleep")
            first = {}

            def run_first():
                first["response"] = server.request("POST", "/api/detect", body="{}", cookie=cookie)

            thread = threading.Thread(target=run_first)
            thread.start()
            argv_path = os.path.join(server.stub_dir, "argv.last")
            deadline = time.monotonic() + 10
            while not os.path.exists(argv_path) and time.monotonic() < deadline:
                time.sleep(0.01)
            second = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(second.status, 409)
            thread.join(timeout=10)
            self.assertEqual(first["response"].status, 200)
            server.set_mode("normal")
            third = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(third.status, 200)

    def test_protocol_failure_returns_502_and_server_keeps_running(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            server.set_mode("garbage")
            response = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(response.status, 502)
            server.set_mode("normal")
            again = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(again.status, 200)

    def test_sessions_die_with_the_server(self):
        with InstallerServer() as first:
            cookie = first.exchange()
            self.assertEqual(first.request("GET", "/api/state", cookie=cookie).status, 200)
        with InstallerServer() as second:
            self.assertEqual(second.request("GET", "/api/state", cookie=cookie).status, 401)
            self.assertEqual(second.request("GET", "/", cookie=cookie).status, 403)

    def test_idle_timeout_expires_session(self):
        with InstallerServer(idle_timeout=0.3) as server:
            cookie = server.exchange()
            time.sleep(0.6)
            self.assertEqual(server.request("GET", "/api/state", cookie=cookie).status, 401)

    def test_keep_alive_disables_idle_timeout(self):
        with InstallerServer(idle_timeout=0.3, keep_alive=True) as server:
            cookie = server.exchange()
            time.sleep(0.6)
            self.assertEqual(server.request("GET", "/api/state", cookie=cookie).status, 200)


if __name__ == "__main__":
    unittest.main()
