#!/bin/bash
# End-to-end acceptance for installer model configuration (ticket 07).
#
# The installer must leave a gateway that talks to the model chosen in the
# wizard, on both the WebUI and TUI paths, while keeping every pre-existing
# config field. This suite drives the real installer scripts, the real
# installer WebUI server and the real nanobot config loader against a local
# OpenAI-compatible stub model server. It never uses the network, PM2, systemd,
# docker or a GPU; packages are stub tarballs in a flat delivery layout.
#
# Scenarios:
#   A  WebUI path: detect -> fetch models -> pick another model -> install
#      (main + extras) -> config merged, state/report show the model, no key
#      leak in responses, logs, argv or report.
#   B  TUI path (--yes): same provider/preset/defaults written by the shared
#      module; summary/report show the model; no key leak.
#   C  Existing config: detect fills URL/default model, install overrides the
#      selection while keeping other fields and the existing key, and a rerun
#      writes nothing and adds no backup.
#   D  Fallback: an unreachable model service fails with a readable error and
#      a hand-typed model still installs; "no model" installs and is reported
#      as unconfigured without blocking other steps.
#   E  Gateway: the written config resolves to the selected provider/model
#      (never anthropic/claude-opus-4-5) and completes a chat against the stub;
#      the real nanobot config loader is cross-checked when a Python 3.11+
#      interpreter with the runtime deps is available (NANOBOT_E2E_PYTHON).
#
# Usage:
#   bash packaging/tests/model-e2e.test.sh
#   bash packaging/tests/model-e2e.test.sh --delivery /path/to/nanobot-delivery-v0.4.2
#
# --delivery runs the delivered installer/WebUI code (stub packages) instead of
# the repository copies. Set NANOBOT_E2E_PYTHON to a Python 3.11+ that can
# import nanobot to also exercise the real gateway config loader in scenario E.
#
# Runs on any Linux or macOS host with bash, tar and python3.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DELIVERY_SRC=""
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --delivery)
      [ $# -ge 2 ] || { echo "missing value for --delivery" >&2; exit 2; }
      DELIVERY_SRC="$2"; shift 2 ;;
    --delivery=*) DELIVERY_SRC="${1#--delivery=}"; shift ;;
    --keep) KEEP=1; shift ;;
    -h|--help)
      sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
if [ -n "$DELIVERY_SRC" ]; then
  DELIVERY_SRC="$(cd "$DELIVERY_SRC" 2>/dev/null && pwd)" || { echo "delivery dir not found" >&2; exit 2; }
  [ -f "$DELIVERY_SRC/install-stack.sh" ] || { echo "delivery missing install-stack.sh: $DELIVERY_SRC" >&2; exit 2; }
  [ -f "$DELIVERY_SRC/webui/model_config.py" ] || { echo "delivery missing webui/model_config.py: $DELIVERY_SRC" >&2; exit 2; }
fi

T="$(mktemp -d /tmp/model-e2e-XXXXXX)"
BIN="$T/bin"; DLV="$T/delivery"; HOME_T="$T/home"; MODEL_DIR="$T/model-server"
mkdir -p "$BIN" "$DLV/main" "$DLV/voice" "$HOME_T" "$T/tmp"

cleanup() {
  stop_webui
  stop_model_server
  if [ "${KEEP:-0}" = 1 ]; then
    echo "kept: $T"
  else
    rm -rf "$T"
  fi
}
trap cleanup EXIT

export TMPDIR="$T/tmp"
export HOME="$HOME_T"
export PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin"
export SYSTEMD=no

PASS=0; FAIL=0; SKIP=0
ok()    { PASS=$((PASS + 1)); echo "ok   $*"; }
bad()   { FAIL=$((FAIL + 1)); echo "FAIL $*"; [ -n "${CASE:-}" ] && [ -f "$CASE/rc" ] && echo "     rc=$(cat "$CASE/rc")"; [ -n "${OUT:-}" ] && [ -f "$OUT" ] && tail -8 "$OUT" | sed "s/^/     /"; }
check() { if eval "$2"; then ok "$1"; else bad "$1 :: $2"; fi; }
skip()  { SKIP=$((SKIP + 1)); echo "SKIP $*"; }

check_json() { # check_json <label> <json file> <python expression over d>
  if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); raise SystemExit(0 if eval(sys.argv[2]) else 1)' "$2" "$3"; then
    ok "$1"
  else
    bad "$1 :: $3"
  fi
}

# ---------------------------------------------------------------- PATH stubs
cat > "$BIN/uname" <<'EOF'
#!/bin/bash
case "${1:-}" in
  -m) echo "${FAKE_ARCH:-x86_64}" ;;
  -s) echo "${FAKE_OS:-Linux}" ;;
  -r) echo "${FAKE_KERNEL:-6.6.0}" ;;
  -srm) echo "${FAKE_OS:-Linux} ${FAKE_KERNEL:-6.6.0} ${FAKE_ARCH:-x86_64}" ;;
  *) /usr/bin/uname "$@" ;;
esac
EOF
cat > "$BIN/ldd" <<'EOF'
#!/bin/bash
echo "ldd (GNU libc) ${FAKE_GLIBC:-2.38}"
EOF
cat > "$BIN/mx-smi" <<'EOF'
#!/bin/bash
[ "${FAKE_NO_GPU:-1}" = 1 ] && exit 0
for i in $(seq 0 $((${FAKE_GPUS:-1} - 1))); do echo "GPU#$i    MetaX N260      0000:0$i:00.0   Available"; done
EOF
cat > "$BIN/free" <<'EOF'
#!/bin/bash
echo "               total        used        free"
echo "Mem:           ${FAKE_MEM_GB:-64}         10           5"
EOF
cat > "$BIN/df" <<'EOF'
#!/bin/bash
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
echo "/dev/root $(( ${FAKE_DISK_GB:-650} * 1024 * 1024 )) 1 $(( ${FAKE_DISK_GB:-650} * 1024 * 1024 )) 1% /"
EOF
cat > "$BIN/hostname" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "-I" ]; then echo "${FAKE_IP:-10.0.0.5}"; else echo testhost; fi
EOF
cat > "$BIN/ss" <<'EOF'
#!/bin/bash
echo "State Recv-Q Send-Q Local Address:Port Peer Address:Port Process"
exit 0
EOF
cat > "$BIN/nvidia-smi" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$BIN/lspci" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$BIN/sw_vers" <<'EOF'
#!/bin/bash
case "${1:-}" in
  -productName) echo "macOS" ;;
  -productVersion) echo "27.0" ;;
  -buildVersion) echo "26A428" ;;
  *) echo "macOS 27.0" ;;
