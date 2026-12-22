"""Black-box HTTP tests for the installer WebUI server.

The seam is the real server over HTTP: a random port, a stub driver through
INSTALL_STACK_BIN, and a temp static directory. Nothing imports server code.

Run from the repository root:
  python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'
"""

import http.client
import http.server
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
MODEL_KEY = "sk-test-MODEL-SECRET-key-04-9f3a"
MODEL_KEY_OTHER = "sk-test-MODEL-SECRET-other-04-7b2c"
MODEL_RESULT_KEYS = ("configured", "provider", "preset", "model", "api_base", "config_path")
MODEL_STATE_KEYS = (
    "api_base",
    "provider",
    "preset",
    "model",
    "has_api_key",
    "source",
    "models",
    "selected",
    "status",
    "message",
    "existing_model",
)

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
        try:
            self.stderr_text = self.proc.stderr.read()
        except (OSError, ValueError):
            self.stderr_text = ""
        self.proc.stdout.close()
        self.proc.stderr.close()
        shutil.rmtree(self.tmp, ignore_errors=True)
        return False

    def request(self, method, path, *, headers=None, body=None, cookie=None, timeout=10):
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=timeout)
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

    def set_install_mode(self, mode):
        write(os.path.join(self.stub_dir, "install_mode"), mode)

    def set_uninstall_mode(self, mode):
        write(os.path.join(self.stub_dir, "uninstall_mode"), mode)

    def set_installed(self, components):
        write(os.path.join(self.stub_dir, "installed"), components)

    def install_count(self):
        path = os.path.join(self.stub_dir, "invocations.log")
        if not os.path.exists(path):
            return 0
        with open(path, encoding="utf-8") as handle:
            return len(handle.read().splitlines())

    def uninstall_count(self):
        path = os.path.join(self.stub_dir, "invocations.log")
        if not os.path.exists(path):
            return 0
        with open(path, encoding="utf-8") as handle:
            return sum(1 for line in handle if line.strip() == "uninstall")


def wait_until(predicate, timeout=10, interval=0.03, message="condition not reached"):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = predicate()
        if value:
            return value
        time.sleep(interval)
    raise AssertionError(message)