esac
EOF
cat > "$BIN/sysctl" <<'EOF'
#!/bin/bash
exit 1
EOF
cat > "$BIN/system_profiler" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$BIN/lsof" <<'EOF'
#!/bin/bash
exit 1
EOF
cat > "$BIN/ipconfig" <<'EOF'
#!/bin/bash
exit 1
EOF
cat > "$BIN/curl" <<'EOF'
#!/bin/bash
url=""
for a in "$@"; do case "$a" in http*) url="$a" ;; esac; done
case "$url" in
  *:/health*|*/health)
    if [ -n "${FAKE_HEALTH_ALWAYS:-}" ] || [ -f "${FAKE_GW_RUNNING:-/nonexistent}" ]; then echo -n 200; else echo -n 000; fi ;;
  *) echo -n "${FAKE_CURL_CODE:-200}" ;;
esac
EOF
cat > "$BIN/pm2" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$BIN/docker" <<'EOF'
#!/bin/bash
exit 1
EOF
cat > "$BIN/systemctl" <<'EOF'
#!/bin/bash
exit 0
EOF
chmod +x "$BIN"/*
export FAKE_NO_GPU=1

# ---------------------------------------------------------------- delivery
copy_delivery() {
  if [ -n "$DELIVERY_SRC" ]; then
    local src="$DELIVERY_SRC"
    cp "$src/install-stack.sh" "$src/install-stack-driver.sh" "$src/install-stack-model-ui.sh" \
       "$src/install-stack-gateway-stop.sh" "$src/install-stack-config.sh" "$src/uninstall-stack.sh" "$DLV/"
    cp "$src/webui/start-installer-webui.sh" "$DLV/"
    mkdir -p "$DLV/webui" "$DLV/voice"
    cp -R "$src/webui/app" "$src/webui/server" "$DLV/webui/"
    cp "$src/webui/model_config.py" "$DLV/webui/"
    cp "$src/voice/install-voice.sh" "$DLV/voice/"
    [ -f "$src/install-voice.sh" ] && cp "$src/install-voice.sh" "$DLV/"
    DELIVERY_KIND="delivery:$src"
  else
    local src="$REPO/packaging"
    cp "$src/install-stack.sh" "$src/install-stack-driver.sh" "$src/install-stack-model-ui.sh" \
       "$src/install-stack-gateway-stop.sh" "$src/install-stack-config.sh" "$src/uninstall-stack.sh" "$DLV/"
    cp "$src/webui/start-installer-webui.sh" "$DLV/"
    mkdir -p "$DLV/webui" "$DLV/voice"
    cp -R "$src/webui/app" "$src/webui/server" "$DLV/webui/"
    cp "$src/webui/model_config.py" "$DLV/webui/"
    cp "$src/install-voice.sh" "$DLV/voice/"
    cp "$src/install-voice.sh" "$DLV/"
    DELIVERY_KIND="repo:$src"
  fi
  chmod +x "$DLV/install-stack.sh" "$DLV/uninstall-stack.sh" "$DLV/start-installer-webui.sh" \
           "$DLV/voice/install-voice.sh" 2>/dev/null || true
  [ -f "$DLV/install-voice.sh" ] && chmod +x "$DLV/install-voice.sh" || true
}
copy_delivery
WIZ="$DLV/install-stack.sh"

# Stub packages: a main tarball that creates a fake prefix and a gateway shim,
# and an extras tarball that mimics the real extras config merge (tools.mcpServers).
make_stub_packages() {
  local src="$T/src-main/nanobot-offline"
  rm -rf "$T/src-main"
  mkdir -p "$src"
  cat > "$src/install.sh" <<'EOS'
#!/bin/bash
P="$1"
mkdir -p "$P/python/bin" "$P/bin" "$P/data/workspace"
cat > "$P/bin/nanobot" <<'NB'
#!/bin/bash
echo "nanobot $*" >> "${FAKE_NANOBOT_LOG:-/dev/null}"
case "$1 $2" in
  "gateway --background")
    cfg=""; prev=""
    for a in "$@"; do [ "$prev" = "--config" ] && cfg="$a"; prev="$a"; done
    [ -n "$cfg" ] && printf '%s\n' "$cfg" > "${FAKE_GW_CONFIG_LOG:-/dev/null}"
    touch "${FAKE_GW_RUNNING:-/dev/null}"
    exit 0 ;;
  "gateway stop") rm -f "${FAKE_GW_RUNNING:-/dev/null}"; exit 0 ;;
esac
exit 0
NB
chmod +x "$P/bin/nanobot"
for f in nanobot python python3; do
  printf '#!/bin/bash\nexit 0\n' > "$P/python/bin/$f"
  chmod +x "$P/python/bin/$f"
done
mkdir -p "$P/python/lib/python3.12/site-packages/nanobot/webui"
echo 'def is_local_browser_request(connection, headers):' > "$P/python/lib/python3.12/site-packages/nanobot/webui/http_utils.py"
echo '    return False' >> "$P/python/lib/python3.12/site-packages/nanobot/webui/http_utils.py"
echo "stub main installed"
EOS
  chmod +x "$src/install.sh"
  ( cd "$T/src-main" && tar -czf "$DLV/main/nanobot-offline-linux-x64-v0.4.2.tar.gz" nanobot-offline )

  local ex="$T/src-extras/nanobot-extras"
  rm -rf "$T/src-extras"
  mkdir -p "$ex"
  cat > "$ex/install-extras.sh" <<'EOS'
#!/bin/bash
PREFIX="$1"; WS="$2"; shift 2 || true
DATA=""
while [ $# -gt 0 ]; do
  case "$1" in
    --data-dir) DATA="$2"; shift 2 ;;
    *) shift ;;
  esac
done
[ -n "$DATA" ] || { echo "stub extras: missing --data-dir" >&2; exit 1; }
mkdir -p "$DATA/cli-apps" "$WS"
printf '[]\n' > "$DATA/cli-apps/installed.json"
python3 - "$DATA/config.json" "$PREFIX" <<'PY'
import json, sys
path, prefix = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    data = json.load(handle)
tools = data.setdefault("tools", {})
servers = tools.setdefault("mcpServers", {})
servers["nanobot-extras"] = {"command": "python3", "args": [prefix + "/bin/extras_mcp.py"]}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(data, handle, ensure_ascii=False, indent=2)
    handle.write("\n")
PY
echo "stub extras installed"
EOS
  chmod +x "$ex/install-extras.sh"
  ( cd "$T/src-extras" && tar -czf "$DLV/main/nanobot-extras-v0.4.2.tar.gz" nanobot-extras )
}
make_stub_packages

# ---------------------------------------------------------------- model stub
MODEL_SERVER_PID=""
MODEL_URL=""
stop_model_server() {
  [ -n "$MODEL_SERVER_PID" ] && { kill "$MODEL_SERVER_PID" 2>/dev/null; wait "$MODEL_SERVER_PID" 2>/dev/null; }
  MODEL_SERVER_PID=""
}
start_model_server() {
  mkdir -p "$MODEL_DIR"
  printf '{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}' > "$MODEL_DIR/models.json"
  python3 - "$MODEL_DIR" > "$MODEL_DIR/server.log" 2>&1 <<'PY' &
import http.server, json, os, sys
root = sys.argv[1]

def read(name, default=""):
    try:
        with open(os.path.join(root, name), encoding="utf-8") as handle:
            return handle.read()
    except OSError:
        return default

class Handler(http.server.BaseHTTPRequestHandler):
    def _record(self, body=""):
        with open(os.path.join(root, "requests.log"), "a", encoding="utf-8") as log:
            log.write("%s %s\t%s\t%s\n" % (
                self.command, self.path,
                self.headers.get("Authorization") or "",
                body.replace("\n", " ")[:400]))

    def _send(self, status, payload):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self._record()
        if self.path.split("?")[0].endswith("/models"):
            try:
                payload = json.loads(read("models.json", ""))
            except ValueError:
                payload = {"data": [{"id": "qwen3-8b"}]}
            self._send(200, payload)
            return
        self._send(404, {"error": "not found"})

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length).decode("utf-8", "replace")
        self._record(raw)
        if self.path.split("?")[0].endswith("/chat/completions"):
            try:
                request = json.loads(raw)
            except ValueError:
                request = {}
            model = request.get("model") or ""
            self._send(200, {
                "id": "chatcmpl-e2e",
                "object": "chat.completion",
                "model": model,
                "choices": [{
                    "index": 0,
                    "message": {"role": "assistant", "content": "pong: " + model},
                    "finish_reason": "stop",
                }],
                "usage": {"prompt_tokens": 1, "completion_tokens": 3, "total_tokens": 4},
            })
            return
        self._send(404, {"error": "not found"})

    def log_message(self, *args):
        pass

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(root, "port"), "w", encoding="utf-8") as handle:
    handle.write(str(server.server_address[1]))
server.serve_forever()
PY
  MODEL_SERVER_PID=$!
  local i
  for i in $(seq 1 100); do [ -s "$MODEL_DIR/port" ] && break; sleep 0.05; done
  MODEL_URL="http://127.0.0.1:$(cat "$MODEL_DIR/port")/v1"
}
start_model_server
if [ -s "$MODEL_DIR/port" ]; then
  ok "stub model server started"
else
  bad "stub model server did not become ready"
fi

# ---------------------------------------------------------------- WebUI harness
WEBUI_PID=""
WEBUI_PORT=""
stop_webui() {
  if [ -n "$WEBUI_PID" ]; then
    kill "$WEBUI_PID" 2>/dev/null
    wait "$WEBUI_PID" 2>/dev/null
    kill -9 "$WEBUI_PID" 2>/dev/null
  fi
  WEBUI_PID=""; WEBUI_PORT=""
}

# The installer servers run install-stack.sh in --driver mode. Record its argv
# and environment so the suite can prove the key only travels in the env.
cat > "$BIN/stack-wrap.sh" <<'EOS'
#!/bin/bash
printf '%s\n' "$@" > "${E2E_ARGV_LOG:-/dev/null}"
env | LC_ALL=C sort > "${E2E_ENV_LOG:-/dev/null}"
args=("$@")
if [ -n "${E2E_REPORT_DIR:-}" ]; then
  case " $* " in
    *" --report-dir "*) ;;
    *) args+=(--report-dir "$E2E_REPORT_DIR") ;;
  esac
fi
exec "${E2E_REAL_STACK:?}" "${args[@]}"
EOS
chmod +x "$BIN/stack-wrap.sh"

start_webui() {
  local token="$1"
  : > "$CASE/webui.log"
  (
    cd "$DLV/webui" || exit 1
    exec env \
      INSTALLER_WEBUI_TOKEN="$token" \
      INSTALL_STACK_BIN="$BIN/stack-wrap.sh" \
      E2E_REAL_STACK="$WIZ" \
      E2E_ARGV_LOG="$CASE/argv.last" \
      E2E_ENV_LOG="$CASE/env.last" \
      E2E_REPORT_DIR="$CASE/reports" \
      python3 -m server --bind 127.0.0.1 --port 0 \
        --static-dir "$DLV/webui/app" --log-file "$CASE/server.log" --keep-alive
  ) > "$CASE/webui.log" 2>&1 &
  WEBUI_PID=$!
  local i ready=""
  for i in $(seq 1 200); do
    ready="$(sed -n 's/^READY //p' "$CASE/webui.log" 2>/dev/null | head -1)"
    [ -n "$ready" ] && break
    sleep 0.05
  done
  [ -n "$ready" ] || return 1
  WEBUI_PORT="$(printf '%s' "$ready" | sed -E 's#.*:([0-9]+)/.*#\1#')"
  [ -n "$WEBUI_PORT" ]
}

cat > "$T/webui_flow.py" <<'PY'
"""Drive one installer-WebUI session: exchange, model config, form, install."""
import argparse
import http.client
import json
import os
import sys
import time


def request(port, method, path, body=None, cookie=None, timeout=30):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    try:
        headers = {}
        raw = None
        if body is not None:
            raw = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
        if cookie:
            headers["Cookie"] = cookie
        conn.request(method, path, body=raw, headers=headers)
        response = conn.getresponse()
        return response.status, dict(response.getheaders()), response.read()
    finally:
        conn.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--token", required=True)
    parser.add_argument("--job", required=True)
    parser.add_argument("--capture", default="")
    parser.add_argument("--timeout", type=float, default=120.0)
    args = parser.parse_args()
    with open(args.job, encoding="utf-8") as handle:
        job = json.load(handle)
    key = os.environ.get("E2E_MODEL_KEY") or ""
    captures = []
    out = {"detect": None, "fetch": None, "validate": None, "form": None,
           "task": None, "state": None, "report": None, "log": None}

    def record(path, status, data):
        captures.append({"path": path, "status": status,
                         "body": data.decode("utf-8", "replace")})

    status, headers, data = request(args.port, "GET", "/?token=" + args.token)
    cookie = ""
    for name, value in headers.items():
        if name.lower() == "set-cookie":
            cookie = value.split(";")[0]
    if status != 303 or not cookie:
        print(json.dumps({"error": "token exchange failed", "status": status}))
        return 1
    record("/", status, data)

    def post(path, payload, with_key=False):
        body = dict(payload)
        if with_key and key:
            body["model_api_key"] = key
        raw_status, _, raw = request(args.port, "POST", path, body, cookie=cookie)
        record(path, raw_status, raw)
        try:
            parsed = json.loads(raw.decode("utf-8"))
        except ValueError:
            parsed = {"raw": raw.decode("utf-8", "replace")}
        return raw_status, parsed

    if job.get("detect_data_dir"):
        status, payload = post("/api/model-config/detect",
                               {"data_dir": job["detect_data_dir"]})
        out["detect"] = {"status": status, "payload": payload}
    if job.get("fetch_api_base"):
        fetch = {"api_base": job["fetch_api_base"]}
        if job.get("fetch_key") and key:
            fetch["api_key"] = key
        status, payload = post("/api/model-config/fetch", fetch)
        out["fetch"] = {"status": status, "payload": payload}
    if job.get("form") is not None:
        status, payload = post("/api/form", job["form"], with_key=bool(job.get("use_key")))
        out["form"] = {"status": status, "payload": payload}
    if job.get("validate"):
        status, payload = post("/api/validate", job["form"], with_key=bool(job.get("use_key")))
        out["validate"] = {"status": status, "payload": payload}
    if job.get("install"):
        status, payload = post("/api/task", {"action": "start"})
        if status != 200:
            out["task"] = {"status": "start_failed", "http": status, "payload": payload}
        else:
            deadline = time.time() + args.timeout
            state = {}
            while time.time() < deadline:
                state_status, _, raw = request(args.port, "GET", "/api/state", cookie=cookie)
                record("/api/state", state_status, raw)
                try:
                    state = json.loads(raw.decode("utf-8"))
                except ValueError:
                    state = {}
                task = state.get("task") or {}
                if task.get("status") in ("succeeded", "failed", "aborted"):
                    break
                time.sleep(0.1)
            out["task"] = state.get("task")
            out["state"] = state
        report_status, _, report_raw = request(args.port, "GET", "/api/report", cookie=cookie)
        record("/api/report", report_status, report_raw)
        out["report"] = {"status": report_status,
                         "body": report_raw.decode("utf-8", "replace") if report_status == 200 else ""}
        log_status, _, log_raw = request(args.port, "GET", "/api/log", cookie=cookie)
        record("/api/log", log_status, log_raw)
        out["log"] = {"status": log_status,
                      "body": log_raw.decode("utf-8", "replace")[:200000]}

    if args.capture:
        with open(args.capture, "w", encoding="utf-8") as handle:
            for item in captures:
                handle.write("### %s %s\n%s\n" % (item["path"], item["status"], item["body"]))
    print(json.dumps(out, ensure_ascii=False))
    return 0


sys.exit(main())
PY

flow_expr() { # flow_expr <label> <flow json> <expression over f>
  if python3 -c 'import json,sys; f=json.load(open(sys.argv[1])); raise SystemExit(0 if eval(sys.argv[2],{"f":f}) else 1)' "$2" "$3"; then
    ok "$1"
  else
    bad "$1 :: $3"
  fi
}

# ---------------------------------------------------------------- cases
reset_case() {
  stop_webui
  CASE="$T/case-$1"
  mkdir -p "$CASE/home" "$CASE/reports"
  export HOME="$CASE/home"
  export FAKE_NANOBOT_LOG="$CASE/nanobot.log"
  export FAKE_GW_RUNNING="$CASE/gw.running"
  export FAKE_GW_CONFIG_LOG="$CASE/gw.config"
  export INSTALL_STACK_LOG="$CASE/install.log"
  : > "$FAKE_NANOBOT_LOG"; : > "$INSTALL_STACK_LOG"; rm -f "$FAKE_GW_RUNNING" "$FAKE_GW_CONFIG_LOG"
  unset NANOBOT_MODEL_API_KEY
  OUT="$CASE/out.txt"; : > "$OUT"
}

run_wiz() { # run_wiz <args...>
  ( cd "$DLV" && bash "$WIZ" "$@" < /dev/null > "$OUT" 2>&1 )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

report_of() { ls -t "$CASE"/reports/install-report-*.md 2>/dev/null | head -1; }

SECRET="sk-e2e-model-secret-7c41"
SECRET_B="sk-e2e-tui-secret-2b90"

echo "== A: WebUI path (detect -> fetch -> install main+extras)"
reset_case webui-a
mkdir -p "$CASE/data"
cat > "$CASE/data/config.json" <<JSON
{
  "gateway": {"host": "0.0.0.0", "port": 18831, "restartMode": "auto"},
  "channels": {"websocket": {"enabled": true, "host": "127.0.0.1", "port": 18832}},
  "transcription": {"enabled": true, "provider": "local-whisper", "model": "whisper-medium", "language": "zh"},
  "tools": {"mcpServers": {"seed": {"command": "stub-mcp"}}, "restrictToWorkspace": true},
  "agents": {"defaults": {"temperature": 0.2}}
}
JSON
TOKEN_A="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
start_webui "$TOKEN_A" || true
if [ -n "$WEBUI_PORT" ]; then
  ok "A: installer WebUI server started"
else
  bad "A: installer WebUI server did not become ready"
fi
cat > "$CASE/job.json" <<JSON
{
  "detect_data_dir": "$CASE/data",
  "fetch_api_base": "$MODEL_URL",
  "fetch_key": true,
  "use_key": true,
  "form": {
    "prefix": "$CASE/prefix",
    "data_dir": "$CASE/data",
    "gw_port": "18831",
    "ws_port": "18832",
    "components": "main,extras",
    "model_api_base": "$MODEL_URL",
    "model_id": "qwen3-32b"
  },
  "validate": true,
  "install": true
}
JSON
E2E_MODEL_KEY="$SECRET" python3 "$T/webui_flow.py" --port "$WEBUI_PORT" --token "$TOKEN_A" \
  --job "$CASE/job.json" --capture "$CASE/capture.txt" > "$CASE/flow.json" 2> "$CASE/flow.err"
echo "$?" > "$CASE/flow.rc"
check "A: webui flow exits 0" '[ "$(cat "$CASE/flow.rc")" = 0 ] && python3 -c "import json;json.load(open(\"$CASE/flow.json\"))"'
flow_expr "A: detect reports no existing model" "$CASE/flow.json" 'f["detect"]["status"]==200 and f["detect"]["payload"]["found"] is False and f["detect"]["payload"]["status"]=="not_found"'
flow_expr "A: fetch lists stub models and defaults to first" "$CASE/flow.json" 'f["fetch"]["status"]==200 and f["fetch"]["payload"]["models"]==["qwen3-8b","qwen3-32b"] and f["fetch"]["payload"]["selected"]=="qwen3-8b"'
flow_expr "A: validate accepts the chosen URL/model" "$CASE/flow.json" 'f["validate"]["status"]==200 and f["validate"]["payload"]["rc"]==0 and [x for x in f["validate"]["payload"]["fields"] if x["field"] in ("model_api_base","model_id") and x["ok"]] and len([x for x in f["validate"]["payload"]["fields"] if x["field"] in ("model_api_base","model_id") and x["ok"]])==2'
flow_expr "A: install task succeeded" "$CASE/flow.json" 'f["task"]["status"]=="succeeded" and f["task"]["result"]["exit_code"]==0'
flow_expr "A: result page shows chosen provider/model" "$CASE/flow.json" 'f["state"]["screen"]=="result" and f["task"]["result"]["model"]=={"configured":True,"provider":"custom-127-0-0-1","preset":"qwen3-32b","model":"qwen3-32b","api_base":"'"$MODEL_URL"'","config_path":"'"$CASE/data/config.json"'"}'
flow_expr "A: markdown report shows model" "$CASE/flow.json" 'f["report"]["status"]==200 and "provider：custom-127-0-0-1" in f["report"]["body"] and "model：qwen3-32b" in f["report"]["body"] and "apiBase：'"$MODEL_URL"'" in f["report"]["body"]'
check_json "A: config wrote providers/presets/defaults" "$CASE/data/config.json" 'd["providers"]["custom-127-0-0-1"]["apiBase"]=="'"$MODEL_URL"'" and d["providers"]["custom-127-0-0-1"]["apiKey"]=="'"$SECRET"'" and d["providers"]["custom-127-0-0-1"]["api"]["preferredApi"]=="chat_completions" and d["modelPresets"]["qwen3-32b"]=={"model":"qwen3-32b","provider":"custom-127-0-0-1"} and d["agents"]["defaults"]["modelPreset"]=="qwen3-32b" and d["agents"]["defaults"]["model"]=="qwen3-32b" and d["agents"]["defaults"]["provider"]=="custom-127-0-0-1"'
check_json "A: existing gateway/websocket/transcription/mcp fields kept" "$CASE/data/config.json" 'd["gateway"]["port"]==18831 and d["gateway"]["restartMode"]=="auto" and d["channels"]["websocket"]=={"enabled":True,"host":"127.0.0.1","port":18832,"websocketRequiresToken":False} and d["transcription"]["provider"]=="local-whisper" and d["transcription"]["model"]=="whisper-medium" and d["tools"]["mcpServers"]["seed"]=={"command":"stub-mcp"} and d["tools"]["restrictToWorkspace"] is True and d["agents"]["defaults"]["temperature"]==0.2'
check_json "A: extras config merged after model step" "$CASE/data/config.json" 'd["tools"]["mcpServers"]["nanobot-extras"]["args"][0].endswith("/bin/extras_mcp.py") and "modelPresets" in d'
check "A: extras installed marker" '[ -f "$CASE/data/cli-apps/installed.json" ]'
check "A: gateway started with the target config" '[ -f "$CASE/gw.running" ] && [ "$(cat "$CASE/gw.config")" = "$CASE/data/config.json" ] && grep -q "gateway --background" "$FAKE_NANOBOT_LOG"'
check "A: fetch sent the typed key to the model server" 'grep -q "GET /v1/models" "$MODEL_DIR/requests.log" && grep -q "Bearer $SECRET" "$MODEL_DIR/requests.log"'
check "A: key not in page responses/report/request log" '! grep -qF "$SECRET" "$CASE/capture.txt" && ! grep -qF "$SECRET" "$CASE/server.log" && ! grep -qF "$SECRET" "$(report_of)" && ! grep -qF "$SECRET" "$CASE/flow.json"'
check "A: key not in server or install logs" '! grep -qF "$SECRET" "$CASE/webui.log" && ! grep -qF "$SECRET" "$CASE/install.log" && ! grep -qF "$SECRET" "$FAKE_NANOBOT_LOG"'
check "A: key not in install argv, is in child env" '! grep -qF "$SECRET" "$CASE/argv.last" && grep -qF "NANOBOT_MODEL_API_KEY=$SECRET" "$CASE/env.last"'
check "A: install argv carries model flags" 'grep -q -- "--model-api-base" "$CASE/argv.last" && grep -q -- "--model-id" "$CASE/argv.last" && grep -q -- "--components" "$CASE/argv.last" && grep -q "main,extras" "$CASE/argv.last"'
stop_webui

echo "== B: TUI path (--yes) writes the same model via the shared module"
reset_case tui-b
export NANOBOT_MODEL_API_KEY="$SECRET_B"
check "B: tui install exits 0" '[ "$(run_wiz --yes --components main,extras --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18841 --ws-port 18842 --model-api-base "'"$MODEL_URL"'/" --model-id "qwen3-32b" --report-dir "$CASE/reports")" = 0 ]'
check "B: model step runs between config and gateway" 'grep -q "执行：config" "$OUT" && grep -q "执行：model" "$OUT" && grep -q "执行：gateway" "$OUT" && [ "$(grep -n "执行：config" "$OUT" | cut -d: -f1)" -lt "$(grep -n "执行：model" "$OUT" | cut -d: -f1)" ] && [ "$(grep -n "执行：model" "$OUT" | cut -d: -f1)" -lt "$(grep -n "执行：gateway" "$OUT" | cut -d: -f1)" ]'
check "B: summary and report show the chosen model" 'r="$(report_of)"; grep -q "配置模型 → qwen3-32b（'"$MODEL_URL"'/）" "$OUT" && grep -q "provider：custom-127-0-0-1" "$r" && grep -q "preset：qwen3-32b" "$r" && grep -q "model：qwen3-32b" "$r" && grep -q "apiBase：'"$MODEL_URL"'" "$r" && grep -q -- "- model：done" "$r"'
check_json "B: tui config wrote the same model subtree as the webui path" "$CASE/data/config.json" 'd["providers"]["custom-127-0-0-1"]["apiBase"]=="'"$MODEL_URL"'" and d["providers"]["custom-127-0-0-1"]["apiKey"]=="'"$SECRET_B"'" and d["modelPresets"]["qwen3-32b"]=={"model":"qwen3-32b","provider":"custom-127-0-0-1"} and d["agents"]["defaults"]["modelPreset"]=="qwen3-32b" and d["agents"]["defaults"]["model"]=="qwen3-32b" and d["agents"]["defaults"]["provider"]=="custom-127-0-0-1"'
cat > "$T/compare_model.py" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    first = json.load(handle)
with open(sys.argv[2], encoding="utf-8") as handle:
    second = json.load(handle)
def without_keys(data):
    copy = json.loads(json.dumps(data))
    copy.pop("apiKey", None)
    return copy

first_providers = {name: without_keys(conf) for name, conf in (first.get("providers") or {}).items()}
second_providers = {name: without_keys(conf) for name, conf in (second.get("providers") or {}).items()}
if first_providers != second_providers:
    raise SystemExit("providers differ: %r != %r" % (first_providers, second_providers))
if first.get("modelPresets") != second.get("modelPresets"):
    raise SystemExit("modelPresets differ")
for key in ("modelPreset", "model", "provider"):
    if first["agents"]["defaults"].get(key) != second["agents"]["defaults"].get(key):
        raise SystemExit("agents.defaults.%s differs" % key)
PY
check "B: webui and tui wrote identical model subtrees" 'python3 "$T/compare_model.py" "$T/case-webui-a/data/config.json" "$CASE/data/config.json"'
check "B: tui install delegates to the shared model module" 'grep -qF "webui/model_config.py\" detect" "$WIZ" && grep -qF "\"\$helper\" write" "$WIZ" && ! grep -nE "modelPresets|supportedApis|urllib|http\.client" "$WIZ"'
check "B: extras and gateway ran" '[ -f "$CASE/data/cli-apps/installed.json" ] && [ -f "$CASE/gw.running" ] && grep -q "gateway --background" "$FAKE_NANOBOT_LOG"'
check "B: key not in output/log/report/argv" '! grep -qF "$SECRET_B" "$OUT" && ! grep -qF "$SECRET_B" "$CASE/install.log" && ! grep -qF "$SECRET_B" "$(report_of)" && ! grep -qF "$SECRET_B" "$FAKE_NANOBOT_LOG"'

echo "== C: existing config reuse, override, and idempotent rerun"
reset_case reuse-c
mkdir -p "$CASE/data"
cat > "$CASE/data/config.json" <<JSON
{
  "gateway": {"host": "0.0.0.0", "port": 18851},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.5", "port": 18852}},
  "transcription": {"enabled": true, "provider": "local-whisper", "model": "whisper-medium"},
  "tools": {"mcpServers": {"seed": {"command": "stub-mcp"}}, "restrictToWorkspace": true},
  "providers": {"local": {"displayName": "Local", "apiBase": "$MODEL_URL", "apiKey": "existing-key", "api": {"supportedApis": ["chat_completions"], "preferredApi": "chat_completions"}}},
  "modelPresets": {"qwen3-32b": {"model": "qwen3-32b", "provider": "local"}},
  "agents": {"defaults": {"modelPreset": "qwen3-32b", "model": "qwen3-32b", "provider": "local", "extra": 1}, "other": {"x": true}}
}
JSON
DETECT_OUT="$CASE/detect.json"
python3 "$DLV/webui/model_config.py" detect --data-dir "$CASE/data" > "$DETECT_OUT" 2> "$CASE/detect.err"
echo "$?" > "$CASE/detect.rc"
check "C: detect exits 0" '[ "$(cat "$CASE/detect.rc")" = 0 ]'
check_json "C: detect autofills URL and existing default model" "$DETECT_OUT" 'd["found"] is True and d["api_base"]=="'"$MODEL_URL"'" and d["provider"]=="local" and d["preset"]=="qwen3-32b" and d["model"]=="qwen3-32b" and d["has_api_key"] is True and d["source"]=="'"$CASE/data/config.json"'"'
check "C: detect never prints the existing key" '! grep -qF "existing-key" "$DETECT_OUT" && ! grep -qF "existing-key" "$CASE/detect.err"'
check "C: override install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18851 --ws-port 18852 --model-api-base "'"$MODEL_URL"'" --model-id "qwen3-8b" --report-dir "$CASE/reports")" = 0 ]'
check_json "C: override keeps provider, key and unrelated fields" "$CASE/data/config.json" 'd["providers"]["local"]["apiBase"]=="'"$MODEL_URL"'" and d["providers"]["local"]["apiKey"]=="existing-key" and d["modelPresets"]["qwen3-32b"]=={"model":"qwen3-32b","provider":"local"} and d["agents"]["defaults"]["extra"]==1 and d["agents"]["other"]=={"x":True} and d["gateway"]["port"]==18851 and d["channels"]["websocket"]["port"]==18852 and d["transcription"]["model"]=="whisper-medium" and d["tools"]["mcpServers"]=={"seed":{"command":"stub-mcp"}} and d["tools"]["restrictToWorkspace"] is True'
check_json "C: override switched the default model on the same provider" "$CASE/data/config.json" 'd["modelPresets"]["qwen3-8b"]=={"model":"qwen3-8b","provider":"local"} and d["agents"]["defaults"]["modelPreset"]=="qwen3-8b" and d["agents"]["defaults"]["model"]=="qwen3-8b" and d["agents"]["defaults"]["provider"]=="local"'
check "C: override report shows the chosen model" 'r="$(report_of)"; grep -q "provider：local" "$r" && grep -q "preset：qwen3-8b" "$r" && grep -q "model：qwen3-8b" "$r"'
check "C: one backup after the first write" '[ "$(ls "$CASE/data"/config.json.bak.* 2>/dev/null | wc -l | tr -d " ")" = 1 ]'
cp "$CASE/data/config.json" "$CASE/config.first"
INO_BEFORE="$(stat -c %i "$CASE/data/config.json" 2>/dev/null || stat -f %i "$CASE/data/config.json")"
check "C: identical rerun exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18851 --ws-port 18852 --model-api-base "'"$MODEL_URL"'" --model-id "qwen3-8b" --report-dir "$CASE/reports")" = 0 ]'
INO_AFTER="$(stat -c %i "$CASE/data/config.json" 2>/dev/null || stat -f %i "$CASE/data/config.json")"
check "C: identical rerun writes nothing and adds no backup" 'cmp -s "$CASE/config.first" "$CASE/data/config.json" && [ "$INO_AFTER" = "$INO_BEFORE" ] && [ "$(ls "$CASE/data"/config.json.bak.* 2>/dev/null | wc -l | tr -d " ")" = 1 ]'

echo "== D: unreachable model service, manual model, and unconfigured install"
reset_case fallback-d
DEAD_PORT="$(python3 - <<'PY'
import socket
sock = socket.socket()
sock.bind(("127.0.0.1", 0))
print(sock.getsockname()[1])
sock.close()
PY
)"
DEAD_URL="http://127.0.0.1:$DEAD_PORT/v1"
python3 "$DLV/webui/model_config.py" fetch --api-base "$DEAD_URL" > "$CASE/fetch.json" 2> "$CASE/fetch.err"
echo "$?" > "$CASE/fetch.rc"
check "D: unreachable fetch fails with a readable Chinese error" '[ "$(cat "$CASE/fetch.rc")" = 1 ] && grep -q "连接失败" "$CASE/fetch.err" && ! grep -q "Traceback" "$CASE/fetch.err"'
check_json "D: unreachable fetch reports ok=false" "$CASE/fetch.json" 'd["ok"] is False and d["code"]=="connection_failed" and "连接失败" in d["error"]'
check "D: hand-typed model still installs" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18861 --ws-port 18862 --model-api-base "'"$DEAD_URL"'" --model-id "manual-model" --report-dir "$CASE/reports")" = 0 ]'
check_json "D: hand-typed model written" "$CASE/data/config.json" 'd["modelPresets"]["manual-model"]=={"model":"manual-model","provider":"custom-127-0-0-1"} and d["agents"]["defaults"]["model"]=="manual-model" and d["providers"]["custom-127-0-0-1"]["apiBase"]=="'"$DEAD_URL"'"'
check "D: hand-typed model shown in report" 'r="$(report_of)"; grep -q "provider：custom-127-0-0-1" "$r" && grep -q "model：manual-model" "$r"'
reset_case fallback-none
check "D: unconfigured install exits 0" '[ "$(run_wiz --yes --components main,extras --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18863 --ws-port 18864 --report-dir "$CASE/reports")" = 0 ]'
check "D: unconfigured install completes other steps" 'grep -q "^  gateway   *done" "$OUT" && grep -q "^  extras    *done" "$OUT" && grep -q "RESULT:.*failed=0" "$OUT" && [ -f "$CASE/data/cli-apps/installed.json" ]'
check_json "D: unconfigured install writes no model fields" "$CASE/data/config.json" '"providers" not in d and "modelPresets" not in d and d["tools"]["mcpServers"]["nanobot-extras"] is not None'
check "D: report and summary mark the model as unconfigured" 'r="$(report_of)"; grep -q "## 模型配置" "$r" && grep -q "未配置模型" "$r" && ! grep -q "provider：" "$r" && grep -q "模型：未配置模型" "$OUT"'

echo "== E: gateway loads the selected model and talks to the stub"
CASE="$T/case-webui-a"
CFG_A="$CASE/data/config.json"
export HOME="$CASE/home"
cat > "$T/gateway_contract.py" <<'PY'
import json
import sys
import urllib.request

config_path, secret, expected_base = sys.argv[1], sys.argv[2], sys.argv[3]
with open(config_path, encoding="utf-8") as handle:
    config = json.load(handle)
defaults = config.get("agents", {}).get("defaults", {})
preset_name = defaults.get("modelPreset")
presets = config.get("modelPresets", {})
if not preset_name or preset_name not in presets:
    raise SystemExit("preset reference missing: %r" % preset_name)
preset = presets[preset_name]
model = preset.get("model") or defaults.get("model")
provider = preset.get("provider") or defaults.get("provider")
provider_conf = config.get("providers", {}).get(provider) or {}
api_base = provider_conf.get("apiBase") or provider_conf.get("api_base")
api_key = provider_conf.get("apiKey") or provider_conf.get("api_key")
assert model == "qwen3-32b", model
assert provider == "custom-127-0-0-1", provider
assert api_base == expected_base, (api_base, expected_base)
assert api_key == secret, "provider key missing"
assert defaults.get("model") != "anthropic/claude-opus-4-5"
assert model != "anthropic/claude-opus-4-5"
request = urllib.request.Request(
    api_base.rstrip("/") + "/chat/completions",
    data=json.dumps({"model": model, "messages": [{"role": "user", "content": "ping"}]}).encode("utf-8"),
    headers={"Content-Type": "application/json", "Authorization": "Bearer " + api_key},
    method="POST",
)
with urllib.request.urlopen(request, timeout=15) as response:
    payload = json.loads(response.read().decode("utf-8"))
assert payload["model"] == model, payload
content = payload["choices"][0]["message"]["content"]
assert content == "pong: " + model, content
print(json.dumps({"model": model, "provider": provider, "api_base": api_base}))
PY
python3 "$T/gateway_contract.py" "$CFG_A" "$SECRET" "$MODEL_URL" > "$CASE/gateway.json" 2> "$CASE/gateway.err"
echo "$?" > "$CASE/gateway.rc"
check "E: config resolves to the selected model and completes a chat" '[ "$(cat "$CASE/gateway.rc")" = 0 ]'
check "E: stub received the chat for the selected model" 'grep -q "POST /v1/chat/completions" "$MODEL_DIR/requests.log" && grep -q "Bearer $SECRET" "$MODEL_DIR/requests.log" && grep -q "\"model\": \"qwen3-32b\"" "$MODEL_DIR/requests.log"'
check "E: default anthropic model is not resolved" 'python3 -c "import json;d=json.load(open(\"$CASE/gateway.json\"));assert d[\"model\"]==\"qwen3-32b\" and d[\"provider\"]==\"custom-127-0-0-1\"" && ! grep -q "claude-opus-4-5" "$CASE/gateway.json"'

E2E_PY="${NANOBOT_E2E_PYTHON:-}"
if [ -z "$E2E_PY" ] && [ -x "$REPO/.venv/bin/python" ]; then
  E2E_PY="$REPO/.venv/bin/python"
fi
if [ -z "$E2E_PY" ]; then
  for candidate in python3.13 python3.12 python3.11; do
    if command -v "$candidate" >/dev/null 2>&1; then E2E_PY="$(command -v "$candidate")"; break; fi
  done
fi
if [ -n "$E2E_PY" ] && "$E2E_PY" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null; then
  cat > "$T/gateway_loader.py" <<'PY'
import json
import sys
from pathlib import Path

from nanobot.config.loader import load_config

config = load_config(Path(sys.argv[1]))
preset = config.resolve_preset()
name = config.get_provider_name(model=preset.model, preset=preset)
base = config.get_api_base(model=preset.model, preset=preset)
key = config.get_api_key(model=preset.model, preset=preset)
print(json.dumps({
    "model": preset.model,
    "provider": name,
    "api_base": base,
    "has_key": bool(key),
}, ensure_ascii=False))
PY
  ( cd "$REPO" && PYTHONPATH="$REPO" "$E2E_PY" "$T/gateway_loader.py" "$CFG_A" ) > "$CASE/loader.json" 2> "$CASE/loader.err"
  echo "$?" > "$CASE/loader.rc"
  if [ "$(cat "$CASE/loader.rc")" = 0 ]; then
    check "E: real gateway config loader resolves the selected model" 'python3 -c "import json;d=json.load(open(\"$CASE/loader.json\"));assert d[\"model\"]==\"qwen3-32b\" and d[\"provider\"]==\"custom-127-0-0-1\" and d[\"api_base\"]==\"'"$MODEL_URL"'\" and d[\"has_key\"]"'
    check "E: real loader resolves no anthropic provider" '! grep -q "anthropic" "$CASE/loader.json"'
  else
    bad "E: real gateway config loader failed with $E2E_PY"
  fi
else
  skip "E: real gateway config loader (set NANOBOT_E2E_PYTHON to a Python 3.11+ with nanobot deps)"
fi

echo
echo "delivery=$DELIVERY_KIND"
echo "PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" = 0 ]