def pid_alive(pid):
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    return True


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

    def test_launcher_finds_server_under_flat_delivery_webui(self):
        with tempfile.TemporaryDirectory() as tmp:
            webui_dir = os.path.join(tmp, "webui")
            shutil.copytree(os.path.join(WEBUI_DIR, "server"), os.path.join(webui_dir, "server"))
            shutil.copytree(os.path.join(WEBUI_DIR, "app"), os.path.join(webui_dir, "app"))
            launcher = os.path.join(tmp, "start-installer-webui.sh")
            shutil.copy2(LAUNCHER, launcher)
            env = dict(os.environ, INSTALL_STACK_BIN=STUB_DRIVER)
            proc = subprocess.Popen(
                [launcher, "--port", "0", "--bind", "127.0.0.1"],
                cwd=tmp,
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                lines = read_ready(proc)
                self.assertTrue(any(line.startswith("READY ") for line in lines), lines)
            finally:
                if proc.poll() is None:
                    proc.terminate()
                try:
                    proc.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
                for stream in (proc.stdout, proc.stderr):
                    if stream is not None:
                        stream.close()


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

    def test_dirs_requires_session_and_trust_checks(self):
        with InstallerServer() as server:
            self.assertEqual(server.request("GET", "/api/dirs").status, 401)
            cookie = server.exchange()
            ok = server.request("GET", "/api/dirs", cookie=cookie)
            self.assertEqual(ok.status, 200, ok.text())
            bad_origin = server.request(
                "GET",
                "/api/dirs",
                cookie=cookie,
                headers={"Origin": "http://evil.example"},
            )
            self.assertEqual(bad_origin.status, 403)
            self.assertEqual(bad_origin.json()["error"], "bad_origin")
            cross_site = server.request(
                "GET",
                "/api/dirs",
                cookie=cookie,
                headers={"Sec-Fetch-Site": "cross-site"},
            )
            self.assertEqual(cross_site.status, 403)
            self.assertEqual(cross_site.json()["error"], "cross_site")

    def test_dirs_lists_only_directories_and_rejects_bad_paths(self):
        with tempfile.TemporaryDirectory(prefix="installer-dirs-") as root:
            home = os.path.realpath(os.path.join(root, "home"))
            alpha = os.path.join(home, "alpha")
            nested = os.path.join(alpha, "nested")
            beta = os.path.join(home, "beta")
            os.makedirs(nested)
            os.makedirs(beta)
            secret_file = os.path.join(home, "secret.txt")
            write(secret_file, SECRET + "\n")
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                default = server.request("GET", "/api/dirs", cookie=cookie)
                self.assertEqual(default.status, 200, default.text())
                payload = default.json()
                self.assertEqual(payload["path"], home)
                self.assertEqual(payload["home"], home)
                self.assertEqual(payload["parent"], os.path.dirname(home))
                names = [entry["name"] for entry in payload["dirs"]]
                self.assertIn("alpha", names)
                self.assertIn("beta", names)
                self.assertNotIn("secret.txt", names)
                self.assertIn(alpha, [entry["path"] for entry in payload["dirs"]])
                self.assertNotIn("secret", default.text())
                self.assertNotIn(SECRET, default.text())
                self.assertNotIn("\x00", default.text())

                quoted = urllib.parse.quote(alpha, safe="")
                sub = server.request("GET", "/api/dirs?path=" + quoted, cookie=cookie)
                self.assertEqual(sub.status, 200, sub.text())
                sub_payload = sub.json()
                self.assertEqual(sub_payload["path"], alpha)
                self.assertEqual(sub_payload["parent"], home)
                self.assertEqual([entry["name"] for entry in sub_payload["dirs"]], ["nested"])

                for path in (
                    os.path.join(home, "secret.txt"),
                    os.path.join(home, "missing"),
                    "relative/path",
                    "/tmp/../etc",
                    "/etc/passwd",
                ):
                    bad = server.request(
                        "GET",
                        "/api/dirs?path=" + urllib.parse.quote(path, safe=""),
                        cookie=cookie,
                    )
                    self.assertEqual(bad.status, 400, path)
                    body = bad.json()
                    self.assertEqual(body["error"], "bad_path")
                    self.assertTrue(body["message"])
                    self.assertNotIn(SECRET, bad.text())

                if hasattr(os, "geteuid") and os.geteuid() != 0:
                    locked = os.path.join(home, "locked")
                    os.makedirs(locked)
                    os.chmod(locked, 0)
                    try:
                        denied = server.request(
                            "GET",
                            "/api/dirs?path=" + urllib.parse.quote(locked, safe=""),
                            cookie=cookie,
                        )
                        self.assertEqual(denied.status, 400)
                        self.assertIn("权限", denied.json()["message"])
                    finally:
                        os.chmod(locked, 0o700)

                with open(server.log_path, encoding="utf-8") as handle:
                    log_text = handle.read()
                self.assertIn("/api/dirs", log_text)
                self.assertNotIn("alpha", log_text)
                self.assertNotIn(server.token, log_text)
                self.assertNotIn(root, log_text)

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
            self.assertEqual([item["id"] for item in payload["items"]], ["os", "gpu", "tts", "asr"])
            self.assertEqual(payload["items"][2]["state"], "warn")
            self.assertIn("voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/", payload["items"][2]["value"])
            self.assertIn("仅测 main+extras 时可不勾选", payload["items"][2]["reason"])
            self.assertEqual(payload["items"][3]["state"], "warn")
            self.assertIn("voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/", payload["items"][3]["value"])
            self.assertEqual(
                payload["components"][1],
                {"id": "asr", "ok": False, "reason": "ASR 需要 docker"},
            )
            self.assertEqual(payload["defaults"]["prefix"], "/home/installer/dct-ai")
            self.assertEqual(payload["defaults"]["data_dir"], "/home/installer/dct-ai/data")
            self.assertEqual(payload["defaults"]["gw_port"], "18790")
            self.assertEqual(payload["defaults"]["ws_port"], "8765")
            self.assertEqual(payload["defaults"]["tts_port"], "8081")
            self.assertEqual(payload["defaults"]["asr_port"], "9100")
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "detect"])
            self.assertNotIn("--gw-port", argv)
            state = server.request("GET", "/api/state", cookie=cookie).json()
            self.assertEqual(state["detect"]["items"][0]["id"], "os")
            self.assertEqual(state["defaults"], payload["defaults"])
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

    def test_blank_fields_fall_back_to_defaults_and_clear_old_overrides(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            detect = self._post(server, cookie, "/api/detect", {})
            self.assertEqual(detect.status, 200)
            defaults = detect.json()["defaults"]
            seed = self._post(
                server,
                cookie,
                "/api/validate",
                {"prefix": "/srv/custom", "gw_port": "18888"},
            )
            self.assertEqual(seed.status, 200)
            state = self._state(server, cookie)
            self.assertEqual(state["form"], {"prefix": "/srv/custom", "gw_port": "18888"})
            cleared = self._post(server, cookie, "/api/form", {"prefix": ""})
            self.assertEqual(cleared.status, 200)
            self.assertEqual(cleared.json()["form"], {})
            state = self._state(server, cookie)
            self.assertEqual(state["form"], {"gw_port": "18888"})
            self.assertEqual(state["defaults"], defaults)
            blank = self._post(server, cookie, "/api/validate", {"gw_port": ""})
            self.assertEqual(blank.status, 200)
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "validate"])
            self.assertNotIn("--gw-port", argv)
            self.assertNotIn("--prefix", argv)
            state = self._state(server, cookie)
            self.assertEqual(state["form"], {})
            self.assertEqual(state["defaults"]["gw_port"], defaults["gw_port"])
            self.assertEqual(state["defaults"]["prefix"], defaults["prefix"])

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
                self.assertIn(response.json()["error"], ("bad_json", "bad_field"))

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

    def test_idle_timeout_shuts_down_server(self):
        with InstallerServer(idle_timeout=0.4) as server:
            server.exchange()
            try:
                returncode = server.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.fail("idle server did not exit")
            self.assertEqual(returncode, 0)

    def test_keep_alive_disables_idle_timeout(self):
        with InstallerServer(idle_timeout=0.3, keep_alive=True) as server:
            cookie = server.exchange()
            time.sleep(0.6)
            self.assertEqual(server.request("GET", "/api/state", cookie=cookie).status, 200)

    def _start_install(self, server, cookie, payload=None):
        response = server.request(
            "POST",
            "/api/task",
            body=json.dumps({"action": "start", **(payload or {})}),
            cookie=cookie,
        )
        self.assertEqual(response.status, 200, response.text())
        return response.json()["task"]

    def _state(self, server, cookie):
        response = server.request("GET", "/api/state", cookie=cookie)
        self.assertEqual(response.status, 200, response.text())
        return response.json()

    def _wait_task(self, server, cookie, predicate, timeout=10):
        def check():
            state = self._state(server, cookie)
            task = state.get("task")
            return state if task is not None and predicate(task, state) else None

        return wait_until(check, timeout=timeout, message="task condition not reached")

    def test_install_lock_argv_events_progress_and_one_task(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            seed = server.request(
                "POST",
                "/api/validate",
                body=json.dumps({"prefix": "/srv/dct", "gw_port": "18888", "components": "main,tts"}),
                cookie=cookie,
            )
            self.assertEqual(seed.status, 200)
            server.set_install_mode("slow")
            task = self._start_install(server, cookie)
            self.assertEqual(task["status"], "running")
            self.assertEqual(task["kind"], "install")
            planned = self._wait_task(server, cookie, lambda t, s: t["progress"]["total"] == 4)
            self.assertEqual(planned["screen"], "progress")
            self.assertEqual(planned["task"]["steps"][0]["id"], "main")
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "install"])
            self.assertEqual(argv[argv.index("--prefix") + 1], "/srv/dct")
            self.assertEqual(argv[argv.index("--gw-port") + 1], "18888")
            self.assertEqual(argv[argv.index("--components") + 1], "main,tts")
            second = server.request(
                "POST", "/api/task", body=json.dumps({"action": "start"}), cookie=cookie
            )
            self.assertEqual(second.status, 409)
            detect = server.request("POST", "/api/detect", body="{}", cookie=cookie)
            self.assertEqual(detect.status, 409)
            early_retry = server.request(
                "POST", "/api/task", body=json.dumps({"action": "retry"}), cookie=cookie
            )
            self.assertEqual(early_retry.status, 409)
            state = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            self.assertEqual(state["screen"], "result")
            final = state["task"]
            self.assertEqual(final["exit_code"], 0)
            self.assertEqual(final["progress"], {"done": 4, "total": 4, "percent": 100})
            self.assertEqual(final["steps"][0]["id"], "main")
            self.assertEqual(final["steps"][0]["title"], "安装主程序")
            self.assertEqual(final["steps"][0]["duration_ms"], 350)
            self.assertTrue(all(step["state"] == "done" for step in final["steps"]))
            again = server.request(
                "POST", "/api/task", body=json.dumps({"action": "start"}), cookie=cookie
            )
            self.assertEqual(again.status, 409)
            self.assertEqual(server.install_count(), 1)

    def test_install_start_payload_fields_seed_argv(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            server.set_install_mode("normal")
            response = server.request(
                "POST",
                "/api/task",
                body=json.dumps(
                    {"action": "start", "prefix": "/srv/from-start", "components": "main"}
                ),
                cookie=cookie,
            )
            self.assertEqual(response.status, 200, response.text())
            wait_until(lambda: server.stub("argv.last"), message="driver never started")
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "install"])
            self.assertEqual(argv[argv.index("--prefix") + 1], "/srv/from-start")
            self.assertEqual(argv[argv.index("--components") + 1], "main")
            self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            state = self._state(server, cookie)
            self.assertEqual(state["form"]["prefix"], "/srv/from-start")

    def test_install_progress_state_and_log_offset_polling_survive_refresh(self):
        expected = [
            "line-1 main start",
            "line-2 main progress",
            "line-3 config start",
            "line-4 gateway start",
            "line-5 tts start",
            "line-6 tts done",
        ]
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            server.set_install_mode("slow")
            first = self._start_install(server, cookie)
            first_id = first["id"]
            running = self._wait_task(
                server,
                cookie,
                lambda t, s: t["progress"]["done"] >= 1 and t["log_offset"] > 0,
            )
            self.assertEqual(running["screen"], "progress")
            self.assertEqual(running["task"]["id"], first_id)
            self.assertGreater(running["task"]["elapsed_ms"], 0)
            self.assertEqual(running["task"]["progress"]["percent"], 25)
            self.assertTrue(running["task"]["log_tail"])
            refreshed = self._state(server, cookie)
            self.assertEqual(refreshed["screen"], "progress")
            self.assertEqual(refreshed["task"]["id"], first_id)
            collected = []
            offset = 0
            while True:
                chunk = server.request("GET", "/api/log?offset=%d" % offset, cookie=cookie)
                self.assertEqual(chunk.status, 200, chunk.text())
                payload = chunk.json()
                self.assertEqual(payload["offset"], offset)
                self.assertGreaterEqual(payload["next_offset"], offset)
                collected.extend(payload["lines"])
                offset = payload["next_offset"]
                state = self._state(server, cookie)
                if state["task"]["status"] in ("succeeded", "failed") and offset >= state["task"]["log_offset"]:
                    break
                time.sleep(0.04)
            self.assertEqual(collected, expected)
            final = self._state(server, cookie)
            self.assertEqual(final["task"]["status"], "succeeded")
            self.assertEqual(final["task"]["log_offset"], offset)
            tail_chunk = server.request("GET", "/api/log?offset=%d" % offset, cookie=cookie).json()
            self.assertEqual(tail_chunk["lines"], [])
            self.assertTrue(tail_chunk["complete"])
            full_log = server.request("GET", "/api/log", cookie=cookie)
            self.assertEqual(full_log.status, 200)
            self.assertTrue(full_log.headers["content-type"].startswith("text/plain"))
            self.assertEqual(full_log.text().splitlines(), expected)
            self.assertEqual(server.install_count(), 1)

    def test_install_failure_commands_reach_driver_stdin_and_match_state(self):
        cases = {
            "retry": {
                "status": "succeeded",
                "exit_code": 0,
                "steps": [("main", "done"), ("config", "done"), ("gateway", "done")],
                "failed": [],
                "percent": 100,
            },
            "skip": {
                "status": "failed",
                "exit_code": 1,
                "steps": [("main", "done"), ("config", "skipped"), ("gateway", "done")],
                "failed": ["config"],
                "percent": 100,
            },
            "abort": {
                "status": "failed",
                "exit_code": 1,
                "steps": [("main", "done"), ("config", "aborted"), ("gateway", "pending")],
                "failed": ["config"],
                "percent": 67,
            },
        }
        for command, expected in cases.items():
            with self.subTest(command=command), InstallerServer(keep_alive=True) as server:
                cookie = server.exchange()
                server.set_install_mode("fail")
                self._start_install(server, cookie)
                waiting = self._wait_task(server, cookie, lambda t, s: t["status"] == "awaiting")
                self.assertEqual(waiting["task"]["failed_step"], "config")
                self.assertEqual(waiting["task"]["progress"]["percent"], 33)
                response = server.request(
                    "POST", "/api/task", body=json.dumps({"action": command}), cookie=cookie
                )
                self.assertEqual(response.status, 200, response.text())
                commands_path = os.path.join(server.stub_dir, "commands.log")
                wait_until(lambda: os.path.exists(commands_path), message="driver got no command")
                with open(commands_path, encoding="utf-8") as handle:
                    sent = json.loads(handle.read())
                self.assertEqual(sent, {"cmd": command})
                state = self._wait_task(
                    server, cookie, lambda t, s: t["status"] in ("succeeded", "failed")
                )
                task = state["task"]
                self.assertEqual(state["screen"], "result")
                self.assertEqual(task["status"], expected["status"])
                self.assertEqual(task["exit_code"], expected["exit_code"])
                self.assertEqual(
                    [(step["id"], step["state"]) for step in task["steps"]],
                    expected["steps"],
                )
                self.assertEqual(task["progress"]["percent"], expected["percent"])
                self.assertEqual(task["result"]["failed"], expected["failed"])
                if command == "abort":
                    driver_pid = int((server.stub("install.pid") or "").strip())
                    wait_until(lambda: not pid_alive(driver_pid), message="aborted driver lingered")

    def test_task_errors_and_invalid_actions(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self.assertEqual(server.request("GET", "/api/task", cookie=cookie).status, 405)
            self.assertEqual(
                server.request("POST", "/api/task", body=json.dumps({"action": "bogus"}), cookie=cookie).status,
                400,
            )
            self.assertEqual(
                server.request("POST", "/api/task", body=json.dumps({"action": "retry"}), cookie=cookie).status,
                409,
            )
            self.assertEqual(
                server.request("POST", "/api/task", body=json.dumps({"action": "start", "prefix": "-bad"}), cookie=cookie).status,
                400,
            )
            self.assertEqual(server.request("GET", "/api/log", cookie=cookie).status, 404)
            self.assertEqual(server.request("GET", "/api/report", cookie=cookie).status, 404)
            server.set_install_mode("garbage")
            self._start_install(server, cookie)
            state = self._wait_task(server, cookie, lambda t, s: t["status"] == "failed")
            self.assertEqual(state["task"]["exit_code"], 1)
            self.assertIn("JSON", state["task"]["error"])
            self.assertEqual(
                server.request("GET", "/api/log?offset=bad", cookie=cookie).status, 400
            )
            self.assertEqual(
                server.request("GET", "/api/log?offset=999999", cookie=cookie).status, 400
            )
            server.set_install_mode("normal")
            for path in ("/api/task", "/api/log", "/api/report"):
                method = "POST" if path == "/api/task" else "GET"
                response = server.request(method, path, body="{}" if method == "POST" else None, cookie="x=y")
                self.assertEqual(response.status, 401, path)

    def test_install_result_report_full_log_and_platform_hidden(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            server.set_install_mode("normal")
            started = self._start_install(server, cookie)
            state = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            task = state["task"]
            self.assertEqual(task["id"], started["id"])
            self.assertEqual(state["screen"], "result")
            self.assertEqual(task["exit_code"], 0)
            result = task["result"]
            self.assertEqual(result["exit_code"], 0)
            self.assertEqual(
                set(result["extension_values"]), {"gateway", "tts", "client_id"}
            )
            self.assertEqual(result["extension_values"]["client_id"], "dct-extension")
            self.assertNotIn("platform", result["extension_values"])
            self.assertNotIn("platform.invalid", json.dumps(result, ensure_ascii=False))
            self.assertEqual(
                set(result["addresses"]), {"gateway", "health", "tts"}
            )
            self.assertEqual(result["transcript_json"], '"transcription": {"enabled": true}')
            self.assertEqual(result["kept"], ["config"])
            self.assertEqual(
                [(step["id"], step["state"]) for step in task["steps"]],
                [("main", "done"), ("config", "already_ready"), ("gateway", "done")],
            )
            report = server.request("GET", "/api/report", cookie=cookie)
            self.assertEqual(report.status, 200)
            self.assertTrue(report.headers["content-type"].startswith("text/markdown"))
            with open(os.path.join(server.stub_dir, "report.md"), "rb") as handle:
                expected_report = handle.read()
            self.assertEqual(report.body, expected_report)
            self.assertIn("STUB-REPORT-MARKER", report.text())
            with_query = server.request("GET", "/api/report?path=/etc/passwd", cookie=cookie)
            self.assertEqual(with_query.body, expected_report)
            full_log = server.request("GET", "/api/log", cookie=cookie)
            self.assertEqual(
                full_log.text().splitlines(),
                ["==> step main start", "main installed", "已就绪：config", "gateway started"],
            )

    def _post(self, server, cookie, path, payload=None):
        return server.request("POST", path, body=json.dumps(payload or {}), cookie=cookie)

    def _enter_uninstall(self, server, cookie):
        response = self._post(server, cookie, "/api/mode", {"mode": "uninstall"})
        self.assertEqual(response.status, 200, response.text())
        detect = self._post(server, cookie, "/api/detect", {})
        self.assertEqual(detect.status, 200, detect.text())
        return detect.json()

    def _task_argv(self, server, timeout=10):
        wait_until(
            lambda: "--report-dir" not in server.stub_argv(),
            timeout=timeout,
            message="uninstall task driver never started",
        )
        return server.stub_argv()

    def test_mode_switch_resets_drafts_and_is_blocked_by_a_task(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            seed = self._post(server, cookie, "/api/validate", {"prefix": "/srv/dct"})
            self.assertEqual(seed.status, 200)
            self.assertEqual(self._state(server, cookie)["form"], {"prefix": "/srv/dct"})
            switched = self._post(server, cookie, "/api/mode", {"mode": "uninstall"})
            self.assertEqual(switched.status, 200, switched.text())
            state = switched.json()
            self.assertEqual(state["mode"], "uninstall")
            self.assertEqual(state["screen"], "detect")
            self.assertEqual(state["form"], {})
            self.assertEqual(state["validation"], {})
            self.assertEqual(state["detect"], {"items": [], "components": []})
            self.assertEqual(state["defaults"], {})
            self.assertEqual(
                state["uninstall"]["form"],
                {"components": "", "purge": False, "purge_data": False, "data_confirm": False},
            )
            back = self._post(server, cookie, "/api/mode", {"mode": "install"})
            self.assertEqual(back.status, 200)
            self.assertEqual(back.json()["mode"], "install")
            self.assertEqual(back.json()["form"], {})
            self.assertEqual(self._post(server, cookie, "/api/mode", {"mode": "bogus"}).status, 400)
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            server.set_install_mode("hang")
            self.assertEqual(self._post(server, cookie, "/api/mode", {"mode": "install"}).status, 200)
            self._start_install(server, cookie)
            blocked = self._post(server, cookie, "/api/mode", {"mode": "uninstall"})
            self.assertEqual(blocked.status, 409)
            self.assertEqual(self._state(server, cookie)["mode"], "install")
            self._post(server, cookie, "/api/task", {"action": "exit"})
            server.proc.wait(timeout=15)

    def test_uninstall_detect_reports_installed_components_and_targets(self):
        home = tempfile.mkdtemp(prefix="installer-home-")
        try:
            env = {"HOME": home, "TTS_DIR": "/srv/custom-tts", "PM2_NS": "dct"}
            with InstallerServer(keep_alive=True, env=env) as server:
                cookie = server.exchange()
                detect = self._enter_uninstall(server, cookie)
                self.assertEqual([entry["id"] for entry in detect["components"]], ["gateway", "tts", "stt", "asr"])
                self.assertEqual(
                    [(entry["id"], entry["ok"], entry["reason"]) for entry in detect["components"]],
                    [
                        ("gateway", True, ""),
                        ("tts", True, ""),
                        ("stt", False, "already_ready"),
                        ("asr", True, ""),
                    ],
                )
                argv = server.stub_argv()
                self.assertEqual(
                    argv[:5],
                    ["--driver", "--action", "uninstall", "--keep", "gateway,tts,stt,asr"],
                )
                self.assertNotIn("--purge", argv)
                self.assertNotIn("--purge-data", argv)
                state = self._state(server, cookie)
                self.assertIsNone(state["task"])
                self.assertEqual(state["mode"], "uninstall")
                self.assertEqual(state["uninstall"]["form"]["components"], "gateway,tts,asr")
                self.assertEqual(
                    state["uninstall"]["targets"],
                    {
                        "prefix": os.path.join(home, "dct-ai"),
                        "data_dir": os.path.join(home, "dct-ai", "data"),
                        "tts_dir": "/srv/custom-tts",
                        "stt_dir": "/opt/nanobot-stt",
                        "asr_dir": "/opt/nanobot-asr-linux-x64-metax-v0.4.2",
                        "pm2": {"gateway": "dct-gateway", "tts": "dct-tts", "stt": "dct-stt"},
                        "units": {
                            "gateway": "dct-gateway.service",
                            "tts": "dct-tts.service",
                            "stt": "dct-stt.service",
                        },
                        "container": "qwen3-asr",
                    },
                )
                self.assertEqual(server.uninstall_count(), 1)
        finally:
            shutil.rmtree(home, ignore_errors=True)

    def test_uninstall_keep_selection_skips_kept_components(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            saved = self._post(server, cookie, "/api/form", {"components": "gateway"})
            self.assertEqual(saved.status, 200, saved.text())
            self.assertEqual(self._state(server, cookie)["uninstall"]["form"]["components"], "gateway")
            empty = self._post(server, cookie, "/api/form", {"components": ""})
            self.assertEqual(empty.status, 200)
            refused = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(refused.status, 400)
            self.assertIn("没有选择", refused.json()["message"])
            self.assertEqual(server.uninstall_count(), 1)
            self._post(server, cookie, "/api/form", {"components": "gateway"})
            started = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(started.status, 200, started.text())
            self.assertEqual(started.json()["task"]["kind"], "uninstall")
            argv = self._task_argv(server)
            self.assertEqual(argv[:3], ["--driver", "--action", "uninstall"])
            self.assertEqual(argv[argv.index("--keep") + 1], "tts,stt,asr")
            self.assertNotIn("--purge", argv)
            final = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            self.assertEqual(final["screen"], "result")
            task = final["task"]
            self.assertEqual(task["exit_code"], 0)
            self.assertEqual([step["id"] for step in task["steps"]], ["uninstall_gateway"])
            self.assertEqual(task["result"]["kept"], ["uninstall_tts", "uninstall_stt", "uninstall_asr"])
            self.assertEqual(task["result"]["failed"], [])

    def test_uninstall_purge_and_purge_data_need_server_side_confirmation(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            self._post(server, cookie, "/api/form", {"purge": True})
            started = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(started.status, 200, started.text())
            argv = self._task_argv(server)
            self.assertIn("--purge", argv)
            self.assertNotIn("--purge-data", argv)
            final = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            self.assertIn("purge", [step["id"] for step in final["task"]["steps"]])
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            unconfirmed = self._post(server, cookie, "/api/form", {"purge": True, "purge_data": True})
            self.assertEqual(unconfirmed.status, 200)
            refused = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(refused.status, 400)
            self.assertIn("二次确认", refused.json()["message"])
            self.assertEqual(server.uninstall_count(), 1)
            inline_refused = self._post(
                server, cookie, "/api/task", {"action": "start", "purge_data": True, "data_confirm": False}
            )
            self.assertEqual(inline_refused.status, 400)
            self.assertEqual(server.uninstall_count(), 1)
            confirmed = self._post(
                server,
                cookie,
                "/api/task",
                {"action": "start", "purge": True, "purge_data": True, "data_confirm": True},
            )
            self.assertEqual(confirmed.status, 200, confirmed.text())
            argv = self._task_argv(server)
            self.assertIn("--purge", argv)
            self.assertIn("--purge-data", argv)
            final = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            self.assertIn("purge", [step["id"] for step in final["task"]["steps"]])

    def test_uninstall_rejects_client_paths(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            for payload in (
                {"prefix": "/tmp/evil"},
                {"data_dir": "/tmp/evil/data"},
                {"tts_dir": "/tmp/evil/tts"},
                {"components": ["gateway"]},
                {"components": "main"},
                {"purge": "yes"},
            ):
                response = self._post(server, cookie, "/api/form", payload)
                self.assertEqual(response.status, 400, payload)
            for payload in (
                {"action": "start", "prefix": "/tmp/evil"},
                {"action": "start", "data_dir": "/tmp/evil/data"},
                {"action": "start", "fields": {"tts_dir": "/tmp/evil/tts"}},
                {"action": "start", "kind": "install"},
            ):
                response = self._post(server, cookie, "/api/task", payload)
                self.assertEqual(response.status, 400, payload)
            self.assertEqual(server.uninstall_count(), 1)
            self.assertEqual(
                self._state(server, cookie)["uninstall"]["form"]["components"], "gateway,tts,asr"
            )

    def test_uninstall_foreign_pm2_fails_and_keeps_other_apps(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            server.set_uninstall_mode("foreign")
            started = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(started.status, 200, started.text())
            waiting = self._wait_task(server, cookie, lambda t, s: t["status"] == "awaiting")
            argv = self._task_argv(server)
            self.assertEqual(argv[:3], ["--driver", "--action", "uninstall"])
            self.assertEqual(argv[argv.index("--keep") + 1], "stt")
            self.assertEqual(waiting["task"]["failed_step"], "uninstall_gateway")
            aborted = self._post(server, cookie, "/api/task", {"action": "abort"})
            self.assertEqual(aborted.status, 200, aborted.text())
            commands_path = os.path.join(server.stub_dir, "commands.log")
            wait_until(lambda: os.path.exists(commands_path), message="driver got no command")
            with open(commands_path, encoding="utf-8") as handle:
                self.assertEqual(json.loads(handle.read()), {"cmd": "abort"})
            final = self._wait_task(server, cookie, lambda t, s: t["status"] in ("succeeded", "failed"))
            self.assertEqual(final["screen"], "result")
            task = final["task"]
            self.assertEqual(task["status"], "failed")
            self.assertEqual(task["exit_code"], 1)
            self.assertEqual(task["result"]["failed"], ["uninstall_gateway"])
            self.assertEqual(task["steps"][0]["id"], "uninstall_gateway")
            self.assertIn(task["steps"][0]["state"], ("failed", "aborted"))
            log = server.request("GET", "/api/log", cookie=cookie).text()
            self.assertIn("不属于本栈", log)
            self.assertIn("保留", log)

    def test_uninstall_result_report_log_and_refresh_recovery(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._enter_uninstall(server, cookie)
            started = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(started.status, 200, started.text())
            final = self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            self.assertEqual(final["mode"], "uninstall")
            self.assertEqual(final["screen"], "result")
            task = final["task"]
            self.assertEqual(task["kind"], "uninstall")
            self.assertEqual(task["id"], started.json()["task"]["id"])
            self.assertEqual(task["exit_code"], 0)
            self.assertEqual(
                [(step["id"], step["state"]) for step in task["steps"]],
                [("uninstall_gateway", "done"), ("uninstall_tts", "done"), ("uninstall_asr", "done")],
            )
            self.assertEqual(task["result"]["kept"], ["uninstall_stt"])
            self.assertEqual(task["result"]["failed"], [])
            refreshed = self._state(server, cookie)
            self.assertEqual(refreshed["mode"], "uninstall")
            self.assertEqual(refreshed["screen"], "result")
            self.assertEqual(refreshed["task"]["id"], task["id"])
            report = server.request("GET", "/api/report", cookie=cookie)
            self.assertEqual(report.status, 200)
            self.assertIn("STUB-REPORT-MARKER", report.text())
            log = server.request("GET", "/api/log", cookie=cookie)
            self.assertEqual(log.status, 200)
            self.assertEqual(log.text().splitlines(), ["已删除 gateway", "已删除 tts", "已删除 asr"])
            locked = self._post(server, cookie, "/api/mode", {"mode": "install"})
            self.assertEqual(locked.status, 409)

    def test_exit_action_stops_running_task_and_reaps_children(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            server.set_install_mode("hang")
            self._start_install(server, cookie)
            child_path = os.path.join(server.stub_dir, "child.pid")
            wait_until(lambda: os.path.exists(child_path), message="stub child did not start")
            driver_pid = int((server.stub("install.pid") or "").strip())
            child_pid = int((server.stub("child.pid") or "").strip())
            response = server.request(
                "POST", "/api/task", body=json.dumps({"action": "exit"}), cookie=cookie
            )
            self.assertEqual(response.status, 200)
            self.assertEqual(response.json(), {"ok": True})
            try:
                returncode = server.proc.wait(timeout=15)
            except subprocess.TimeoutExpired:
                self.fail("server did not exit after exit action")
            self.assertEqual(returncode, 0)
            wait_until(lambda: not pid_alive(driver_pid), message="driver process lingered")
            wait_until(lambda: not pid_alive(child_pid), message="child process lingered")

    def test_keep_alive_governs_auto_exit_after_task(self):
        with InstallerServer(keep_alive=False) as server:
            cookie = server.exchange()
            self._start_install(server, cookie)
            try:
                returncode = server.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.fail("server did not auto-exit after task completion")
            self.assertEqual(returncode, 0)
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            self._start_install(server, cookie)
            self._wait_task(server, cookie, lambda t, s: t["status"] == "succeeded")
            time.sleep(0.3)
            self.assertIsNone(server.proc.poll(), "keep-alive server exited after task completion")
            response = server.request(
                "POST", "/api/task", body=json.dumps({"action": "exit"}), cookie=cookie
            )
            self.assertEqual(response.status, 200)
            try:
                returncode = server.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.fail("keep-alive server did not exit on explicit exit")
            self.assertEqual(returncode, 0)


class ModelStub:
    """Local OpenAI-compatible /models stub with a configurable response."""

    def __init__(self):
        self.requests = []
        self.spec = {"status": 200, "body": {"data": [{"id": "qwen3-8b"}]}, "headers": {}, "delay": 0.0}
        self.specs = {}
        self._lock = threading.Lock()
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format, *args):
                pass

            def do_GET(self):
                path = urllib.parse.urlsplit(self.path).path
                with outer._lock:
                    outer.requests.append(
                        {
                            "path": self.path,
                            "headers": {key.lower(): value for key, value in self.headers.items()},
                        }
                    )
                    spec = outer.specs.get(path)
                    if callable(spec):
                        spec = spec(self.path)
                    if spec is None:
                        spec = outer.spec
                if spec.get("delay"):
                    time.sleep(spec["delay"])
                status = spec.get("status", 200)
                body = spec.get("body", "")
                if isinstance(body, (dict, list)):
                    body = json.dumps(body)
                if isinstance(body, str):
                    body = body.encode("utf-8")
                self.send_response(status)
                self.send_header("Content-Type", spec.get("content_type", "application/json"))
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Connection", "close")
                for name, value in (spec.get("headers") or {}).items():
                    self.send_header(name, value)
                self.end_headers()
                try:
                    self.wfile.write(body)
                except (BrokenPipeError, ConnectionResetError):
                    pass

        class Server(http.server.ThreadingHTTPServer):
            daemon_threads = True
            allow_reuse_address = True

        self._httpd = Server(("127.0.0.1", 0), Handler)
        self.port = self._httpd.server_port
        self.base = "http://127.0.0.1:%d/v1" % self.port
        self._thread = threading.Thread(
            target=self._httpd.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True
        )
        self._thread.start()

    def configure(self, status=200, body=None, headers=None, delay=0.0, content_type="application/json"):
        self.spec = {
            "status": status,
            "body": "" if body is None else body,
            "headers": dict(headers or {}),
            "delay": delay,
            "content_type": content_type,
        }

    def route(self, path, spec):
        self.specs[path] = spec

    def reset(self):
        with self._lock:
            self.requests = []
            self.specs = {}
        self.configure()

    def last_headers(self):
        with self._lock:
            return dict(self.requests[-1]["headers"]) if self.requests else {}

    def close(self):
        self._httpd.shutdown()
        self._httpd.server_close()

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        self.close()
        return False


def write_executable(directory, name, text):
    path = os.path.join(directory, name)
    write(path, text)
    os.chmod(path, 0o755)
    return path


class ModelConfigHttpTests(unittest.TestCase):
    def _post(self, server, cookie, path, payload, **kwargs):
        return server.request("POST", path, body=json.dumps(payload), cookie=cookie, **kwargs)

    def _state(self, server, cookie):
        response = server.request("GET", "/api/state", cookie=cookie)
        self.assertEqual(response.status, 200, response.text())
        return response.json()

    def _wait_task(self, server, cookie, predicate, timeout=10):
        def check():
            state = self._state(server, cookie)
            task = state.get("task")
            return state if task is not None and predicate(task, state) else None

        return wait_until(check, timeout=timeout, message="task condition not reached")

    def _write_config(self, path, *, api_base, model, api_key=None, provider="custom-model", preset=None):
        provider_conf = {"displayName": provider, "apiBase": api_base}
        if api_key is not None:
            provider_conf["apiKey"] = api_key
        preset_name = preset or model
        data = {
            "providers": {provider: provider_conf},
            "modelPresets": {preset_name: {"model": model, "provider": provider}},
            "agents": {"defaults": {"modelPreset": preset_name, "model": model, "provider": provider}},
        }
        os.makedirs(os.path.dirname(path), exist_ok=True)
        write(path, json.dumps(data))
        return data

    def _log_text(self, server):
        with open(server.log_path, encoding="utf-8") as handle:
            return handle.read()

    # ------------------------------------------------------- form / validate / install

    def test_form_and_validate_accept_model_fields_without_leaking_key(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            saved = self._post(
                server,
                cookie,
                "/api/form",
                {"model_api_base": "http://10.0.0.10:8000/v1", "model_id": "qwen3-8b", "model_api_key": MODEL_KEY},
            )
            self.assertEqual(saved.status, 200, saved.text())
            self.assertEqual(
                saved.json()["form"], {"model_api_base": "http://10.0.0.10:8000/v1", "model_id": "qwen3-8b"}
            )
            self.assertNotIn(MODEL_KEY, saved.text())
            validated = self._post(
                server,
                cookie,
                "/api/validate",
                {"model_api_base": "http://10.0.0.10:8000/v1", "model_id": "qwen3-8b"},
            )
            self.assertEqual(validated.status, 200, validated.text())
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "validate"])
            self.assertEqual(argv[argv.index("--model-api-base") + 1], "http://10.0.0.10:8000/v1")
            self.assertEqual(argv[argv.index("--model-id") + 1], "qwen3-8b")
            self.assertNotIn(MODEL_KEY, "\n".join(argv))
            state_response = server.request("GET", "/api/state", cookie=cookie)
            self.assertEqual(state_response.status, 200)
            self.assertNotIn(MODEL_KEY, state_response.text())
            state = state_response.json()
            self.assertNotIn("model_api_key", state["form"])
            self.assertEqual(state["form"]["model_api_base"], "http://10.0.0.10:8000/v1")
            self.assertEqual(state["form"]["model_id"], "qwen3-8b")
            self.assertIs(state["model"]["has_api_key"], True)
            self.assertEqual(state["model"]["api_base"], "http://10.0.0.10:8000/v1")
            self.assertEqual(state["model"]["model"], "qwen3-8b")
            self.assertTrue(set(MODEL_STATE_KEYS) <= set(state["model"]))
            time.sleep(0.1)
            log = self._log_text(server)
            self.assertIn("/api/form", log)
            self.assertIn("/api/validate", log)
            self.assertNotIn(MODEL_KEY, log)
        self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_validate_model_fields_pass_through_driver_results(self):
        with tempfile.TemporaryDirectory() as tmp:
            driver = write_executable(
                tmp,
                "validate-driver.sh",
                """#!/bin/bash
set -u
dir="${STUB_DIR:?}"
printf '%s\\n' "$@" > "$dir/argv.last"
env > "$dir/env.last"
printf '%s\\n' '{"v":1,"type":"hello","action":"validate"}'
printf '%s\\n' '{"v":1,"type":"field","field":"model_api_base","ok":false,"reason":"模型 API 地址仅支持 http:// 或 https://"}'
printf '%s\\n' '{"v":1,"type":"field","field":"model_id","ok":true,"reason":""}'
printf '%s\\n' '{"v":1,"type":"end","rc":1}'
exit 0
""",
            )
            with InstallerServer(env={"INSTALL_STACK_BIN": driver}) as server:
                cookie = server.exchange()
                response = self._post(
                    server, cookie, "/api/validate", {"model_api_base": "ftp://bad", "model_id": "qwen3-8b"}
                )
                self.assertEqual(response.status, 200, response.text())
                payload = response.json()
                self.assertEqual(payload["rc"], 1)
                self.assertEqual(
                    payload["fields"][0],
                    {"field": "model_api_base", "ok": False, "reason": "模型 API 地址仅支持 http:// 或 https://"},
                )
                self.assertEqual(payload["fields"][1], {"field": "model_id", "ok": True, "reason": ""})
                argv = server.stub_argv()
                self.assertEqual(argv[argv.index("--model-api-base") + 1], "ftp://bad")
                self.assertEqual(argv[argv.index("--model-id") + 1], "qwen3-8b")
                state = self._state(server, cookie)
                self.assertEqual(
                    state["validation"]["model_api_base"],
                    {"ok": False, "reason": "模型 API 地址仅支持 http:// 或 https://"},
                )
                self.assertEqual(state["validation"]["model_id"], {"ok": True, "reason": ""})
                bad_secret = "k" * 5000
                rejected = self._post(server, cookie, "/api/form", {"model_api_key": bad_secret})
                self.assertEqual(rejected.status, 400)
                self.assertTrue(rejected.json()["message"])
                self.assertNotIn(bad_secret[:100], rejected.text())
                invalid_type = self._post(server, cookie, "/api/form", {"model_api_key": ["bad"]})
                self.assertEqual(invalid_type.status, 400)
                self.assertTrue(invalid_type.json()["message"])

    def test_install_argv_env_and_secret_isolation(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            seed = self._post(
                server,
                cookie,
                "/api/validate",
                {"model_api_base": "http://10.0.0.10:8000/v1", "model_id": "qwen3-8b", "model_api_key": MODEL_KEY},
            )
            self.assertEqual(seed.status, 200, seed.text())
            server.set_install_mode("normal")
            started = self._post(server, cookie, "/api/task", {"action": "start"})
            self.assertEqual(started.status, 200, started.text())
            final = self._wait_task(server, cookie, lambda task, state: task["status"] == "succeeded")
            task = final["task"]
            self.assertEqual(
                task["result"]["model"],
                {"configured": False, "provider": "", "preset": "", "model": "", "api_base": "", "config_path": ""},
            )
            argv = server.stub_argv()
            self.assertEqual(argv[:3], ["--driver", "--action", "install"])
            self.assertEqual(argv[argv.index("--model-api-base") + 1], "http://10.0.0.10:8000/v1")
            self.assertEqual(argv[argv.index("--model-id") + 1], "qwen3-8b")
            self.assertNotIn(MODEL_KEY, "\n".join(argv))
            self.assertNotIn("--model-api-key", argv)
            env_dump = server.stub("env.last") or ""
            self.assertIn("NANOBOT_MODEL_API_KEY=" + MODEL_KEY, env_dump)
            state_response = server.request("GET", "/api/state", cookie=cookie)
            self.assertEqual(state_response.status, 200)
            self.assertNotIn(MODEL_KEY, state_response.text())
            state = state_response.json()
            self.assertNotIn("model_api_key", state["form"])
            self.assertIs(state["model"]["has_api_key"], True)
            log_text = server.request("GET", "/api/log", cookie=cookie).text()
            self.assertNotIn(MODEL_KEY, log_text)
            report = server.request("GET", "/api/report", cookie=cookie)
            self.assertEqual(report.status, 200)
            self.assertNotIn(MODEL_KEY, report.text())
            time.sleep(0.1)
            self.assertNotIn(MODEL_KEY, self._log_text(server))
        self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_task_start_accepts_model_key_without_form_snapshot(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            started = self._post(
                server,
                cookie,
                "/api/task",
                {
                    "action": "start",
                    "model_api_base": "http://10.0.0.11:8000/v1",
                    "model_id": "qwen3-32b",
                    "model_api_key": MODEL_KEY,
                },
            )
            self.assertEqual(started.status, 200, started.text())
            self.assertNotIn(MODEL_KEY, started.text())
            final = self._wait_task(server, cookie, lambda task, state: task["status"] == "succeeded")
            argv = server.stub_argv()
            self.assertEqual(argv[argv.index("--model-api-base") + 1], "http://10.0.0.11:8000/v1")
            self.assertEqual(argv[argv.index("--model-id") + 1], "qwen3-32b")
            self.assertNotIn(MODEL_KEY, "\n".join(argv))
            self.assertIn("NANOBOT_MODEL_API_KEY=" + MODEL_KEY, server.stub("env.last") or "")
            state_text = json.dumps(final, ensure_ascii=False)
            self.assertNotIn(MODEL_KEY, state_text)
            self.assertNotIn("model_api_key", final["form"])
            self.assertIs(final["model"]["has_api_key"], True)

    def test_result_model_decoded_from_driver(self):
        with tempfile.TemporaryDirectory() as tmp:
            script = """#!/bin/bash
set -u
dir="${STUB_DIR:?}"
printf '%s\\n' "$@" > "$dir/argv.last"
env > "$dir/env.last"
printf '%s\\n' '{"v":1,"type":"hello","action":"install"}'
printf '%s\\n' '{"v":1,"type":"plan","steps":[{"id":"main","title":"安装主程序","detail":""}]}'
printf '%s\\n' '{"v":1,"type":"step","id":"main","state":"running","duration_ms":0}'
printf '%s\\n' '{"v":1,"type":"step","id":"main","state":"done","duration_ms":10}'
printf '{"v":1,"type":"result","exit_code":0,"report_path":"%s/report.md","log_path":"%s/driver.log","addresses":{},"extension_values":{},"model":{"configured":true,"provider":"custom-10-0-0-10","preset":"qwen3-8b","model":"qwen3-8b","api_base":"http://10.0.0.10:8000/v1","config_path":"%s/config.json","apiKey":"__MODEL_KEY__"},"transcript_json":"","kept":[],"failed":[]}\\n' "$dir" "$dir" "$dir"
printf '%s\\n' '{"v":1,"type":"end","rc":0}'
exit 0
""".replace("__MODEL_KEY__", MODEL_KEY)
            driver = write_executable(tmp, "install-driver.sh", script)
            with InstallerServer(keep_alive=True, env={"INSTALL_STACK_BIN": driver}) as server:
                cookie = server.exchange()
                self.assertEqual(self._post(server, cookie, "/api/task", {"action": "start"}).status, 200)
                final = self._wait_task(server, cookie, lambda task, state: task["status"] == "succeeded")
                self.assertEqual(
                    final["task"]["result"]["model"],
                    {
                        "configured": True,
                        "provider": "custom-10-0-0-10",
                        "preset": "qwen3-8b",
                        "model": "qwen3-8b",
                        "api_base": "http://10.0.0.10:8000/v1",
                        "config_path": os.path.join(server.stub_dir, "config.json"),
                    },
                )
                self.assertNotIn(MODEL_KEY, json.dumps(final, ensure_ascii=False))

    # ------------------------------------------------------- model-config detect

    def test_detect_uses_data_dir_config_and_existing_key(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            os.makedirs(home)
            data_dir = os.path.join(root, "data")
            config_path = os.path.join(data_dir, "config.json")
            self._write_config(
                config_path, api_base=stub.base + "/", model="qwen3-32b", api_key=MODEL_KEY
            )
            stub.configure(body={"data": [{"id": "qwen3-8b"}, {"id": "qwen3-32b"}]})
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                response = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(response.status, 200, response.text())
                self.assertNotIn(MODEL_KEY, response.text())
                payload = response.json()
                self.assertEqual(
                    set(payload),
                    {
                        "found",
                        "source",
                        "api_base",
                        "provider",
                        "preset",
                        "model",
                        "has_api_key",
                        "models",
                        "selected",
                        "status",
                        "message",
                    },
                )
                self.assertIs(payload["found"], True)
                self.assertEqual(payload["source"], config_path)
                self.assertEqual(payload["api_base"], stub.base)
                self.assertEqual(payload["provider"], "custom-model")
                self.assertEqual(payload["preset"], "qwen3-32b")
                self.assertEqual(payload["model"], "qwen3-32b")
                self.assertIs(payload["has_api_key"], True)
                self.assertEqual(payload["models"], ["qwen3-8b", "qwen3-32b"])
                self.assertEqual(payload["selected"], "qwen3-32b")
                self.assertEqual(payload["status"], "ok")
                self.assertTrue(payload["message"])
                self.assertEqual(stub.requests[-1]["path"], "/v1/models")
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                state_response = server.request("GET", "/api/state", cookie=cookie)
                self.assertEqual(state_response.status, 200)
                self.assertNotIn(MODEL_KEY, state_response.text())
                state = state_response.json()
                self.assertNotIn("model_api_key", state["form"])
                self.assertTrue(set(MODEL_STATE_KEYS) <= set(state["model"]))
                self.assertIs(state["model"]["has_api_key"], True)
                self.assertEqual(state["model"]["api_base"], stub.base)
                self.assertEqual(state["model"]["provider"], "custom-model")
                self.assertEqual(state["model"]["preset"], "qwen3-32b")
                self.assertEqual(state["model"]["model"], "qwen3-32b")
                self.assertEqual(state["model"]["existing_model"], "qwen3-32b")
                self.assertEqual(state["model"]["source"], config_path)
                self.assertEqual(state["model"]["models"], ["qwen3-8b", "qwen3-32b"])
                self.assertEqual(state["model"]["selected"], "qwen3-32b")
                self.assertEqual(state["model"]["status"], "ok")
                self.assertTrue(state["model"]["message"])
                time.sleep(0.1)
                log = self._log_text(server)
                self.assertIn("/api/model-config/detect", log)
                self.assertNotIn(MODEL_KEY, log)
                self.assertNotIn(data_dir, log)
            self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_detect_selects_first_model_when_existing_missing_from_list(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            os.makedirs(home)
            data_dir = os.path.join(root, "data")
            config_path = os.path.join(data_dir, "config.json")
            self._write_config(config_path, api_base=stub.base, model="legacy-model", api_key=MODEL_KEY)
            stub.configure(body={"models": ["alpha", "beta"]})
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                response = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(response.status, 200, response.text())
                payload = response.json()
                self.assertEqual(payload["model"], "legacy-model")
                self.assertEqual(payload["models"], ["alpha", "beta"])
                self.assertEqual(payload["selected"], "alpha")
                self.assertEqual(payload["status"], "ok")

    def test_detect_prefers_data_dir_then_falls_back_to_home(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            data_dir = os.path.join(root, "data")
            other_dir = os.path.join(root, "other")
            os.makedirs(home)
            os.makedirs(other_dir)
            data_path = os.path.join(data_dir, "config.json")
            home_path = os.path.join(home, ".nanobot", "config.json")
            self._write_config(data_path, api_base=stub.base, model="data-model", api_key=MODEL_KEY)
            self._write_config(
                home_path, api_base=stub.base + "/home", model="home-model", api_key=MODEL_KEY_OTHER
            )
            stub.configure(body={"data": [{"id": "data-model"}, {"id": "home-model"}]})
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                first = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(first.status, 200, first.text())
                self.assertEqual(first.json()["source"], data_path)
                self.assertEqual(first.json()["model"], "data-model")
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                second = self._post(server, cookie, "/api/model-config/detect", {"data_dir": other_dir})
                self.assertEqual(second.status, 200, second.text())
                self.assertEqual(second.json()["source"], home_path)
                self.assertEqual(second.json()["model"], "home-model")
                self.assertEqual(second.json()["api_base"], stub.base + "/home")
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY_OTHER)
                third = self._post(server, cookie, "/api/model-config/detect", {})
                self.assertEqual(third.status, 200, third.text())
                self.assertEqual(third.json()["source"], home_path)

    def test_detect_no_config_reports_not_found(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            data_dir = os.path.join(root, "data")
            os.makedirs(home)
            os.makedirs(data_dir)
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                response = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(response.status, 200, response.text())
                payload = response.json()
                self.assertIs(payload["found"], False)
                self.assertEqual(payload["source"], "")
                self.assertEqual(payload["api_base"], "")
                self.assertEqual(payload["provider"], "")
                self.assertEqual(payload["preset"], "")
                self.assertEqual(payload["model"], "")
                self.assertIs(payload["has_api_key"], False)
                self.assertEqual(payload["models"], [])
                self.assertEqual(payload["selected"], "")
                self.assertTrue(payload["status"])
                self.assertTrue(payload["message"])
                self.assertEqual(stub.requests, [])
                state = self._state(server, cookie)
                self.assertEqual(state["model"]["status"], payload["status"])
                self.assertEqual(state["model"]["message"], payload["message"])
                self.assertIs(state["model"]["has_api_key"], False)
                self.assertEqual(state["model"]["models"], [])

    def test_detect_rejects_bad_paths(self):
        with tempfile.TemporaryDirectory() as root:
            home = os.path.join(root, "home")
            os.makedirs(home)
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                for payload in (
                    {"data_dir": "relative/dir"},
                    {"data_dir": "/tmp/../etc"},
                    {"data_dir": "/tmp/bad\x00dir"},
                    {"data_dir": ["/tmp"]},
                ):
                    response = self._post(server, cookie, "/api/model-config/detect", payload)
                    self.assertEqual(response.status, 400, payload)
                    body = response.json()
                    self.assertTrue(body["message"])
                    self.assertNotIn("\x00", response.text())
                bad_json = server.request(
                    "POST", "/api/model-config/detect", body="[]", cookie=cookie
                )
                self.assertEqual(bad_json.status, 400)
                self.assertTrue(bad_json.json()["message"])
                time.sleep(0.1)
                log = self._log_text(server)
                self.assertIn("/api/model-config/detect 400", log)
                self.assertNotIn("relative/dir", log)

    def test_detect_corrupt_config_reports_chinese_error_without_fetch(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            data_dir = os.path.join(root, "data")
            os.makedirs(home)
            os.makedirs(data_dir)
            config_path = os.path.join(data_dir, "config.json")
            write(config_path, "{not-json")
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                response = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(response.status, 200, response.text())
                payload = response.json()
                self.assertIs(payload["found"], False)
                self.assertEqual(payload["status"], "error")
                self.assertIn("JSON", payload["message"])
                self.assertEqual(payload["models"], [])
                self.assertEqual(stub.requests, [])
                with open(config_path, encoding="utf-8") as handle:
                    self.assertEqual(handle.read(), "{not-json")
                state = self._state(server, cookie)
                self.assertEqual(state["model"]["status"], "error")
                self.assertIn("JSON", state["model"]["message"])
                time.sleep(0.1)
                self.assertNotIn(MODEL_KEY, self._log_text(server))

    def test_detect_fetch_failure_maps_chinese_status_without_leaking(self):
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            data_dir = os.path.join(root, "data")
            os.makedirs(home)
            os.makedirs(data_dir)
            config_path = os.path.join(data_dir, "config.json")
            self._write_config(config_path, api_base=stub.base, model="qwen3-8b", api_key=MODEL_KEY)
            stub.configure(status=401, body="BODY-MARKER " + MODEL_KEY)
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                response = self._post(server, cookie, "/api/model-config/detect", {"data_dir": data_dir})
                self.assertEqual(response.status, 200, response.text())
                self.assertNotIn(MODEL_KEY, response.text())
                self.assertNotIn("BODY-MARKER", response.text())
                payload = response.json()
                self.assertIs(payload["found"], True)
                self.assertEqual(payload["api_base"], stub.base)
                self.assertEqual(payload["model"], "qwen3-8b")
                self.assertEqual(payload["models"], [])
                self.assertEqual(payload["selected"], "")
                self.assertEqual(payload["status"], "error")
                self.assertIn("鉴权失败", payload["message"])
                self.assertIn("401", payload["message"])
                state_response = server.request("GET", "/api/state", cookie=cookie)
                self.assertNotIn(MODEL_KEY, state_response.text())
                self.assertNotIn("BODY-MARKER", state_response.text())
                state = state_response.json()
                self.assertEqual(state["model"]["status"], "error")
                self.assertIn("鉴权失败", state["model"]["message"])
                time.sleep(0.1)
                log = self._log_text(server)
                self.assertNotIn(MODEL_KEY, log)
                self.assertNotIn("BODY-MARKER", log)
            self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_model_config_endpoints_guard_session_origin_host_and_content_type(self):
        with InstallerServer() as server:
            cookie = server.exchange()
            for path in ("/api/model-config/detect", "/api/model-config/fetch"):
                self.assertEqual(server.request("GET", path).status, 401)
                self.assertEqual(server.request("GET", path, cookie=cookie).status, 405)
                self.assertEqual(self._post(server, None, path, {}).status, 401)
                self.assertEqual(
                    server.request(
                        "POST", path, body="{}", cookie=cookie, headers={"Origin": "http://evil.example"}
                    ).status,
                    403,
                )
                self.assertEqual(
                    server.request(
                        "POST", path, body="{}", cookie=cookie, headers={"Sec-Fetch-Site": "cross-site"}
                    ).status,
                    403,
                )
                self.assertEqual(
                    server.request(
                        "POST", path, body="{}", cookie=cookie, headers={"Host": "evil.example"}
                    ).status,
                    403,
                )
                self.assertEqual(
                    server.request(
                        "POST", path, body="{}", cookie=cookie, headers={"Content-Type": "text/plain"}
                    ).status,
                    415,
                )
                bad = server.request("POST", path, body="{bad", cookie=cookie)
                self.assertEqual(bad.status, 400)
                self.assertTrue(bad.json()["message"])
            ok = self._post(server, cookie, "/api/model-config/detect", {})
            self.assertEqual(ok.status, 200)
            for name in ("cache-control", "referrer-policy", "x-content-type-options", "content-security-policy"):
                self.assertIn(name, ok.headers)
            self.assertEqual(ok.headers["content-security-policy"], "default-src 'self'")

    # ------------------------------------------------------- model-config fetch

    def test_fetch_with_api_key_success_and_refresh_recovery(self):
        with ModelStub() as stub:
            stub.configure(body={"data": [{"id": "model-a"}, {"id": "model-b"}]})
            with InstallerServer() as server:
                cookie = server.exchange()
                validated = self._post(
                    server,
                    cookie,
                    "/api/validate",
                    {"model_api_base": stub.base + "/", "model_id": "model-b"},
                )
                self.assertEqual(validated.status, 200, validated.text())
                response = self._post(
                    server,
                    cookie,
                    "/api/model-config/fetch",
                    {"api_base": stub.base + "/", "api_key": MODEL_KEY},
                )
                self.assertEqual(response.status, 200, response.text())
                self.assertNotIn(MODEL_KEY, response.text())
                payload = response.json()
                self.assertEqual(set(payload), {"models", "selected", "status", "message"})
                self.assertEqual(payload["models"], ["model-a", "model-b"])
                self.assertEqual(payload["selected"], "model-a")
                self.assertEqual(payload["status"], "ok")
                self.assertIn("2", payload["message"])
                self.assertEqual(stub.requests[-1]["path"], "/v1/models")
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                first_response = server.request("GET", "/api/state", cookie=cookie)
                self.assertEqual(first_response.status, 200)
                self.assertNotIn(MODEL_KEY, first_response.text())
                second_response = server.request("GET", "/api/state", cookie=cookie)
                self.assertEqual(first_response.json(), second_response.json())
                state = first_response.json()
                self.assertNotIn("model_api_key", state["form"])
                self.assertEqual(state["form"]["model_api_base"], stub.base + "/")
                self.assertEqual(state["form"]["model_id"], "model-b")
                model = state["model"]
                self.assertEqual(model["api_base"], stub.base)
                self.assertEqual(model["models"], ["model-a", "model-b"])
                self.assertEqual(model["selected"], "model-a")
                self.assertEqual(model["status"], "ok")
                self.assertEqual(model["message"], payload["message"])
                self.assertIs(model["has_api_key"], True)
                self.assertEqual(model["existing_model"], "")
                time.sleep(0.1)
                log = self._log_text(server)
                self.assertIn("/api/model-config/fetch", log)
                self.assertNotIn(MODEL_KEY, log)
                self.assertNotIn(stub.base, log)
            self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_fetch_reuses_session_key_and_detected_existing_key(self):
        with ModelStub() as stub:
            stub.configure(body={"data": [{"id": "m1"}, {"id": "m2"}]})
            with InstallerServer() as server:
                cookie = server.exchange()
                stored = self._post(server, cookie, "/api/form", {"model_api_key": MODEL_KEY})
                self.assertEqual(stored.status, 200, stored.text())
                self.assertNotIn(MODEL_KEY, stored.text())
                response = self._post(
                    server, cookie, "/api/model-config/fetch", {"api_base": stub.base}
                )
                self.assertEqual(response.status, 200, response.text())
                self.assertEqual(response.json()["models"], ["m1", "m2"])
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                validated = self._post(
                    server,
                    cookie,
                    "/api/validate",
                    {"model_api_key": MODEL_KEY_OTHER, "model_api_base": stub.base},
                )
                self.assertEqual(validated.status, 200, validated.text())
                second = self._post(
                    server, cookie, "/api/model-config/fetch", {"api_base": stub.base}
                )
                self.assertEqual(second.status, 200, second.text())
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY_OTHER)
        with tempfile.TemporaryDirectory() as root, ModelStub() as stub:
            home = os.path.join(root, "home")
            data_dir = os.path.join(root, "data")
            os.makedirs(home)
            config_path = os.path.join(data_dir, "config.json")
            self._write_config(config_path, api_base=stub.base, model="qwen3-32b", api_key=MODEL_KEY)
            stub.configure(body={"data": [{"id": "m1"}, {"id": "qwen3-32b"}]})
            with InstallerServer(env={"HOME": home}) as server:
                cookie = server.exchange()
                detected = self._post(
                    server, cookie, "/api/model-config/detect", {"data_dir": data_dir}
                )
                self.assertEqual(detected.status, 200, detected.text())
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                stub.reset()
                stub.configure(body={"data": [{"id": "m1"}, {"id": "qwen3-32b"}]})
                fetched = self._post(
                    server, cookie, "/api/model-config/fetch", {"api_base": stub.base + "/models/"}
                )
                self.assertEqual(fetched.status, 200, fetched.text())
                self.assertEqual(fetched.json()["selected"], "qwen3-32b")
                self.assertEqual(stub.last_headers().get("authorization"), "Bearer " + MODEL_KEY)
                state = self._state(server, cookie)
                self.assertNotIn(MODEL_KEY, json.dumps(state, ensure_ascii=False))
                self.assertEqual(state["model"]["existing_model"], "qwen3-32b")
                self.assertEqual(state["model"]["selected"], "qwen3-32b")
                other = stub.base + "/other"
                stub.reset()
                stub.configure(body={"data": [{"id": "only-model"}]})
                fetched_other = self._post(
                    server, cookie, "/api/model-config/fetch", {"api_base": other}
                )
                self.assertEqual(fetched_other.status, 200, fetched_other.text())
                self.assertEqual(fetched_other.json()["selected"], "only-model")
                self.assertNotIn("authorization", stub.last_headers())
                time.sleep(0.1)
                log = self._log_text(server)
                self.assertNotIn(MODEL_KEY, log)
                self.assertNotIn("qwen3-32b", log)
            self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_fetch_failure_matrix_maps_chinese_status_without_leaking(self):
        with ModelStub() as stub, InstallerServer() as server:
            cookie = server.exchange()

            def assert_failed(payload, expected_fragments, *, api_base=None):
                self.assertEqual(payload["models"], [])
                self.assertEqual(payload["selected"], "")
                self.assertEqual(payload["status"], "error")
                self.assertTrue(payload["message"])
                for fragment in expected_fragments:
                    self.assertIn(fragment, payload["message"])

            cases = []
            stub.reset()
            cases.append(
                (
                    "invalid url",
                    {"api_base": "ftp://bad/v1", "api_key": MODEL_KEY},
                    ("http://", "https://"),
                )
            )
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            sock.bind(("127.0.0.1", 0))
            closed_port = sock.getsockname()[1]
            sock.close()
            cases.append(
                (
                    "connection refused",
                    {"api_base": "http://127.0.0.1:%d/v1" % closed_port, "api_key": MODEL_KEY},
                    ("无法连接",),
                )
            )

            def redirect_to_file(path):
                return {
                    "status": 302,
                    "body": "",
                    "headers": {"Location": "file:///etc/passwd"},
                }

            for name, payload, fragments in cases:
                with self.subTest(case=name):
                    response = self._post(server, cookie, "/api/model-config/fetch", payload)
                    self.assertEqual(response.status, 200, response.text())
                    self.assertNotIn(MODEL_KEY, response.text())
                    assert_failed(response.json(), fragments)
                    state_response = server.request("GET", "/api/state", cookie=cookie)
                    self.assertNotIn(MODEL_KEY, state_response.text())
                    state = state_response.json()
                    self.assertEqual(state["model"]["status"], "error")
                    self.assertEqual(state["model"]["message"], response.json()["message"])
                    self.assertEqual(state["model"]["models"], [])
                    self.assertNotIn("model_api_key", state["form"])

            stub.reset()
            stub.route("/v1/models", redirect_to_file)
            response = self._post(
                server, cookie, "/api/model-config/fetch", {"api_base": stub.base, "api_key": MODEL_KEY}
            )
            self.assertEqual(response.status, 200, response.text())
            self.assertNotIn(MODEL_KEY, response.text())
            assert_failed(response.json(), ("重定向", "http"))

            stub.reset()

            def redirect_chain(path):
                if path == "/v1/models":
                    nxt = "/r1"
                else:
                    nxt = "/r%d" % (int(path.rsplit("/r", 1)[1]) + 1)
                return {"status": 302, "body": "", "headers": {"Location": nxt}}

            for path in ("/v1/models", "/r1", "/r2", "/r3"):
                stub.route(path, redirect_chain)
            response = self._post(
                server, cookie, "/api/model-config/fetch", {"api_base": stub.base, "api_key": MODEL_KEY}
            )
            self.assertEqual(response.status, 200, response.text())
            assert_failed(response.json(), ("重定向次数过多",))
            self.assertEqual(len(stub.requests), 4)

            stub.reset()
            stub.configure(body="x" * (1024 * 1024 + 64))
            response = self._post(
                server, cookie, "/api/model-config/fetch", {"api_base": stub.base, "api_key": MODEL_KEY}
            )
            self.assertEqual(response.status, 200, response.text())
            assert_failed(response.json(), ("超过大小上限",))

            for status, fragments, body in (
                (401, ("鉴权失败", "401"), "BODY-MARKER " + MODEL_KEY),
                (403, ("鉴权失败", "403"), "BODY-MARKER " + MODEL_KEY),
                (500, ("模型服务返回错误", "500"), "BODY-MARKER " + MODEL_KEY),
                (404, ("模型服务返回错误", "404"), "BODY-MARKER"),
            ):
                with self.subTest(status=status):
                    stub.reset()
                    stub.configure(status=status, body=body)
                    response = self._post(
                        server,
                        cookie,
                        "/api/model-config/fetch",
                        {"api_base": stub.base, "api_key": MODEL_KEY},
                    )
                    self.assertEqual(response.status, 200, response.text())
                    self.assertNotIn(MODEL_KEY, response.text())
                    self.assertNotIn("BODY-MARKER", response.text())
                    assert_failed(response.json(), fragments)
                    state_response = server.request("GET", "/api/state", cookie=cookie)
                    self.assertNotIn(MODEL_KEY, state_response.text())
                    self.assertNotIn("BODY-MARKER", state_response.text())

            for name, stub_kwargs, fragments in (
                ("non json", {"body": "not-json"}, ("不是有效 JSON",)),
                ("empty list", {"body": {"data": []}}, ("模型列表为空",)),
            ):
                with self.subTest(case=name):
                    stub.reset()
                    stub.configure(**stub_kwargs)
                    response = self._post(
                        server,
                        cookie,
                        "/api/model-config/fetch",
                        {"api_base": stub.base, "api_key": MODEL_KEY},
                    )
                    self.assertEqual(response.status, 200, response.text())
                    self.assertNotIn(MODEL_KEY, response.text())
                    assert_failed(response.json(), fragments)

            time.sleep(0.1)
            log = self._log_text(server)
            self.assertIn("/api/model-config/fetch", log)
            self.assertNotIn(MODEL_KEY, log)
            self.assertNotIn("BODY-MARKER", log)
            self.assertNotIn("ftp://bad", log)
            self.assertNotIn(stub.base, log)
        self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_fetch_timeout_maps_chinese_status_without_key(self):
        with ModelStub() as stub:
            stub.configure(delay=11.0, body={"data": [{"id": "late"}]})
            with InstallerServer() as server:
                cookie = server.exchange()
                response = self._post(
                    server,
                    cookie,
                    "/api/model-config/fetch",
                    {"api_base": stub.base, "api_key": MODEL_KEY},
                    timeout=30,
                )
                self.assertEqual(response.status, 200, response.text())
                self.assertNotIn(MODEL_KEY, response.text())
                payload = response.json()
                self.assertEqual(payload["models"], [])
                self.assertEqual(payload["selected"], "")
                self.assertEqual(payload["status"], "error")
                self.assertIn("超时", payload["message"])
                time.sleep(0.1)
                self.assertNotIn(MODEL_KEY, self._log_text(server))
            self.assertNotIn(MODEL_KEY, server.stderr_text)

    def test_fetch_rejects_bad_request_shapes(self):
        with ModelStub() as stub, InstallerServer() as server:
            cookie = server.exchange()
            for payload in (
                {"api_key": MODEL_KEY},
                {"api_base": ["http://127.0.0.1/v1"], "api_key": MODEL_KEY},
                {"api_base": stub.base, "api_key": ["not-a-key"]},
                {"api_base": stub.base, "api_key": True},
            ):
                response = self._post(server, cookie, "/api/model-config/fetch", payload)
                self.assertEqual(response.status, 400, payload)
                self.assertTrue(response.json()["message"])
                self.assertNotIn(MODEL_KEY, response.text())
            self.assertEqual(stub.requests, [])
            non_object = server.request(
                "POST", "/api/model-config/fetch", body="[]", cookie=cookie
            )
            self.assertEqual(non_object.status, 400)
            self.assertTrue(non_object.json()["message"])

    def test_mode_switch_clears_model_secret_and_state(self):
        with InstallerServer(keep_alive=True) as server:
            cookie = server.exchange()
            saved = self._post(
                server,
                cookie,
                "/api/form",
                {"model_api_key": MODEL_KEY, "model_api_base": "http://10.0.0.10:8000/v1", "model_id": "m1"},
            )
            self.assertEqual(saved.status, 200, saved.text())
            state = self._state(server, cookie)
            self.assertIs(state["model"]["has_api_key"], True)
            self.assertEqual(state["model"]["api_base"], "http://10.0.0.10:8000/v1")
            switched = self._post(server, cookie, "/api/mode", {"mode": "uninstall"})
            self.assertEqual(switched.status, 200, switched.text())
            self.assertNotIn(MODEL_KEY, switched.text())
            model = switched.json()["model"]
            self.assertFalse(model["has_api_key"])
            self.assertEqual(model["status"], "idle")
            self.assertEqual(model["api_base"], "")
            self.assertEqual(model["models"], [])
            self.assertEqual(model["selected"], "")


if __name__ == "__main__":
    unittest.main()
