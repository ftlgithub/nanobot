#!/bin/bash
# Black-box tests for packaging/install-stack.sh.
#
# The only seam is the wizard CLI: stub commands on PATH, a temp HOME and
# prefix, and assertions on exit codes, created files, stub call logs and the
# Markdown report. No real PM2, docker, GPU or network is touched.
#
# Runs on any Linux or macOS host with bash, tar and python3.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WIZ="$REPO/packaging/install-stack.sh"
[ -f "$WIZ" ] || { echo "missing $WIZ"; exit 1; }
FIXTURE="$REPO/packaging/webui/tests/fixtures/protocol-v1.jsonl"
[ -f "$FIXTURE" ] || { echo "missing $FIXTURE"; exit 1; }

T="$(mktemp -d /tmp/istack-test-XXXXXX)"
trap '[ -n "${MODEL_SERVER_PID:-}" ] && { kill "$MODEL_SERVER_PID" 2>/dev/null; wait "$MODEL_SERVER_PID" 2>/dev/null; }; [ -n "${GW_PID:-}" ] && kill -KILL "$GW_PID" 2>/dev/null; [ -n "${KEEP:-}" ] && echo "kept: $T" || rm -rf "$T"' EXIT
BIN="$T/bin"; HOME_T="$T/home"; DLV="$T/delivery"
mkdir -p "$BIN" "$HOME_T" "$DLV" "$T/tmp"
export TMPDIR="$T/tmp"

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "ok   $*"; }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL $*"; [ -f "$CASE/rc" ] && echo "     rc=$(cat "$CASE/rc")"; [ -f "$OUT" ] && tail -6 "$OUT" | sed "s/^/     /"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1 :: $2"; fi; }

# proc_gone <pid>: the process exited (a zombie counts: it holds no port).
proc_gone() { local s; s="$(ps -p "$1" -o stat= 2>/dev/null | tr -d ' ')"; [ -z "$s" ] && return 0; case "$s" in Z*) return 0 ;; esac; return 1; }

# fake_gateway <cmdline> [stuck]: a live process in its own process group whose
# command line looks like this instance's `nanobot gateway --background`
# daemon; sets GW_PID. "stuck" ignores SIGTERM, so a stop that cannot work has
# to be reported. fake_gateway_in_group leaves it in this script's group.
fake_gateway() {
  python3 - "$1" "${2:-}" <<'PYG' &
import os, signal, sys
os.setpgrp()
if sys.argv[2] == "stuck":
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
os.execv("/bin/sleep", [sys.argv[1], "300"])
PYG
  GW_PID=$!
}
fake_gateway_in_group() { ( exec -a "$1" sleep 300 ) & GW_PID=$!; }
stop_fake_gateway() { [ -n "${GW_PID:-}" ] && { kill -KILL "$GW_PID" 2>/dev/null; wait "$GW_PID" 2>/dev/null; }; GW_PID=""; }

# ---------------------------------------------------------------- stubs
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
case "${1:-}" in
  -L) [ "${FAKE_NO_GPU:-0}" = 1 ] && exit 0; for i in $(seq 0 $((${FAKE_GPUS:-2} - 1))); do echo "GPU#$i    MetaX N260      0000:0$i:00.0   Available"; done ;;
  --show-memory) [ "${FAKE_NO_GPU:-0}" = 1 ] && exit 0; for i in $(seq 0 $((${FAKE_GPUS:-2} - 1))); do
      echo "GPU#$i  MetaX N260  0000:0$i:00.0"
      echo "    Memory"
      echo "        vis_vram total                            : 67108864 KB"
      echo "        vis_vram used                             : $((67108864 - ${FAKE_GPU_FREE_GB:-26} * 1024 * 1024)) KB"
      echo "        vis_vram usage                            : 50 %"; done ;;
  --show-process) echo "+----- Process -----+"; echo "|  1  12345  python  6000 |" ;;
  *) exit 0 ;;
esac
EOF

cat > "$BIN/free" <<'EOF'
#!/bin/bash
[ -n "${FAKE_FORBIDDEN_TOOLS_LOG:-}" ] && echo "free $*" >> "$FAKE_FORBIDDEN_TOOLS_LOG"
echo "               total        used        free"
echo "Mem:           ${FAKE_MEM_GB:-125}         10           5"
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
[ -n "${FAKE_FORBIDDEN_TOOLS_LOG:-}" ] && echo "ss $*" >> "$FAKE_FORBIDDEN_TOOLS_LOG"
[ -n "${FAKE_SS_FILE:-}" ] || exit 0
echo "State Recv-Q Send-Q Local Address:Port Peer Address:Port Process"
while IFS= read -r line; do
  # A listener whose pid is gone no longer holds the socket: dropping the line
  # models the port being released by the stopped process.
  pid=""
  case "$line" in *pid=*) pid="${line#*pid=}"; pid="${pid%%[,)]*}" ;; esac
  if [ -n "$pid" ]; then
    stat="$(ps -p "$pid" -o stat= 2>/dev/null | tr -d ' ')"
    case "$stat" in ''|Z*) continue ;; esac
  fi
  printf '%s\n' "$line"
done < "$FAKE_SS_FILE"
exit 0
EOF

cat > "$BIN/nvidia-smi" <<'EOF'
#!/bin/bash
[ "${FAKE_NVIDIA:-0}" = 1 ] || exit 0
for i in $(seq 0 $((${FAKE_NVIDIA_GPUS:-1} - 1))); do
  echo "${FAKE_NVIDIA_NAME:-NVIDIA GeForce RTX 4090}, 24576, ${FAKE_NVIDIA_FREE_MB:-20000}"
done
EOF

cat > "$BIN/lspci" <<'EOF'
#!/bin/bash
[ "${FAKE_LSPCI:-0}" = 1 ] || exit 0
echo "01:00.0 VGA compatible controller: ${FAKE_LSPCI_NAME:-NVIDIA Corporation AD102 [GeForce RTX 4090] (rev a1)}"
EOF

cat > "$BIN/sw_vers" <<'EOF'
#!/bin/bash
case "${1:-}" in
  -productName) echo "${FAKE_MAC_NAME:-macOS}" ;;
  -productVersion) echo "${FAKE_MAC_VERSION:-27.0}" ;;
  -buildVersion) echo "${FAKE_MAC_BUILD:-26A428}" ;;
  *) echo "${FAKE_MAC_NAME:-macOS} ${FAKE_MAC_VERSION:-27.0}" ;;
esac
EOF

cat > "$BIN/sysctl" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "-n" ]; then
  case "${2:-}" in
    hw.memsize) echo "${FAKE_MEM_BYTES:-25769803776}" ;;
    hw.model) echo "${FAKE_HW_MODEL:-Mac14,2}" ;;
    machdep.cpu.brand_string) echo "${FAKE_CPU_BRAND-Apple M4}" ;;
    *) exit 1 ;;
  esac
  exit 0
fi
exit 1
EOF

cat > "$BIN/system_profiler" <<'EOF'
#!/bin/bash
[ "${FAKE_DISPLAY_EMPTY:-0}" = 1 ] && exit 0
cat <<'OUT'
Graphics/Displays:

    Apple M4:

      Chipset Model: Apple M4
      Type: GPU
      Bus: Built-In
      Metal Support: Metal 4
OUT
EOF

cat > "$BIN/lsof" <<'EOF'
#!/bin/bash
port=""; terse=0
for a in "$@"; do
  case "$a" in
    -iTCP:*) port="${a#-iTCP:}" ;;
    -t) terse=1 ;;
  esac
done
[ -n "${FAKE_LSOF_LOG:-}" ] && echo "lsof $*" >> "$FAKE_LSOF_LOG"
if [ -n "${FAKE_LSOF_BUSY:-}" ] && [ "$port" = "$FAKE_LSOF_BUSY" ]; then
  pid="${FAKE_LSOF_PID:-4321}"
  # A listener whose pid is gone no longer holds the socket: dropping the row
  # models the port being released by the stopped process.
  if [ -n "${FAKE_LSOF_PID:-}" ]; then
    case "$(ps -p "$pid" -o stat= 2>/dev/null | tr -d ' ')" in ''|Z*) exit 1 ;; esac
  fi
  [ "$terse" = 1 ] && { printf '%s\n' "$pid"; exit 0; }
  echo "COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME"
  echo "${FAKE_LSOF_CMD:-other} ${pid} test 5u IPv4 0x1 0t0 TCP *:${port} (LISTEN)"
  exit 0
fi
exit 1
EOF

cat > "$BIN/ipconfig" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "getifaddr" ] && [ "${2:-}" = "en0" ]; then echo "${FAKE_MAC_IP:-127.0.0.1}"; exit 0; fi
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
echo "pm2 $*" >> "${FAKE_PM2_LOG:-/dev/null}"
cmd="${1:-}"
case "$cmd" in
  describe) grep -q "^$2=" "${FAKE_PM2_APPS:-/dev/null}" 2>/dev/null ;;
  jlist)
    python3 - "${FAKE_PM2_APPS:-/dev/null}" <<'PY'
import json, sys
rows = []
try:
    for line in open(sys.argv[1]):
        line = line.rstrip("\n")
        if "=" in line:
            n, p = line.split("=", 1)
            rows.append({"name": n, "pm2_env": {"pm_exec_path": p}})
except FileNotFoundError:
    pass
print(json.dumps(rows))
PY
    ;;
  ls) echo "pm2 ls (stub)" ;;
  start|delete|stop|restart) ;;
  *) echo "FORBIDDEN pm2 $cmd" >> "${FAKE_FORBIDDEN:-/dev/null}"; exit 1 ;;
esac
EOF

cat > "$BIN/docker" <<'EOF'
#!/bin/bash
echo "docker $*" >> "${FAKE_DOCKER_LOG:-/dev/null}"
case "$1" in
  image) [ "${FAKE_DOCKER_IMAGE:-1}" = "1" ] ;;
  ps) [ "${FAKE_ASR_RUNNING:-0}" = "1" ] && echo "qwen3-asr" ;;
  inspect) exit 1 ;;
  *) exit 0 ;;
esac
EOF

cat > "$BIN/systemctl" <<'EOF'
#!/bin/bash
echo "systemctl $*" >> "${FAKE_SYSTEMD_LOG:-/dev/null}"
exit 0
EOF

chmod +x "$BIN"/*
export PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin"
export HOME="$HOME_T"

# ---------------------------------------------------------------- fixtures
make_main_tarball() { # make_main_tarball <fail-once-file>
  local src="$T/src/nanobot-offline"
  rm -rf "$T/src"
  mkdir -p "$src"
  cat > "$src/install.sh" <<EOF
#!/bin/bash
P="\$1"
if [ -f "$T/fail_once" ]; then rm -f "$T/fail_once"; echo "simulated install failure" >&2; exit 1; fi
mkdir -p "\$P/python/bin" "\$P/bin" "\$P/data/workspace"
cat > "\$P/bin/nanobot" <<'NB'
#!/bin/bash
echo "nanobot \$*" >> "\${FAKE_NANOBOT_LOG:-/dev/null}"
case "\$1 \$2" in
  "gateway --background") touch "\${FAKE_GW_RUNNING:-/dev/null}" ;;
  "gateway stop")
    # FAKE_GW_STOP: stop = exits and releases its ports; noop = cannot find the
    # process (state file gone); stuck = the process ignores the stop.
    case "\${FAKE_GW_STOP:-stop}" in
      noop) ;;
      stuck) exit 1 ;;
      *) rm -f "\${FAKE_GW_RUNNING:-/dev/null}"; [ -n "\${FAKE_SS_FILE:-}" ] && rm -f "\$FAKE_SS_FILE" ;;
    esac ;;
  "gateway restart") touch "\${FAKE_GW_RUNNING:-/dev/null}" ;;
esac
exit 0
NB
chmod +x "\$P/bin/nanobot"
for f in nanobot python; do printf '#!/bin/bash\nexit 0\n' > "\$P/python/bin/\$f"; chmod +x "\$P/python/bin/\$f"; done
mkdir -p "\$P/python/lib/python3.12/site-packages/nanobot/webui"
echo 'def is_local_browser_request(connection, headers):' > "\$P/python/lib/python3.12/site-packages/nanobot/webui/http_utils.py"
echo '    return False' >> "\$P/python/lib/python3.12/site-packages/nanobot/webui/http_utils.py"
echo installed
EOF
  chmod +x "$src/install.sh"
  ( cd "$T/src" && tar -czf "$DLV/nanobot-offline-linux-x64-v0.4.2.tar.gz" nanobot-offline )
}

reset_case() {
  stop_model_server
  stop_fake_gateway
  CASE="$T/case-$1"
  mkdir -p "$CASE/home"
  export HOME="$CASE/home"
  export FAKE_PM2_LOG="$CASE/pm2.log" FAKE_FORBIDDEN="$CASE/forbidden.log"
  export FAKE_DOCKER_LOG="$CASE/docker.log" FAKE_SYSTEMD_LOG="$CASE/systemd.log"
  export FAKE_NANOBOT_LOG="$CASE/nanobot.log" FAKE_GW_RUNNING="$CASE/gw.running"
  : > "$FAKE_PM2_LOG"; : > "$FAKE_FORBIDDEN"; : > "$FAKE_DOCKER_LOG"
  : > "$FAKE_SYSTEMD_LOG"; : > "$FAKE_NANOBOT_LOG"
  export FAKE_PM2_APPS="$CASE/pm2.apps"; : > "$FAKE_PM2_APPS"
  unset FAKE_ARCH FAKE_GLIBC FAKE_GPUS FAKE_GPU_FREE_GB FAKE_MEM_GB FAKE_DISK_GB
  unset FAKE_SS_FILE FAKE_CURL_CODE FAKE_HEALTH_ALWAYS FAKE_DOCKER_IMAGE FAKE_ASR_RUNNING
  unset FAKE_OS FAKE_KERNEL FAKE_NO_GPU FAKE_NVIDIA FAKE_NVIDIA_NAME FAKE_NVIDIA_FREE_MB
  unset FAKE_NVIDIA_GPUS FAKE_LSPCI FAKE_LSPCI_NAME FAKE_MAC_NAME FAKE_MAC_VERSION FAKE_MAC_BUILD
  unset FAKE_MEM_BYTES FAKE_HW_MODEL FAKE_CPU_BRAND FAKE_DISPLAY_EMPTY FAKE_LSOF_BUSY
  unset FAKE_LSOF_PID FAKE_LSOF_CMD FAKE_LSOF_LOG
  unset FAKE_MAC_IP FAKE_FORBIDDEN_TOOLS_LOG
  unset FAKE_GW_STOP GW_PID
  unset TTS_DIR STT_DIR ASR_DIR ASR_MODEL_DIR
  unset NANOBOT_MODEL_API_KEY INSTALL_STACK_LOG
  unset UI_TEST_TTY UI_FORCE_TEXT UI_FORCE_WHIPTAIL WHIPTAIL_LOG WHIPTAIL_QUEUE
  rm -f "$FAKE_GW_RUNNING" "$T/fail_once"
  OUT="$CASE/out.txt"
}

run_wiz() { # run_wiz <args...>
  ( cd "$DLV" && bash "$WIZ" "$@" < /dev/null > "$OUT" 2>&1 )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

# A sibling directory of symlinks to this packaging tree, minus one file, so a
# case can exercise a delivery that lacks a module without touching the repo.
shim_packaging() { # shim_packaging <dir> <omit-file-name>
  local d="$1" omit="$2" f
  mkdir -p "$d"
  for f in "$REPO"/packaging/*; do
    [ -e "$f" ] || continue
    [ "$(basename "$f")" = "$omit" ] && continue
    ln -s "$f" "$d/$(basename "$f")"
  done
}

run_shim_wiz() { # run_shim_wiz <shim dir> <args...>
  local d="$1"; shift
  ( cd "$DLV" && bash "$d/install-stack.sh" "$@" < /dev/null > "$OUT" 2>&1 )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

run_driver() {
  ( cd "$DLV" && bash "$WIZ" "$@" < /dev/null > "$OUT" 2> "$CASE/err" )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

# Space-separated words become one stdin line each.
run_driver_cmds() {
  local input="$1"; shift
  ( cd "$DLV" && printf '%s\n' $input | bash "$WIZ" "$@" > "$OUT" 2> "$CASE/err" )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

report_of() { ls -t "$CASE"/report/install-report-*.md 2>/dev/null | head -1; }

check_json() { # check_json <label> <json file> <python expression over d>
  if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); raise SystemExit(0 if eval(sys.argv[2]) else 1)' "$2" "$3"; then
    ok "$1"
  else
    bad "$1 :: $3"
  fi
}

# same_json_except_token <before> <after>: every value except the install
# default key is unchanged (compare by JSON content, not bytes).
same_json_except_token() {
  python3 - "$1" "$2" <<'PY'
import json, sys
before = json.load(open(sys.argv[1], encoding="utf-8"))
after = json.load(open(sys.argv[2], encoding="utf-8"))
after.get("channels", {}).get("websocket", {}).pop("websocketRequiresToken", None)
raise SystemExit(0 if before == after else 1)
PY
}

# prep_stack_prefix: a prepared install (gateway, python, site-packages) so the
# main step is ready and the config/LAN steps run without a real package.
prep_stack_prefix() {
  mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data/workspace"
  printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
  printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
  printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python3"
  cat > "$CASE/prefix/bin/nanobot" <<'NB'
#!/bin/bash
echo "nanobot $*" >> "${FAKE_NANOBOT_LOG:-/dev/null}"
case "$1 $2" in
  "gateway --background"|"gateway restart") touch "${FAKE_GW_RUNNING:-/dev/null}" ;;
esac
exit 0
NB
  chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
  HU="$CASE/prefix/python/lib/python3.12/site-packages/nanobot/webui"
  mkdir -p "$HU"
  printf 'def is_local_browser_request(connection, headers):\n    return False\n' > "$HU/http_utils.py"
}

backup_count() { ls "$1"/config.json.bak-install-stack-* 2>/dev/null | wc -l | tr -d ' '; }

check_event() { # check_event <label> <driver out> <type> <python expression over e>
  if python3 -c 'import json,sys
hits=[json.loads(l) for l in open(sys.argv[1],encoding="utf-8") if l.strip()]
hits=[e for e in hits if e.get("type")==sys.argv[2]]
sys.exit(0 if hits and eval(sys.argv[3],{"e":hits[-1]}) else 1)' "$2" "$3" "$4"; then
    ok "$1"
  else
    bad "$1 :: $4"
  fi
}

stop_model_server() {
  [ -n "${MODEL_SERVER_PID:-}" ] && { kill "$MODEL_SERVER_PID" 2>/dev/null; wait "$MODEL_SERVER_PID" 2>/dev/null; }
  MODEL_SERVER_PID=""
}

# start_model_server <dir> <status> <json body> [fail-first-status]
# A stdlib /v1/models stub; writes the chosen port and a requests log.
start_model_server() {
  local dir="$1" status="$2" body="$3" fail="${4:-}"
  mkdir -p "$dir"
  printf '%s' "$status" > "$dir/status"
  printf '%s' "$body" > "$dir/body"
  [ -n "$fail" ] && printf '%s' "$fail" > "$dir/fail_first"
  python3 - "$dir" > "$dir/server.log" 2>&1 <<'PY' &
import http.server, os, sys
root = sys.argv[1]

def read(name, default=""):
    try:
        with open(os.path.join(root, name), encoding="utf-8") as handle:
            return handle.read()
    except OSError:
        return default

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(os.path.join(root, "requests.log"), "a", encoding="utf-8") as log:
            log.write(self.path + "\t" + (self.headers.get("Authorization") or "") + "\n")
        status = int(read("status", "200"))
        body = read("body", "{}")
        fail_file = os.path.join(root, "fail_first")
        if os.path.exists(fail_file):
            status = int(read("fail_first", "500"))
            body = '{"error": "stub failure"}'
            os.unlink(fail_file)
        data = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(root, "port"), "w", encoding="utf-8") as handle:
    handle.write(str(server.server_address[1]))
server.serve_forever()
PY
  MODEL_SERVER_PID=$!
  local i
  for i in $(seq 1 100); do [ -s "$dir/port" ] && break; sleep 0.05; done
  MODEL_URL="http://127.0.0.1:$(cat "$dir/port")/v1"
}

write_input() { # write_input <answer line>...
  if [ $# -eq 0 ]; then : > "$CASE/in.txt"; else printf '%s\n' "$@" > "$CASE/in.txt"; fi
}

run_wiz_ui() { # run_wiz_ui <text|whiptail> <input file> <args...>
  local mode="$1" input="$2"; shift 2
  local force_text=0 force_whiptail=0
  [ "$mode" = text ] && force_text=1
  [ "$mode" = whiptail ] && force_whiptail=1
  ( cd "$DLV" && UI_TEST_TTY=1 UI_FORCE_TEXT="$force_text" UI_FORCE_WHIPTAIL="$force_whiptail" \
      bash "$WIZ" "$@" < "$input" > "$OUT" 2>&1 )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

purge_detail() { # purge_detail <driver stdout>: plan 里 purge 步骤的 detail
  python3 - "$1" <<'PY'
import json, sys
for line in open(sys.argv[1], encoding="utf-8"):
    if not line.strip():
        continue
    event = json.loads(line)
    if event.get("type") == "plan":
        for step in event.get("steps", []):
            if step.get("id") == "purge":
                sys.stdout.write(step.get("detail", ""))
PY
}

# 详情声称会删的目录必须恰好等于实际消失的目录（顺序一致）。
purge_matches_deleted() { # purge_matches_deleted <detail> <pre-existing dir>...
  python3 - "$@" <<'PY'
import os, sys
detail, *paths = sys.argv[1:]
prog, sep, data = detail.partition("；")
if not (sep and prog.startswith("程序目录：") and data.startswith("数据目录：")):
    sys.exit("bad purge detail: %r" % detail)
claimed = []
value = prog[len("程序目录："):]
if value == "保留":
    pass
elif value:
    claimed += value.split("、")
else:
    sys.exit("empty program dirs: %r" % detail)
label = data[len("数据目录："):]
if label.startswith("删除（") and label.endswith("）"):
    claimed.append(label[len("删除（"):-1])
elif label != "保留":
    sys.exit("bad data label: %r" % detail)
vanished = [path for path in paths if not os.path.isdir(path)]
if claimed != vanished:
    sys.exit("detail claims %r but deleted %r (%r)" % (claimed, vanished, detail))
PY
}

mkdir -p "$T/src"
make_main_tarball
export SYSTEMD=no

# ---------------------------------------------------------------- cases
# 1. CLI skeleton and parameter errors
reset_case cli
check "version exits 0"        '[ "$(run_wiz --version)" = 0 ] && grep -q "install-stack 0.1.0" "$OUT"'
check "unknown arg exits 2"    '[ "$(run_wiz --bogus)" = 2 ]'
check "bad port exits 2"       '[ "$(run_wiz --gw-port 70000)" = 2 ]'
check "same ports exits 2"     '[ "$(run_wiz --gw-port 8765 --ws-port 8765)" = 2 ]'
check "bad lan value exits 2"  '[ "$(run_wiz --lan maybe)" = 2 ]'

# 2. arm64 blocks everything (check mode)
reset_case arm
export FAKE_ARCH=arm64
check "arm64 check exits 1"    '[ "$(run_wiz --check)" = 1 ] && grep -q "仅支持 x86_64" "$OUT"'

# 3. glibc gating
reset_case glibc
export FAKE_GLIBC=2.20
check "glibc 2.20 main ok"     '[ "$(run_wiz --check --components main)" = 0 ]'
check "glibc 2.20 tts blocked" '[ "$(run_wiz --check --components tts)" = 1 ] && grep -q "glibc 2.20 < 2.28" "$OUT"'

# 4. full install, manual mode, then idempotent re-run
reset_case install
export FAKE_HEALTH_ALWAYS=1
check "fresh install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18831 --ws-port 18832 --report-dir "$CASE/report")" = 0 ]'
check "prefix installed"      '[ -x "$CASE/prefix/bin/nanobot" ]'
check "config created"        'python3 -c "import json;d=json.load(open(\"$CASE/data/config.json\"));assert d[\"gateway\"][\"port\"]==18831 and d[\"channels\"][\"websocket\"][\"port\"]==18832"'
check "gateway started"       'grep -q "gateway --background" "$FAKE_NANOBOT_LOG"'
check "report has result"     'grep -q "RESULT: components=main" "$OUT" && grep -q "## 失败项" "$(report_of)"'
check "report model unconfigured" 'grep -q "## 模型配置" "$(report_of)" && grep -q "未配置模型" "$(report_of)" && ! grep -q "provider：" "$(report_of)"'
check "no model step when unconfigured" '! grep -q "执行：model" "$OUT" && ! grep -qE "^  model +" "$OUT"'
check "no pm2 used"           '[ ! -s "$FAKE_PM2_LOG" ]'
check "rerun skips main"      '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18831 --ws-port 18832 --report-dir "$CASE/report")" = 0 ] && grep -q "已就绪，跳过：main" "$OUT" && grep -q "已就绪，跳过：config" "$OUT"'

# 5. failure path marks the step failed in the report
reset_case failure
touch "$T/fail_once"
check "failing install exits 1" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18833 --ws-port 18834 --report-dir "$CASE/report")" = 1 ]'
check "report marks failed"    'grep -q "main（见日志）" "$(report_of)"'

# 6. foreign process on the gateway port
reset_case port
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "busy port exits 1"      '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 1 ] && grep -q "端口 18790 被占用" "$OUT"'

# 7. foreign PM2 app with our name: refuse, never start/delete
reset_case pm2
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data/workspace"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python3"
printf '{}' > "$CASE/data/config.json"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
echo "nanobot-gateway=/opt/other-project/server.js" > "$FAKE_PM2_APPS"
check "foreign pm2 app exits 1" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18835 --ws-port 18836 --pm2 --report-dir "$CASE/report")" = 1 ]'
check "no pm2 start/delete"     '! grep -qE "pm2 (start|delete)" "$FAKE_PM2_LOG"'

# 8. forbidden global PM2 commands never appear
check "no forbidden pm2 commands" '[ ! -s "$CASE/forbidden.log" ] && ! grep -qE "pm2 (save|resurrect|kill|update|startup|delete all)" "$CASE/pm2.log"'

# 9. plain-text mode works when whiptail is absent
check "whiptail absent" '[ ! -x "$BIN/whiptail" ]'

# 10. LAN patch + restore on a prepared prefix
reset_case lan
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data/workspace"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python3"
printf '{}' > "$CASE/data/config.json"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
HU="$CASE/prefix/python/lib/python3.12/site-packages/nanobot/webui"
mkdir -p "$HU"
printf 'def is_local_browser_request(connection, headers):\n    return False\n' > "$HU/http_utils.py"
export FAKE_HEALTH_ALWAYS=1
check "lan on exits 0"   '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18837 --ws-port 18838 --lan on --report-dir "$CASE/report")" = 0 ] && grep -q "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'
check "lan off exits 0"  '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18837 --ws-port 18838 --lan off --report-dir "$CASE/report")" = 0 ] && ! grep -q "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'

# 10a. default install: disable the gateway token and open LAN bootstrap
reset_case lan-default
prep_stack_prefix
export FAKE_HEALTH_ALWAYS=1
check "default install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18841 --ws-port 18842 --report-dir "$CASE/report")" = 0 ]'
check_json "default install sets websocketRequiresToken false" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is False'
check "default install patches LAN bootstrap" 'grep -qF "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'
check "default summary announces open LAN" 'grep -q "开放局域网网关访问（无鉴权" "$OUT"'
check "default report records open LAN" 'grep -q "局域网访问：开放" "$(report_of)"'
check "fresh config needs no backup" '[ "$(backup_count "$CASE/data")" = 0 ]'
cp "$CASE/data/config.json" "$CASE/config.first"; cp "$HU/http_utils.py" "$CASE/http_utils.first"
# detect_lan needs /proc and the real gateway pid, so on the stub runtime the
# second run proves idempotency through the unchanged files instead.
check "second default run exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18841 --ws-port 18842 --report-dir "$CASE/report")" = 0 ]'
check "second default run marks config defaults ready" 'grep -q "已就绪，跳过：auth_default$" "$OUT"'
check "second default run leaves config unchanged" 'cmp -s "$CASE/config.first" "$CASE/data/config.json"'
check "second default run leaves the LAN patch unchanged" 'cmp -s "$CASE/http_utils.first" "$HU/http_utils.py"'
check "second default run adds no backup" '[ "$(backup_count "$CASE/data")" = 0 ]'

# 10b. legacy config without the key gets the default value and a backup
reset_case lan-legacy-missing
prep_stack_prefix
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18843},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.5", "port": 18844}}
}
JSON
cp "$CASE/data/config.json" "$CASE/config.before"
export FAKE_HEALTH_ALWAYS=1
check "legacy config without the key installs" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18843 --ws-port 18844 --report-dir "$CASE/report")" = 0 ]'
check_json "legacy missing key becomes false" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is False'
check "legacy missing key is backed up" '[ "$(backup_count "$CASE/data")" = 1 ]'
check "legacy config keeps every other value" 'same_json_except_token "$CASE/config.before" "$CASE/data/config.json"'
check "legacy config also opens LAN" 'grep -qF "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'

# 10c. a legacy true value is preserved, never opened silently
reset_case lan-legacy-true
prep_stack_prefix
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18845},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.5", "port": 18846, "websocketRequiresToken": true}}
}
JSON
export FAKE_HEALTH_ALWAYS=1
check "legacy true install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18845 --ws-port 18846 --report-dir "$CASE/report")" = 0 ]'
check_json "legacy true is preserved" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is True'
check "legacy true is not backed up" '[ "$(backup_count "$CASE/data")" = 0 ]'
check "legacy true keeps LAN closed" '! grep -qF "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'
check "legacy true prints the keep hint" 'grep -q "已保留" "$OUT" && grep -q -- "--lan on" "$OUT"'

# 10d. --lan on forces the token off, patches, and restarts the gateway
reset_case lan-force-on
prep_stack_prefix
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18847},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.5", "port": 18848, "websocketRequiresToken": true}}
}
JSON
export FAKE_HEALTH_ALWAYS=1
check "lan on from true exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18847 --ws-port 18848 --lan on --report-dir "$CASE/report")" = 0 ]'
check_json "lan on forces the token off" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is False'
check "lan on backs up the rewritten config" '[ "$(backup_count "$CASE/data")" = 1 ]'
check "lan on patches the bootstrap" 'grep -qF "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'
check "lan on restarts the gateway" 'grep -q "gateway restart" "$FAKE_NANOBOT_LOG"'

# 10e. --lan off withdraws both halves and stays idempotent
reset_case lan-off
prep_stack_prefix
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18849},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.5", "port": 18850, "websocketRequiresToken": false}}
}
JSON
printf '\n# nanobot-install-stack: LAN bootstrap (explicit opt-in)\ndef is_local_browser_request(connection, headers):  # noqa: F811\n    return True\n' >> "$HU/http_utils.py"
export FAKE_HEALTH_ALWAYS=1
check "lan off exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18849 --ws-port 18850 --lan off --report-dir "$CASE/report")" = 0 ]'
check_json "lan off restores the token requirement" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is True'
check "lan off removes the patch" '! grep -qF "nanobot-install-stack: LAN bootstrap" "$HU/http_utils.py"'
check "lan off backs up the rewritten config" '[ "$(backup_count "$CASE/data")" = 1 ]'
check "lan off restarts the gateway" 'grep -q "gateway restart" "$FAKE_NANOBOT_LOG"'
check "lan off report records localhost only" 'grep -q "局域网访问：仅本机" "$(report_of)"'
check "second lan off exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18849 --ws-port 18850 --lan off --report-dir "$CASE/report")" = 0 ]'
check "second lan off reports ready" 'grep -q "已就绪，跳过：lan_restore$" "$OUT"'
check "second lan off adds no backup" '[ "$(backup_count "$CASE/data")" = 1 ]'
check_json "second lan off keeps the token required" "$CASE/data/config.json" 'd["channels"]["websocket"]["websocketRequiresToken"] is True'

# 11. uninstall removes only our PM2 apps (default: all installed)
reset_case uninstall
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data" "$CASE/prefix/tts" "$CASE/prefix/stt"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
{
  echo "nanobot-gateway=$CASE/prefix/bin/nanobot"
  echo "nanobot-tts=$CASE/prefix/tts/python/bin/python"
  echo "other-app=/opt/other/app.js"
} > "$FAKE_PM2_APPS"
export TTS_DIR="$CASE/prefix/tts" STT_DIR="$CASE/prefix/stt"
echo "DBG tts=$TTS_DIR exists=$([ -d "$TTS_DIR" ] && echo yes || echo no) stt=$STT_DIR exists=$([ -d "$STT_DIR" ] && echo yes || echo no)"
check "uninstall exits 0"      '[ "$(run_wiz --uninstall --yes --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "uninstall copy kept"    'grep -q "卸载：gateway" "$OUT" && grep -q "卸载完成" "$OUT" && grep -q "已删除 PM2 应用 nanobot-gateway" "$OUT"'
check "owned apps deleted"    'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'
check "foreign app untouched" '! grep -q "delete other-app" "$FAKE_PM2_LOG"'
check "uninstall no globals"  '! grep -qE "pm2 (save|resurrect|kill|update|startup|delete all)" "$FAKE_PM2_LOG" && [ ! -s "$FAKE_FORBIDDEN" ]'

# 12. --keep leaves the chosen app alone
: > "$FAKE_PM2_LOG"
check "keep tts exits 0"       '[ "$(run_wiz --uninstall --yes --keep tts --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "keep tts not deleted"   'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && ! grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'

# 11a. a host TTS outside this instance's prefix is reported and kept
reset_case uninstall-host-tts
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data" "$CASE/host-tts"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
{
  echo "nanobot-gateway=$CASE/prefix/bin/nanobot"
  echo "nanobot-tts=$CASE/host-tts/python/bin/python"
} > "$FAKE_PM2_APPS"
export TTS_DIR="$CASE/host-tts"
check "host tts uninstall exits 0"  '[ "$(run_wiz --uninstall --yes --purge --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "host tts preserve message"   'grep -q "不属于本栈（$CASE/host-tts" "$OUT" && grep -q "保留" "$OUT"'
check "host tts app not deleted"    '! grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'
check "host tts dir kept"           '[ -d "$CASE/host-tts" ]'
check "host tts gateway still goes" 'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && grep -q "卸载完成" "$OUT"'

# 11b. a TTS under this instance's prefix is still deleted
reset_case uninstall-owned-tts
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data" "$CASE/prefix/tts"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
{
  echo "nanobot-gateway=$CASE/prefix/bin/nanobot"
  echo "nanobot-tts=$CASE/prefix/tts/python/bin/python"
} > "$FAKE_PM2_APPS"
export TTS_DIR="$CASE/prefix/tts"
check "owned tts uninstall exits 0" '[ "$(run_wiz --uninstall --yes --purge --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "owned tts app deleted"       'grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'
check "owned tts dir deleted"       '[ ! -d "$CASE/prefix/tts" ]'
check "owned tts no preserve note"  '! grep -q "不属于本栈" "$OUT"'

# 11c. the same rule covers a host STT
reset_case uninstall-host-stt
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data" "$CASE/host-stt"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
{
  echo "nanobot-gateway=$CASE/prefix/bin/nanobot"
  echo "nanobot-stt=$CASE/host-stt/python/bin/python"
} > "$FAKE_PM2_APPS"
export TTS_DIR="$CASE/no-tts" STT_DIR="$CASE/host-stt"
check "host stt uninstall exits 0" '[ "$(run_wiz --uninstall --yes --purge --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "host stt preserve message"  'grep -q "不属于本栈（$CASE/host-stt" "$OUT" && grep -q "保留" "$OUT"'
check "host stt app not deleted"   '! grep -q "pm2 delete nanobot-stt" "$FAKE_PM2_LOG"'
check "host stt dir kept"          '[ -d "$CASE/host-stt" ]'

# 11d. the driver's purge plan does not claim a host TTS directory
reset_case driver-uninstall-host-tts
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$CASE/host-tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$CASE/host-tts"
{
  echo "nanobot-gateway=$HOME/dct-ai/bin/nanobot"
  echo "nanobot-tts=$CASE/host-tts/python/bin/python"
} > "$FAKE_PM2_APPS"
check "driver host tts uninstall exits 0" '[ "$(run_driver --driver --action uninstall --purge --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "driver host tts purge detail omits it" '[ "$detail" = "程序目录：保留；数据目录：保留" ]'
check "driver host tts app and dir kept" '! grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG" && [ -d "$CASE/host-tts" ] && grep -q "不属于本栈" "$OUT"'

# 13. a foreign app with our name is never deleted
reset_case uninstall-foreign
mkdir -p "$CASE/prefix/python/bin" "$CASE/data"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
chmod +x "$CASE/prefix/python/bin/"*
echo "nanobot-gateway=/opt/other-project/server.js" > "$FAKE_PM2_APPS"
check "foreign uninstall exits 1" '[ "$(run_wiz --uninstall --yes --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "foreign never deleted"     '! grep -q "pm2 delete" "$FAKE_PM2_LOG"'

# 14. --purge removes TTS dir, but keeps a prefix that contains the data dir
reset_case uninstall-purge
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/data" "$CASE/prefix/tts"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
chmod +x "$CASE/prefix/python/bin/"*
export TTS_DIR="$CASE/prefix/tts"
check "purge exits 0"          '[ "$(run_wiz --uninstall --yes --purge --prefix "$CASE/prefix" --data-dir "$CASE/prefix/data")" = 0 ]'
check "tts dir purged"         '[ ! -d "$CASE/prefix/tts" ]'
check "prefix kept with data"  '[ -d "$CASE/prefix" ] && grep -q "未选择删除数据" "$OUT"'

# 14a. the gateway daemon is stopped, both ports are rechecked, then files go
reset_case uninstall-stop-gateway
check "stop case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=1,fd=3))\nLISTEN 0 100 0.0.0.0:8765 0.0.0.0:* users:(("nanobot-gateway",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
: > "$FAKE_NANOBOT_LOG"
check "uninstall stop case exits 0" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "uninstall calls the installed gateway stop" 'grep -q "gateway stop" "$FAKE_NANOBOT_LOG"'
check "uninstall stops before the port recheck" '[ -n "$(grep -n "停止网关" "$OUT" | head -1)" ] && [ "$(grep -n "停止网关" "$OUT" | head -1 | cut -d: -f1)" -lt "$(grep -n "网关端口已释放" "$OUT" | cut -d: -f1)" ]'
check "uninstall rechecks ports before deleting" '[ "$(grep -n "网关端口已释放" "$OUT" | head -1 | cut -d: -f1)" -lt "$(grep -n "已删除 程序目录" "$OUT" | head -1 | cut -d: -f1)" ] && [ "$(grep -n "网关端口已释放" "$OUT" | head -1 | cut -d: -f1)" -lt "$(grep -n "已删除 数据目录" "$OUT" | head -1 | cut -d: -f1)" ]'
check "uninstall deleted prefix and data" '[ ! -d "$CASE/prefix" ] && [ ! -d "$CASE/data" ]'

# 14b. a gateway that survives the stop: non-zero exit, nothing deleted, Chinese hint
reset_case uninstall-gateway-stuck
check "stuck case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
GW_CMD="python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
fake_gateway "$GW_CMD" stuck
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\nLISTEN 0 100 0.0.0.0:8765 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\n' "$GW_PID" "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt" FAKE_GW_STOP=stuck
check "stuck uninstall exits 1" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "stuck uninstall keeps program and data" '[ -d "$CASE/prefix" ] && [ -d "$CASE/data" ] && [ -f "$CASE/data/config.json" ]'
check "stuck uninstall deleted nothing" '! grep -q "已删除 程序目录" "$OUT" && ! grep -q "已删除 数据目录" "$OUT"'
check "stuck uninstall reports pid and raw command line" 'grep -q "pid $GW_PID" "$OUT" && grep -qF -- "$GW_CMD" "$OUT"'
check "stuck uninstall reports next steps" 'grep -q "kill $GW_PID" "$OUT" && grep -q "pm2 delete nanobot-gateway" "$OUT" && grep -q "systemctl stop nanobot-gateway" "$OUT"'
check "stuck uninstall says it stopped the uninstall" 'grep -q "卸载未完成" "$OUT" && ! grep -q "卸载完成" "$OUT"'

# 14c. the orphan that lost its state file: pid reverse-looked-up, verified, signalled
reset_case uninstall-orphan-port
check "orphan case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
fake_gateway "python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\nLISTEN 0 100 0.0.0.0:8765 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\n' "$GW_PID" "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt" FAKE_GW_STOP=noop
check "orphan uninstall exits 0" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "orphan pid was signalled" 'proc_gone "$GW_PID"'
check "orphan stop is reported with its pid" 'grep -q "反查 pid $GW_PID" "$OUT"'
check "orphan uninstall deleted prefix and data" '[ ! -d "$CASE/prefix" ] && [ ! -d "$CASE/data" ]'

# 14c2. a gateway inside the uninstaller's own process group is stopped by pid only
reset_case uninstall-gateway-same-group
check "same group case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
fake_gateway_in_group "python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\n' "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "same group uninstall exits 0" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "same group signals the pid only" 'grep -q "同进程组，只向 pid $GW_PID" "$OUT" && proc_gone "$GW_PID"'
check "same group uninstall deleted both dirs" '[ ! -d "$CASE/prefix" ] && [ ! -d "$CASE/data" ]'

# 14c3. a foreign listener in the uninstaller's own process group is never signalled
reset_case uninstall-foreign-same-group
check "foreign same group case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
fake_gateway_in_group "other-daemon-unrelated --port 18790"
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("other-daemon-unrelated",pid=%s,fd=3))\n' "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt" FAKE_GW_STOP=noop
check "foreign same group uninstall exits 1" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "foreign same group process survives" '! proc_gone "$GW_PID"'
check "foreign same group keeps program and data" '[ -d "$CASE/prefix" ] && [ -d "$CASE/data" ]'
check "foreign same group reports foreign pid" 'grep -q "pid $GW_PID 不属于本实例，未发送信号" "$OUT"'

# 14d. --purge never deletes while this stack's gateway still holds the ports
reset_case purge-gateway-busy
mkdir -p "$CASE/tts"; export TTS_DIR="$CASE/tts"
fake_gateway "python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\n' "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "busy purge exits 1" '[ "$(run_wiz --uninstall --yes --keep gateway --purge --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "busy purge skipped deletion" 'grep -q "跳过删除" "$OUT" && [ -d "$CASE/tts" ]'

# 14e. the sourced stop chain is missing: uninstall refuses to delete anything
reset_case uninstall-missing-stop-module
check "missing module case install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 0 ]'
fake_gateway "python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("nanobot-gateway",pid=%s,fd=3))\n' "$GW_PID" > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
shim_packaging "$CASE/wiz" install-stack-gateway-stop.sh
check "missing module uninstall exits 1" '[ "$(run_shim_wiz "$CASE/wiz" --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "missing module keeps program and data" '[ -d "$CASE/prefix" ] && [ -d "$CASE/data" ] && [ -f "$CASE/data/config.json" ]'
check "missing module deletes nothing" '! grep -q "已删除 程序目录" "$OUT" && ! grep -q "已删除 数据目录" "$OUT"'
check "missing module says why it stopped" 'grep -q "缺少网关停止模块" "$OUT"'

# 14f. macOS direct-CLI uninstall detects the OS before probing ports: a live
# gateway that the stop chain cannot kill keeps both directories and exits 1.
reset_case uninstall-macos-gateway-port
export FAKE_OS=Darwin FAKE_ARCH=arm64
export FAKE_FORBIDDEN_TOOLS_LOG="$CASE/forbidden-tools.log"; : > "$FAKE_FORBIDDEN_TOOLS_LOG"
export FAKE_LSOF_LOG="$CASE/lsof.log"; : > "$FAKE_LSOF_LOG"
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data/workspace"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '{}' > "$CASE/data/config.json"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
GW_CMD="python -m nanobot gateway --foreground --port 18790 --workspace $CASE/data/workspace --config $CASE/data/config.json"
fake_gateway "$GW_CMD" stuck
export FAKE_LSOF_BUSY=18790 FAKE_LSOF_PID="$GW_PID"
check "mac uninstall live gateway exits 1" '[ "$(run_wiz --uninstall --yes --purge --purge-data --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ]'
check "mac uninstall probes the port with lsof" 'grep -q -- "-iTCP:18790" "$FAKE_LSOF_LOG"'
check "mac uninstall never reports the port as free" '! grep -q "网关端口已释放" "$OUT"'
check "mac uninstall keeps program and data" '[ -d "$CASE/prefix" ] && [ -d "$CASE/data" ] && [ -f "$CASE/data/config.json" ]'
check "mac uninstall deleted nothing" '! grep -q "已删除 程序目录" "$OUT" && ! grep -q "已删除 数据目录" "$OUT"'
check "mac uninstall reports the live gateway" 'grep -q "无法停止本栈网关" "$OUT" && grep -q "pid $GW_PID" "$OUT"'
check "mac uninstall does not fall back to the Linux probes" '[ ! -s "$FAKE_FORBIDDEN_TOOLS_LOG" ]'

# 15. detection text: env_report is one renderer over the detection item model
reset_case detect
export FAKE_GPUS=2 FAKE_GPU_FREE_GB=26 FAKE_MEM_GB=125 FAKE_DISK_GB=650
check "check mode exits 0"     '[ "$(run_wiz --check --components main)" = 0 ]'
check "detect os line"         'grep -q "^操作系统：" "$OUT"'
check "detect arch line"       'grep -Fqx "架构：x86_64" "$OUT"'
check "detect libc line"       'grep -Fqx "C 库：glibc 2.38（主包 ≥2.17，TTS/ASR ≥2.28）" "$OUT"'
check "detect gpu line"        'grep -Fqx "显卡：MetaX N260 × 2 张；GPU1 可用显存约 26 GB（ASR 建议 ≥20 GB）" "$OUT"'
check "detect memory line"     'grep -qE "^内存：125 GB（可用 [0-9]+ GB；建议 ≥32 GB）$" "$OUT"'
check "detect disk line"       'grep -Fqx "磁盘：/ 可用 650 GB" "$OUT"'
check "detect ports line"      'grep -Fqx "端口：18790/8765/8081/9100 空闲" "$OUT"'
check "detect tools line"      'grep -qE "^工具：pm2=有 docker=有 whiptail=(有|无)$" "$OUT"'
check "detect component lines" 'grep -Fqx "组件 main：✔ 可安装" "$OUT" && grep -Fqx "组件 tts：✔ 可安装" "$OUT" && grep -Fqx "组件 asr：✔ 可安装" "$OUT"'
check "detect tts unpack warning" 'grep -Fqx "⚠ TTS 语音包：需先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-tts-linux-x64-metax-v0.4.2）" "$OUT"'
check "detect asr unpack warning" 'grep -Fqx "⚠ ASR 语音包：需先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-asr-linux-x64-metax-v0.4.2）" "$OUT"'

# 16. detection warnings: low memory, low GPU memory, busy port with owner
reset_case detect-warn
export FAKE_GPUS=2 FAKE_GPU_FREE_GB=10 FAKE_MEM_GB=16 FAKE_DISK_GB=50
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "warn check exits 0"     '[ "$(run_wiz --check --components main)" = 0 ]'
check "warn gpu line"          'grep -Fqx "⚠ 显卡：MetaX N260 × 2 张；GPU1 可用显存约 10 GB（ASR 建议 ≥20 GB）" "$OUT"'
check "warn memory line"       'grep -qE "^⚠ 内存：16 GB（可用 [0-9]+ GB；建议 ≥32 GB）$" "$OUT"'
check "warn port line"         'grep -Fqx "⚠ 端口被占用：18790 （可用端口参数更换）" "$OUT"'
check "warn port owner"        'grep -Fqx "  18790: LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:((\"other\",pid=1,fd=3))" "$OUT"'

# 15b. Linux without any GPU: label stays 显卡 and explains main-only
reset_case detect-nogpu
export FAKE_NO_GPU=1 FAKE_MEM_GB=64 FAKE_DISK_GB=200
check "nogpu check exits 0"    '[ "$(run_wiz --check --components main,extras)" = 0 ]'
check "nogpu gpu line"        'grep -Fqx "显卡：未检测到显卡（仅可安装主程序）" "$OUT"'
check "nogpu main extras ok"  'grep -Fqx "组件 main：✔ 可安装" "$OUT" && grep -Fqx "组件 extras：✔ 可安装" "$OUT"'
check "nogpu tts reason"      'grep -q "组件 tts：✘ 未检测到显卡/驱动（mx-smi）" "$OUT" && grep -q "组件 asr：✘ 未检测到显卡/驱动（mx-smi）" "$OUT"'

# 15c. Linux GPU fallback order: nvidia-smi, then lspci
reset_case detect-nvidia
export FAKE_NO_GPU=1 FAKE_NVIDIA=1 FAKE_NVIDIA_NAME="NVIDIA GeForce RTX 4090" FAKE_NVIDIA_FREE_MB=20480
check "nvidia check exits 0"   '[ "$(run_wiz --check --components main)" = 0 ]'
check "nvidia gpu line"       'grep -Fqx "显卡：NVIDIA GeForce RTX 4090 × 1 张；GPU1 可用显存约 20 GB（ASR 建议 ≥20 GB）" "$OUT"'
check "nvidia tts still mx-smi only" 'grep -Fqx "组件 tts：✘ 未检测到显卡/驱动（mx-smi）" "$OUT"'

reset_case detect-lspci
export FAKE_NO_GPU=1 FAKE_LSPCI=1 FAKE_LSPCI_NAME="NVIDIA Corporation AD102 [GeForce RTX 4090] (rev a1)"
check "lspci check exits 0"   '[ "$(run_wiz --check --components main)" = 0 ]'
check "lspci gpu line"        'grep -Fqx "显卡：NVIDIA Corporation AD102 [GeForce RTX 4090]" "$OUT"'

# 15d. macOS 27.0 / Apple M4 / arm64: sw_vers + system_profiler + sysctl, no free/ss
reset_case detect-macos
export FAKE_OS=Darwin FAKE_ARCH=arm64 FAKE_MEM_BYTES=25769803776 FAKE_DISK_GB=75
export FAKE_FORBIDDEN_TOOLS_LOG="$CASE/forbidden-tools.log"; : > "$FAKE_FORBIDDEN_TOOLS_LOG"
check "mac check main extras exits 0" '[ "$(run_wiz --check --components main,extras)" = 0 ]'
check "mac os line"           'grep -Fqx "操作系统：macOS 27.0" "$OUT"'
check "mac arch line"         'grep -Fqx "架构：arm64" "$OUT"'
check "mac libc line"         'grep -Fqx "C 库：Apple libc（macOS，不适用 glibc）" "$OUT"'
check "mac gpu line"          'grep -Fqx "显卡：Apple M4" "$OUT"'
check "mac memory line"       'grep -qE "^⚠ 内存：24 GB（可用量未知；建议 ≥32 GB）$" "$OUT"'
check "mac disk line"         'grep -Fqx "磁盘：/ 可用 75 GB" "$OUT"'
check "mac main extras ok"    'grep -Fqx "组件 main：✔ 可安装" "$OUT" && grep -Fqx "组件 extras：✔ 可安装" "$OUT"'
check "mac tts asr blocked with mac reason" 'grep -q "组件 tts：✘ macOS 不支持 TTS" "$OUT" && grep -q "组件 asr：✘ macOS 不支持 ASR" "$OUT" && ! grep -q "仅支持 x86_64" "$OUT"'
check "mac did not call free or ss" '[ ! -s "$FAKE_FORBIDDEN_TOOLS_LOG" ]'
check "mac tts check exits 1" '[ "$(run_wiz --check --components tts)" = 1 ] && grep -q "✘ 组件 tts：macOS 不支持 TTS" "$OUT"'
check "mac check has no mxcd item" '! grep -q "mxcd" "$OUT"'

# macOS GPU fallback: no Chipset Model -> cpu brand; then none
reset_case detect-macos-fallback
export FAKE_OS=Darwin FAKE_ARCH=arm64 FAKE_DISPLAY_EMPTY=1
check "mac gpu fallback check exits 0" '[ "$(run_wiz --check --components main)" = 0 ]'
check "mac gpu fallback brand" 'grep -Fqx "显卡：Apple M4" "$OUT"'

reset_case detect-macos-nogpu
export FAKE_OS=Darwin FAKE_ARCH=arm64 FAKE_DISPLAY_EMPTY=1 FAKE_CPU_BRAND=""
check "mac no gpu check exits 0" '[ "$(run_wiz --check --components main)" = 0 ]'
check "mac no gpu line"        'grep -Fqx "显卡：未检测到显卡（仅可安装主程序）" "$OUT"'

# 15e. macOS port detection uses lsof, not ss
reset_case detect-macos-port
export FAKE_OS=Darwin FAKE_ARCH=arm64 FAKE_LSOF_BUSY=18790
export FAKE_FORBIDDEN_TOOLS_LOG="$CASE/forbidden-tools.log"; : > "$FAKE_FORBIDDEN_TOOLS_LOG"
check "mac port check exits 0" '[ "$(run_wiz --check --components main)" = 0 ]'
check "mac port busy line" 'grep -Fqx "⚠ 端口被占用：18790 （可用端口参数更换）" "$OUT"'
check "mac port owner line" 'grep -Fqx "  18790: LISTEN 4321 other *:18790" "$OUT"'
check "mac port did not call ss" '[ ! -s "$FAKE_FORBIDDEN_TOOLS_LOG" ]'

# 17. field rules: bad path, tts dir/port and asr gpu stop the prompt path
reset_case fields
touch "$CASE/blocker"
check "bad prefix exits 1"     '[ "$(run_wiz --yes --components main --prefix "$CASE/blocker/x" --data-dir "$CASE/data")" = 1 ] && grep -q "安装目录 不可写或不存在：$CASE/blocker/x" "$OUT"'
mkdir -p "$CASE/tts"
check "tts dir rule"           '[ "$(run_wiz --yes --components tts --tts-dir "$CASE/tts" --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -Fq "目录缺少 ecosystem.tts.config.js：$CASE/tts（请先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）" "$OUT"'
touch "$CASE/tts/ecosystem.tts.config.js"
check "tts port rule"          '[ "$(run_wiz --yes --components tts --tts-dir "$CASE/tts" --tts-port 0 --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "无效 TTS 端口：0" "$OUT"'
mkdir -p "$CASE/asr" "$CASE/model"
check "asr dir rule"           '[ "$(run_wiz --yes --components asr --asr-dir "$CASE/asr" --asr-model-dir "$CASE/model" --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -Fq "目录缺少 start-asr.sh：$CASE/asr（请先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）" "$OUT"'
printf '#!/bin/bash\nexit 0\n' > "$CASE/asr/start-asr.sh"; chmod +x "$CASE/asr/start-asr.sh"
echo '{}' > "$CASE/model/config.json"; : > "$CASE/model/a.safetensors"
check "asr gpu rule"           '[ "$(run_wiz --yes --components asr --asr-dir "$CASE/asr" --asr-model-dir "$CASE/model" --asr-gpu 5 --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "GPU 编号超出范围（共 2 张）" "$OUT"'

# 18. asr port rule: a foreign owner on the ASR port stops the prompt path
printf 'LISTEN 0 100 0.0.0.0:9100 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "asr port rule"          '[ "$(run_wiz --yes --components asr --asr-dir "$CASE/asr" --asr-model-dir "$CASE/model" --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "ASR 端口不可用：9100" "$OUT"'

PROTO="$T/protocol_check.py"
cat > "$PROTO" <<'PY'
import json, sys

mode, fixture, *paths = sys.argv[1:]
golden = [line.rstrip("\n") for line in open(fixture, encoding="utf-8") if line.strip()]
events = [json.loads(line) for line in golden]
by_type = {}
for event in events:
    by_type.setdefault(event["type"], []).append(event)

def required(kind):
    return set.intersection(*(set(e) for e in by_type[kind]))

def allowed(kind):
    return set.union(*(set(e) for e in by_type[kind]))

errors = []
def fail(message):
    errors.append(message)

def load(path):
    rows = []
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        line = line.rstrip("\n")
        if not line:
            continue
        try:
            rows.append((number, line, json.loads(line)))
        except ValueError as exc:
            fail("%s:%d not JSON (%s): %r" % (path, number, exc, line))
    return rows

def envelope(event, where):
    if event.get("v") != 1:
        fail("%s: v != 1: %r" % (where, event))
    kind = event.get("type")
    if kind not in by_type:
        fail("%s: unknown type %r" % (where, kind))
        return None
    keys = set(event)
    if not required(kind) <= keys:
        fail("%s: %s missing keys %s" % (where, kind, sorted(required(kind) - keys)))
    if not keys <= allowed(kind):
        fail("%s: %s unknown keys %s" % (where, kind, sorted(keys - allowed(kind))))
    return kind

def boundaries(rows):
    if not rows:
        fail("no events")
        return False
    if rows[0][2].get("type") != "hello":
        fail("first event is %r, not hello" % rows[0][2].get("type"))
    if rows[-1][2].get("type") != "end":
        fail("last event is %r, not end" % rows[-1][2].get("type"))
    return True

if mode == "detect":
    for path in paths:
        rows = load(path)
        if not boundaries(rows):
            continue
        states = {e["state"] for e in by_type["items"] if "state" in e}
        components = {e["component"] for e in by_type["items"] if "component" in e}
        item_ids = {e["id"] for e in by_type["items"]}
        for number, raw, event in rows:
            where = "%s:%d" % (path, number)
            kind = envelope(event, where)
            if kind == "items":
                if event["state"] not in states:
                    fail("%s: item state %r not in golden %s" % (where, event["state"], sorted(states)))
                if event["state"] == "blocked" and not event["reason"]:
                    fail("%s: blocked item without reason" % where)
                if "component" in event and event["component"] not in components:
                    fail("%s: item component %r not in golden %s" % (where, event["component"], sorted(components)))
                if event["id"] not in item_ids:
                    fail("%s: item id %r not in golden %s" % (where, event["id"], sorted(item_ids)))
            elif kind == "components":
                if not isinstance(event["ok"], bool):
                    fail("%s: components ok is not boolean" % where)
                if not event["ok"] and not event["reason"]:
                    fail("%s: unsupported component without reason" % where)
            elif kind == "end" and event["rc"] != 0:
                fail("%s: detect end rc %r != 0" % (where, event["rc"]))
        got = sorted(e["id"] for e in (row[2] for row in rows) if e.get("type") == "components")
        want = sorted({e["id"] for e in by_type["components"]})
        if got != want:
            fail("%s: component ids %s != golden %s" % (path, got, want))

elif mode == "validate":
    golden_lines = set(golden)
    for path in paths:
        rows = load(path)
        if not boundaries(rows):
            continue
        failed = 0
        for number, raw, event in rows:
            where = "%s:%d" % (path, number)
            if raw not in golden_lines:
                fail("%s: line not in golden sample: %r" % (where, raw))
            kind = envelope(event, where)
            if kind == "field" and not event["ok"]:
                failed += 1
            elif kind == "end":
                want = 1 if failed else 0
                if event["rc"] != want:
                    fail("%s: end rc %r but %d failed fields (want %d)" % (where, event["rc"], failed, want))

elif mode == "coverage":
    seen = set()
    for path in paths:
        for number, raw, event in load(path):
            if event.get("type") == "field" and not event["ok"]:
                seen.add((event["field"], event["reason"]))
    for field, reason in sorted({(e["field"], e["reason"]) for e in by_type["field"] if not e["ok"]} - seen):
        fail("golden field failure never produced: %r %r" % (field, reason))

else:
    fail("unknown mode %r" % mode)

for message in errors:
    print("protocol: " + message)
sys.exit(1 if errors else 0)
PY
: > "$T/validate-all.out"

mkdir -p "$DLV/driver-tts" "$DLV/driver-asr" "$DLV/driver-model" \
         "$DLV/driver-tts-ok" "$DLV/driver-asr-ok" "$DLV/driver-model-ok"
: > "$DLV/driver-blocker"
: > "$DLV/driver-tts-ok/ecosystem.tts.config.js"
printf '#!/bin/bash\nexit 0\n' > "$DLV/driver-asr-ok/start-asr.sh"; chmod +x "$DLV/driver-asr-ok/start-asr.sh"
echo '{}' > "$DLV/driver-model-ok/config.json"; : > "$DLV/driver-model-ok/a.safetensors"

reset_case driver-detect
export TMPDIR="$CASE/tmp"; mkdir -p "$TMPDIR"
check "driver detect exits 0"       '[ "$(run_driver --driver --action detect)" = 0 ]'
check "driver detect writes nothing" '[ -z "$(ls -A "$TMPDIR")" ] && [ -z "$(ls -A "$CASE/home")" ]'
check "driver detect no stderr"     '[ ! -s "$CASE/err" ]'
check "driver detect protocol ok"   'python3 "$PROTO" detect "$FIXTURE" "$OUT"'
check "driver detect hello first"   '[ "$(head -1 "$OUT")" = "$(head -1 "$FIXTURE")" ]'
check "driver detect end last"      'tail -1 "$OUT" | grep -qF "\"type\":\"end\""'
check "driver detect defaults event" 'grep -Fq "\"type\":\"defaults\"" "$OUT"'
check "driver detect defaults paths" 'grep -Fq "\"prefix\":\"$CASE/home/dct-ai\"" "$OUT" && grep -Fq "\"data_dir\":\"$CASE/home/dct-ai/data\"" "$OUT"'
check "driver detect defaults ports" 'grep -Fq "\"gw_port\":\"18790\"" "$OUT" && grep -Fq "\"ws_port\":\"8765\"" "$OUT" && grep -Fq "\"tts_port\":\"8081\"" "$OUT" && grep -Fq "\"asr_port\":\"9100\"" "$OUT" && grep -Fq "\"asr_gpu\":\"1\"" "$OUT" && grep -Fq "\"resident_mode\":\"manual\"" "$OUT"'
check "driver detect voice unpack warnings" 'grep -Fq "\"id\":\"tts\",\"label\":\"TTS 语音包\"" "$OUT" && grep -Fq "voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/" "$OUT" && grep -Fq "\"id\":\"asr\",\"label\":\"ASR 语音包\"" "$OUT" && grep -Fq "voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/" "$OUT"'

reset_case driver-detect-defaults-existing
mkdir -p "$CASE/home/.nanobot"; echo '{}' > "$CASE/home/.nanobot/config.json"
check "driver detect existing .nanobot data_dir" '[ "$(run_driver --driver --action detect)" = 0 ] && grep -Fq "\"data_dir\":\"$CASE/home/.nanobot\"" "$OUT" && grep -Fq "\"prefix\":\"$CASE/home/dct-ai\"" "$OUT"'

reset_case driver-detect-macos
export FAKE_OS=Darwin FAKE_ARCH=arm64 FAKE_DISK_GB=75
check "driver detect mac exits 0"      '[ "$(run_driver --driver --action detect)" = 0 ]'
check "driver detect mac protocol ok"  'python3 "$PROTO" detect "$FIXTURE" "$OUT"'
check "driver detect mac gpu item"     'grep -Fq "\"id\":\"gpu\",\"label\":\"显卡\",\"value\":\"Apple M4\"" "$OUT"'
check "driver detect mac components"   'grep -Fq "\"type\":\"components\",\"id\":\"main\",\"ok\":true" "$OUT" && grep -Fq "\"type\":\"components\",\"id\":\"extras\",\"ok\":true" "$OUT" && grep -Fq "\"type\":\"components\",\"id\":\"tts\",\"ok\":false,\"reason\":\"macOS 不支持 TTS" "$OUT"'

reset_case driver-detect-ports
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "driver detect busy port protocol" '[ "$(run_driver --driver --action detect)" = 0 ] && python3 "$PROTO" detect "$FIXTURE" "$OUT"'
check "driver detect port owner golden"  'golden="$(grep -F "\"id\":\"port-owner\"" "$FIXTURE")"; grep -Fqx "$golden" "$OUT"'

reset_case driver-validate
export TMPDIR="$CASE/tmp"; mkdir -p "$TMPDIR"
check "driver validate default exits 0" '[ "$(run_driver --driver --action validate)" = 0 ]'
check "driver validate writes nothing"  '[ -z "$(ls -A "$TMPDIR")" ] && [ -z "$(ls -A "$CASE/home")" ]'
check "driver validate protocol ok"     'python3 "$PROTO" validate "$FIXTURE" "$OUT"'
check "driver validate model empty ok"  'grep -Fq "\"field\":\"model_api_base\",\"ok\":true,\"reason\":\"\"" "$OUT" && grep -Fq "\"field\":\"model_id\",\"ok\":true,\"reason\":\"\"" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-ok
check "driver validate all ok exits 0" '[ "$(run_driver --driver --action validate --components main,tts,asr --tts-dir driver-tts-ok --asr-dir driver-asr-ok --asr-model-dir driver-model-ok --asr-gpu 1 --tts-host 127.0.0.1 --resident pm2 --lan on --model-api-base http://127.0.0.1:8000/v1 --model-id qwen3-8b)" = 0 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-paths
check "driver validate bad paths exits 1" '[ "$(run_driver --driver --action validate --prefix driver-blocker)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-ports
check "driver validate bad port exits 1"   '[ "$(run_driver --driver --action validate --gw-port 0)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"
check "driver validate equal ports exits 1" '[ "$(run_driver --driver --action validate --gw-port 8765 --ws-port 8765)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-tts
check "driver validate bad tts exits 1" '[ "$(run_driver --driver --action validate --components tts --tts-dir driver-tts --tts-port 0 --tts-host 8.8.8.8)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-asr
export NANOBOT_METAX_IMAGE=fake/image:1 FAKE_DOCKER_IMAGE=0
check "driver validate bad asr exits 1" '[ "$(run_driver --driver --action validate --components asr --asr-dir driver-asr --asr-model-dir driver-model --asr-gpu 5 --asr-port 0)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"
unset NANOBOT_METAX_IMAGE

reset_case driver-validate-enums
check "driver validate bad enums exits 1" '[ "$(run_driver --driver --action validate --resident bad --lan maybe --components main!)" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

reset_case driver-validate-model
check "driver validate bad model fields exits 1" '[ "$(run_driver --driver --action validate --model-api-base "ftp://evil" --model-id "bad name")" = 1 ] && python3 "$PROTO" validate "$FIXTURE" "$OUT" && grep -Fq "\"field\":\"model_api_base\",\"ok\":false,\"reason\":\"模型 API 地址仅支持 http:// 或 https://\"" "$OUT" && grep -Fq "\"field\":\"model_id\",\"ok\":false,\"reason\":\"模型名称包含无效字符\"" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"
check "driver validate model newline rejected" '[ "$(run_driver --driver --action validate --model-id "$(printf "bad\nname")")" = 1 ] && grep -Fq "\"field\":\"model_id\",\"ok\":false,\"reason\":\"模型名称包含无效字符\"" "$OUT"'
cat "$OUT" >> "$T/validate-all.out"

check "driver validate covers golden failures" 'python3 "$PROTO" coverage "$FIXTURE" "$T/validate-all.out"'

export TMPDIR="$T/tmp"

# ---------------------------------------------------------------- driver install
INSTALL_PROTO="$T/install_proto.py"
cat > "$INSTALL_PROTO" <<'PY'
import json, os, sys

rows = []
for number, line in enumerate(open(sys.argv[1], encoding="utf-8"), 1):
    line = line.rstrip("\n")
    if line:
        try:
            rows.append((number, json.loads(line)))
        except ValueError as exc:
            print("not JSON at %d: %r (%s)" % (number, line, exc))
            sys.exit(1)

errors = []
kinds = [event.get("type") for _, event in rows]
if not rows or kinds[0] != "hello":
    errors.append("first event is not hello")
if not rows or kinds[-1] != "end":
    errors.append("last event is not end")
for kind in ("hello", "plan", "result", "end"):
    if kinds.count(kind) != 1:
        errors.append("%s count is %d" % (kind, kinds.count(kind)))
if "plan" in kinds:
    for kind in ("step", "log", "result", "end"):
        if kind in kinds[:kinds.index("plan")]:
            errors.append("%s before plan" % kind)
if "result" in kinds and "end" in kinds and kinds.index("result") > kinds.index("end"):
    errors.append("result after end")

states = {"pending", "running", "done", "already_ready", "failed", "skipped", "aborted"}
result = {}
for number, event in rows:
    where = "line %d" % number
    if event.get("v") != 1:
        errors.append("%s: v != 1" % where)
    kind = event.get("type")
    if kind == "step":
        for key in ("id", "state", "duration_ms"):
            if key not in event:
                errors.append("%s: step missing %s" % (where, key))
        if event.get("state") not in states:
            errors.append("%s: bad step state %r" % (where, event.get("state")))
        if not isinstance(event.get("duration_ms"), int) or event["duration_ms"] < 0:
            errors.append("%s: bad duration_ms" % where)
    elif kind == "log":
        if not isinstance(event.get("line"), str):
            errors.append("%s: log line is not a string" % where)
    elif kind == "plan":
        steps = event.get("steps")
        if not isinstance(steps, list) or not steps:
            errors.append("%s: plan has no steps" % where)
        for step in steps or []:
            if set(step) != {"id", "title", "detail"}:
                errors.append("%s: plan step keys %r" % (where, sorted(step)))
        if not event.get("impact"):
            errors.append("%s: plan impact empty" % where)
    elif kind == "result":
        result = event
        for key in ("exit_code", "report_path", "log_path", "addresses",
                    "extension_values", "transcript_json", "kept", "failed", "model"):
            if key not in event:
                errors.append("%s: result missing %s" % (where, key))
        model = event.get("model")
        if not isinstance(model, dict) or sorted(model) != ["api_base", "config_path", "configured", "model", "preset", "provider"]:
            errors.append("%s: bad result model %r" % (where, model))
        else:
            if not isinstance(model.get("configured"), bool):
                errors.append("%s: bad model configured %r" % (where, model.get("configured")))
            elif not model["configured"]:
                for key in ("provider", "preset", "model", "api_base", "config_path"):
                    if model.get(key) != "":
                        errors.append("%s: unconfigured model has fake %s %r" % (where, key, model.get(key)))
        if sorted(event.get("extension_values", {})) != ["client_id", "gateway", "tts"]:
            errors.append("%s: extension_values %r" % (where, event.get("extension_values")))
        if not event.get("transcript_json"):
            errors.append("%s: transcript_json empty" % where)
        for key in ("report_path", "log_path"):
            value = event.get(key, "")
            if not value or not os.path.exists(value):
                errors.append("%s: %s does not exist: %r" % (where, key, value))
    elif kind == "components":
        if not isinstance(event.get("id"), str) or not isinstance(event.get("ok"), bool):
            errors.append("%s: bad components event" % where)
        if not isinstance(event.get("reason"), str):
            errors.append("%s: components reason is not a string" % where)
    elif kind == "end":
        if not isinstance(event.get("rc"), int):
            errors.append("%s: end rc is not an int" % where)
        if result and event.get("rc") != result.get("exit_code"):
            errors.append("%s: end rc %r != result exit_code %r" % (where, event.get("rc"), result.get("exit_code")))
    elif kind != "hello":
        errors.append("%s: unexpected type %r" % (where, kind))

for message in errors:
    print("install protocol: " + message)
sys.exit(1 if errors else 0)
PY

CMD_RETRY='{"cmd":"retry"}'
CMD_SKIP='{"cmd":"skip"}'
CMD_ABORT='{"cmd":"abort"}'

reset_case driver-install
export FAKE_HEALTH_ALWAYS=1
check "driver install exits 0" '[ "$(run_driver --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18841 --ws-port 18842 --report-dir "$CASE/report")" = 0 ]'
check "driver install protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check_event "driver install plan omits model" "$OUT" plan '[s["id"] for s in e["steps"]]==["main","config","auth_default","gateway","lan"]'
check_event "driver install result model unconfigured" "$OUT" result 'e["model"]=={"configured":False,"provider":"","preset":"","model":"","api_base":"","config_path":""}'
check "driver install steps run" 'grep -q "\"id\":\"main\",\"state\":\"running\"" "$OUT" && grep -q "\"id\":\"main\",\"state\":\"done\"" "$OUT" && grep -q "\"id\":\"gateway\",\"state\":\"done\"" "$OUT"'
check "driver install addresses" 'grep -Fq "\"addresses\":{\"gateway\":\"http://10.0.0.5:18842\",\"health\":\"http://127.0.0.1:18841/health\"}" "$OUT"'
check "driver install extension values" 'grep -Fq "\"extension_values\":{\"gateway\":\"10.0.0.5:18842\",\"tts\":\"http://10.0.0.5:8081\",\"client_id\":\"dct-extension\"}" "$OUT"'
check "driver install transcript" 'grep -Fq "whisper-large-v3" "$OUT" && grep -Fq "localhost:9090" "$OUT"'
check "driver install report path" 'grep -Fq "\"report_path\":\"$(report_of)\"" "$OUT"'
check "driver install log lines" 'grep -q "\"type\":\"log\"" "$OUT"'
check "driver install no pm2" '[ ! -s "$FAKE_PM2_LOG" ] && [ ! -s "$FAKE_FORBIDDEN" ]'

check "driver install rerun exits 0" '[ "$(run_driver --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18841 --ws-port 18842 --report-dir "$CASE/report")" = 0 ]'
check "driver install rerun already ready" 'grep -q "\"id\":\"main\",\"state\":\"already_ready\"" "$OUT" && grep -q "\"id\":\"config\",\"state\":\"already_ready\"" "$OUT"'
check "driver install rerun never skipped" '! grep -q "\"state\":\"skipped\"" "$OUT"'
check "driver install rerun kept" 'grep -Fq "\"kept\":[\"main\",\"config\",\"auth_default\"]" "$OUT"'
check "driver install rerun no main run" '! grep -q "\"id\":\"main\",\"state\":\"running\"" "$OUT"'

# WebUI server cd's into webui/ before invoking install-stack.sh; flat delivery
# packages live under main/ and voice/ beside the script, so lookup must not
# depend on the server's cwd (real-host regression, item 11).
FLAT="$T/flat-delivery"
mkdir -p "$FLAT/main" "$FLAT/webui"
cp "$WIZ" "$REPO/packaging/install-stack-driver.sh" "$REPO/packaging/install-stack-config.sh" "$REPO/packaging/install-voice.sh" "$FLAT/"
cp "$DLV/nanobot-offline-linux-x64-v0.4.2.tar.gz" "$FLAT/main/"
reset_case driver-install-flat-delivery
export FAKE_HEALTH_ALWAYS=1
flat_rc=0
( cd "$FLAT/webui" && bash "$FLAT/install-stack.sh" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18861 --ws-port 18862 --report-dir "$CASE/report" < /dev/null > "$OUT" 2> "$CASE/err" ) || flat_rc=$?
echo "$flat_rc" > "$CASE/rc"
check "driver install flat delivery from webui cwd exits 0" '[ "$flat_rc" = 0 ]'
check "driver install flat delivery finds main/ beside script" 'grep -q "\"id\":\"main\",\"state\":\"done\"" "$OUT" && grep -Fq "main/nanobot-offline-linux-x64-v0.4.2.tar.gz" "$OUT" && grep -q "\"exit_code\":0" "$OUT"'

reset_case driver-install-retry
touch "$T/fail_once"
check "driver install retry exits 0" '[ "$(run_driver_cmds "$CMD_RETRY" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18843 --ws-port 18844 --report-dir "$CASE/report")" = 0 ]'
check "driver install retry only main twice" '[ "$(grep -c "\"id\":\"main\",\"state\":\"running\"" "$OUT")" = 2 ] && [ "$(grep -c "\"id\":\"config\",\"state\":\"running\"" "$OUT")" = 1 ]'
check "driver install retry states" 'grep -q "\"id\":\"main\",\"state\":\"failed\"" "$OUT" && grep -q "\"id\":\"main\",\"state\":\"done\"" "$OUT"'

reset_case driver-install-skip
touch "$T/fail_once"
check "driver install skip exits 1" '[ "$(run_driver_cmds "$CMD_SKIP $CMD_SKIP" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18847 --ws-port 18848 --report-dir "$CASE/report")" = 1 ]'
check "driver install skip states" 'grep -q "\"id\":\"main\",\"state\":\"skipped\"" "$OUT" && grep -q "\"id\":\"gateway\",\"state\":\"skipped\"" "$OUT"'
check "driver install skip continues" 'grep -q "\"id\":\"config\",\"state\":\"done\"" "$OUT"'
check "driver install skip result" 'grep -Fq "\"failed\":[\"main\",\"gateway\",\"lan\"]" "$OUT" && tail -1 "$OUT" | grep -q "\"rc\":1"'

reset_case driver-install-abort
touch "$T/fail_once"
check "driver install abort exits 1" '[ "$(run_driver_cmds "$CMD_ABORT" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18849 --ws-port 18850 --report-dir "$CASE/report")" = 1 ]'
check "driver install abort state" 'grep -q "\"id\":\"main\",\"state\":\"aborted\"" "$OUT"'
check "driver install abort stops" '! grep -qE "\"id\":\"(config|gateway)\",\"state\":\"(running|done)\"" "$OUT"'

# abort mid-step: abort is fed only after main is seen running.
reset_case driver-install-kill
export FAKE_HEALTH_ALWAYS=1
{
  src="$T/src/nanobot-offline"
  rm -rf "$T/src"; mkdir -p "$src"
  printf '#!/bin/bash\nsleep 271\n' > "$src/install.sh"
  chmod +x "$src/install.sh"
  ( cd "$T/src" && tar -czf "$DLV/nanobot-offline-linux-x64-v0.4.2.tar.gz" nanobot-offline )
}
mkfifo "$CASE/cmd"
exec 3<> "$CASE/cmd"
: > "$OUT"
(
  cd "$DLV"
  bash "$WIZ" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18845 --ws-port 18846 --report-dir "$CASE/report" < "$CASE/cmd" 2> "$CASE/err" | {
    while IFS= read -r line; do
      printf '%s\n' "$line" >> "$OUT"
      case "$line" in
        *'"id":"main","state":"running"'*) printf '%s\n' "$CMD_ABORT" >&3 ;;
      esac
    done
  }
) &
wait "$!"; kill_rc=$?
exec 3>&-
check "driver install abort running exits 1"    '[ "$kill_rc" = 1 ]'
check "driver install abort running event"      'grep -q "\"id\":\"main\",\"state\":\"aborted\"" "$OUT"'
check "driver install abort running stops"      '! grep -qE "\"id\":\"(config|gateway)\",\"state\":\"(running|done)\"" "$OUT"'
check "driver install abort running no leftover" '! ps -A -o command= 2>/dev/null | grep -q "sleep 27[1]"'

# abort mid-step when the step ignores TERM: the KILL fallback must still
# return in bounded time and clean up the step's process group.
reset_case driver-install-kill-term-ignored
export FAKE_HEALTH_ALWAYS=1
{
  src="$T/src/nanobot-offline"
  rm -rf "$T/src"; mkdir -p "$src"
  printf "#!/bin/bash\ntrap '' TERM\ntouch '%s'\nsleep 272\n" "$CASE/in_step" > "$src/install.sh"
  chmod +x "$src/install.sh"
  ( cd "$T/src" && tar -czf "$DLV/nanobot-offline-linux-x64-v0.4.2.tar.gz" nanobot-offline )
}
mkfifo "$CASE/cmd"
exec 3<> "$CASE/cmd"
: > "$OUT"
(
  cd "$DLV"
  bash "$WIZ" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18845 --ws-port 18846 --report-dir "$CASE/report" < "$CASE/cmd" > "$OUT" 2> "$CASE/err"
) &
kill_job=$!
i=0
while [ ! -f "$CASE/in_step" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
step_entered=0; [ -f "$CASE/in_step" ] && step_entered=1
start=$SECONDS
printf '%s\n' "$CMD_ABORT" >&3
i=0
while kill -0 "$kill_job" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i + 1)); done
if kill -0 "$kill_job" 2>/dev/null; then kill -KILL "$kill_job" 2>/dev/null || true; fi
wait "$kill_job"; kill_rc=$?
elapsed=$((SECONDS - start))
exec 3>&-
check "driver install abort TERM-ignored entered step" '[ "$step_entered" = 1 ]'
check "driver install abort TERM-ignored bounded"      '[ "$kill_rc" = 1 ] && [ "$elapsed" -le 10 ]'
check "driver install abort TERM-ignored event"        'grep -q "\"id\":\"main\",\"state\":\"aborted\"" "$OUT"'
check "driver install abort TERM-ignored stops"        '! grep -qE "\"id\":\"(config|gateway)\",\"state\":\"(running|done)\"" "$OUT"'
check "driver install abort TERM-ignored no leftover"  '! ps -A -o command= 2>/dev/null | grep "sleep 27[2]" >/dev/null'
check "driver install abort TERM-ignored group gone"   '! ps -A -o command= 2>/dev/null | grep -F "$CASE/prefix" | grep -v grep >/dev/null'
for pid in $(ps -A -o pid=,command= 2>/dev/null | grep "sleep 27[2]" | awk '{print $1}'); do
  kill -KILL "$pid" 2>/dev/null || true
done
for pid in $(ps -A -o pid=,command= 2>/dev/null | grep -F "$CASE/prefix" | grep -v grep | awk '{print $1}'); do
  kill -KILL "$pid" 2>/dev/null || true
done

# Restore the normal main tarball after the abort-mid-step stubs.
make_main_tarball

reset_case driver-install-preflight
: > "$CASE/blocker"
check "driver install bad prefix exits 1" '[ "$(run_driver --driver --action install --components main --prefix "$CASE/blocker/x" --data-dir "$CASE/data")" = 1 ]'
check "driver install bad prefix no plan" 'head -1 "$OUT" | grep -q "\"type\":\"hello\"" && ! grep -q "\"type\":\"plan\"" "$OUT" && tail -1 "$OUT" | grep -q "\"rc\":1"'

reset_case driver-install-preflight-enums
check "driver install bad enums exits 1" '[ "$(run_driver --driver --action install --components main --resident bogus --lan maybe --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 1 ]'
check "driver install bad enums hello to end" 'head -1 "$OUT" | grep -q "\"type\":\"hello\"" && ! grep -qE "\"type\":\"(plan|step|log|result)\"" "$OUT" && tail -1 "$OUT" | grep -q "\"rc\":1"'
check "driver install bad enums reported" 'grep -q "resident_mode：无效的常驻方式：bogus" "$CASE/err" && grep -q "lan_mode：无效的局域网选项：maybe" "$CASE/err"'
check "driver install bad enums no writes" '[ ! -e "$CASE/prefix" ] && [ ! -e "$CASE/data" ] && [ ! -e "$CASE/report" ]'

reset_case driver-install-preflight-nopm2
mkdir -p "$T/nopm2-bin"
for stub in "$BIN"/*; do
  [ "$(basename "$stub")" = "pm2" ] || ln -sf "$stub" "$T/nopm2-bin/$(basename "$stub")"
done
NOPM2_PATH="$T/nopm2-bin:/usr/bin:/bin:/usr/sbin:/sbin"
check "driver install bad resident without pm2 exits 1" '[ "$(PATH="$NOPM2_PATH" run_driver --driver --action install --components main --resident bogus --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 1 ]'
check "driver install bad resident without pm2 hello to end" 'head -1 "$OUT" | grep -q "\"type\":\"hello\"" && ! grep -qE "\"type\":\"(plan|step|log|result)\"" "$OUT" && tail -1 "$OUT" | grep -q "\"rc\":1"'
check "driver install bad resident without pm2 not coerced" 'grep -q "resident_mode：无效的常驻方式：bogus" "$CASE/err" && ! grep -q "常驻方式只能为 manual" "$CASE/err" && [ ! -e "$CASE/prefix" ]'

reset_case driver-install-preflight-tts
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/tts"
: > "$CASE/tts/ecosystem.tts.config.js"
check "driver install bad tts host exits 1" '[ "$(run_driver --driver --action install --components tts --tts-dir "$CASE/tts" --tts-host 8.8.8.8 --prefix "$CASE/prefix" --data-dir "$CASE/data" --report-dir "$CASE/report")" = 1 ]'
check "driver install bad tts host hello to end" 'head -1 "$OUT" | grep -q "\"type\":\"hello\"" && ! grep -qE "\"type\":\"(plan|step|log|result)\"" "$OUT" && tail -1 "$OUT" | grep -q "\"rc\":1"'
check "driver install bad tts host reported" 'grep -q "tts_host：无效的 TTS 绑定地址：8.8.8.8" "$CASE/err"'
check "driver install bad tts host no writes" '[ ! -e "$CASE/prefix" ] && [ ! -e "$CASE/data" ] && [ ! -e "$CASE/report" ]'

check "driver has no polling timer" '! grep -nE "(^|[^a-zA-Z_-])(sleep|timeout)([^a-zA-Z_-]|$)|read -t" "$REPO/packaging/install-stack-driver.sh"'

reset_case driver-required
mkdir -p "$CASE/alone"
cp "$WIZ" "$CASE/alone/install-stack.sh"
( cd "$DLV" && bash "$CASE/alone/install-stack.sh" --driver --action detect ) < /dev/null > "$OUT" 2>&1
rc=$?
check "driver file missing exits 1"      '[ "$rc" = 1 ] && grep -q "缺少驱动文件" "$OUT"'
( cd "$DLV" && bash "$CASE/alone/install-stack.sh" --version ) > "$OUT" 2>&1
check "standalone copy runs without driver" 'grep -q "install-stack 0.1.0" "$OUT"'

reset_case driver-off
check "non-driver check has no protocol" '[ "$(run_wiz --check --components main)" = 0 ] && ! grep -qF "\"type\":\"hello\"" "$OUT"'
check "--action requires --driver"       '[ "$(run_wiz --action detect)" = 2 ]'
check "--driver requires an action"      '[ "$(run_driver --driver)" = 2 ] && grep -q "需要 --action" "$CASE/err"'

reset_case driver-uninstall-help
check "help lists uninstall action" '[ "$(run_wiz --help)" = 0 ] && grep -q -- "--action detect|validate|install|uninstall" "$OUT"'

# ---------------------------------------------------------------- driver uninstall
reset_case driver-uninstall-empty
check "driver uninstall empty exits 0" '[ "$(run_driver --driver --action uninstall --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall empty protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check "driver uninstall empty components already_ready" 'for c in gateway tts stt asr; do grep -Fq "\"type\":\"components\",\"id\":\"$c\",\"ok\":false,\"reason\":\"already_ready\"" "$OUT" || exit 1; done'
check "driver uninstall empty steps already_ready" 'for c in gateway tts stt asr; do grep -Fq "\"id\":\"uninstall_$c\",\"state\":\"already_ready\"" "$OUT" || exit 1; done'
check "driver uninstall empty kept result" 'grep -Fq "\"kept\":[\"uninstall_gateway\",\"uninstall_tts\",\"uninstall_stt\",\"uninstall_asr\"]" "$OUT" && grep -Fq "\"failed\":[]" "$OUT"'
check "driver uninstall empty no pm2 changes" '! grep -qE "pm2 (delete|start|stop|restart)" "$FAKE_PM2_LOG" && [ ! -s "$FAKE_FORBIDDEN" ]'

reset_case driver-uninstall
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts"
{
  echo "nanobot-gateway=$HOME/dct-ai/bin/nanobot"
  echo "nanobot-tts=$HOME/dct-ai/tts/python/bin/python"
  echo "other-app=/opt/other/app.js"
} > "$FAKE_PM2_APPS"
check "driver uninstall exits 0" '[ "$(run_driver --driver --action uninstall --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check "driver uninstall hello action" 'head -1 "$OUT" | grep -Fq "\"action\":\"uninstall\""'
check "driver uninstall components detected" 'grep -Fq "\"type\":\"components\",\"id\":\"gateway\",\"ok\":true,\"reason\":\"\"" "$OUT" && grep -Fq "\"type\":\"components\",\"id\":\"tts\",\"ok\":true,\"reason\":\"\"" "$OUT" && grep -Fq "\"type\":\"components\",\"id\":\"stt\",\"ok\":false,\"reason\":\"already_ready\"" "$OUT" && grep -Fq "\"type\":\"components\",\"id\":\"asr\",\"ok\":false,\"reason\":\"already_ready\"" "$OUT"'
check "driver uninstall steps" 'grep -Fq "\"id\":\"uninstall_gateway\",\"state\":\"done\"" "$OUT" && grep -Fq "\"id\":\"uninstall_tts\",\"state\":\"done\"" "$OUT" && grep -Fq "\"id\":\"uninstall_stt\",\"state\":\"already_ready\"" "$OUT" && grep -Fq "\"id\":\"uninstall_asr\",\"state\":\"already_ready\"" "$OUT" && ! grep -q "\"id\":\"purge\"" "$OUT"'
check "driver uninstall owned deleted" 'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG" && ! grep -q "delete other-app" "$FAKE_PM2_LOG"'
check "driver uninstall no forbidden pm2" '! grep -qE "pm2 (save|resurrect|kill|update|startup|delete all)" "$FAKE_PM2_LOG" && [ ! -s "$FAKE_FORBIDDEN" ]'
check "driver uninstall result kept" 'grep -Fq "\"kept\":[\"uninstall_stt\",\"uninstall_asr\"]" "$OUT" && grep -Fq "\"failed\":[]" "$OUT" && grep -Fq "\"exit_code\":0" "$OUT"'
check "driver uninstall report" '[ -f "$(report_of)" ] && grep -q "uninstall_gateway：done" "$(report_of)"'

reset_case driver-uninstall-keep
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts"
{
  echo "nanobot-gateway=$HOME/dct-ai/bin/nanobot"
  echo "nanobot-tts=$HOME/dct-ai/tts/python/bin/python"
} > "$FAKE_PM2_APPS"
check "driver uninstall keep exits 0" '[ "$(run_driver --driver --action uninstall --keep tts --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall keep no tts step" '! grep -q "\"id\":\"uninstall_tts\"" "$OUT"'
check "driver uninstall keep gateway deleted" 'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && ! grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'
check "driver uninstall keep tts dir" '[ -d "$HOME/dct-ai/tts" ]'
check "driver uninstall keep result" 'grep -Fq "\"kept\":[\"uninstall_tts\",\"uninstall_stt\",\"uninstall_asr\"]" "$OUT" && grep -Fq "\"failed\":[]" "$OUT"'

reset_case driver-uninstall-purge
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts" "$HOME/dct-ai/stt" "$CASE/asr"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts" STT_DIR="$HOME/dct-ai/stt" ASR_DIR="$CASE/asr"
check "driver uninstall purge exits 0" '[ "$(run_driver --driver --action uninstall --purge --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall purge protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check "driver uninstall purge independent step" 'grep -Fq "\"id\":\"purge\",\"state\":\"pending\"" "$OUT" && grep -Fq "\"id\":\"purge\",\"state\":\"running\"" "$OUT" && grep -Fq "\"id\":\"purge\",\"state\":\"done\"" "$OUT"'
check "driver uninstall purge removes dirs" '[ ! -d "$HOME/dct-ai/tts" ] && [ ! -d "$HOME/dct-ai/stt" ] && [ ! -d "$CASE/asr" ]'
check "driver uninstall purge keeps prefix with data" '[ -d "$HOME/dct-ai" ] && [ -f "$HOME/dct-ai/data/config.json" ] && grep -q "未选择删除数据" "$OUT"'

reset_case driver-uninstall-purge-data
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts"
check "driver uninstall purge-data exits 0" '[ "$(run_driver --driver --action uninstall --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall purge-data removes dirs" '[ ! -d "$HOME/dct-ai" ] && [ ! -d "$HOME/dct-ai/tts" ]'
check "driver uninstall purge-data step done" 'grep -Fq "\"id\":\"purge\",\"state\":\"done\"" "$OUT" && grep -Fq "\"failed\":[]" "$OUT"'

reset_case driver-uninstall-purge-data-only
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts"
check "driver uninstall purge-data alone exits 0" '[ "$(run_driver --driver --action uninstall --purge-data --report-dir "$CASE/report")" = 0 ]'
check "driver uninstall purge-data alone no purge" '! grep -q "\"id\":\"purge\"" "$OUT" && [ -d "$HOME/dct-ai" ] && [ -f "$HOME/dct-ai/data/config.json" ] && [ -d "$HOME/dct-ai/tts" ]'

reset_case driver-uninstall-ignore-paths
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts" \
         "$CASE/evil/prefix/python/bin" "$CASE/evil/data" "$CASE/evil/tts" "$CASE/evil/asr"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
printf '#!/bin/bash\nexit 0\n' > "$CASE/evil/prefix/python/bin/nanobot"; chmod +x "$CASE/evil/prefix/python/bin/nanobot"
echo '{}' > "$CASE/evil/data/config.json"
: > "$CASE/evil/tts/ecosystem.tts.config.js"
: > "$CASE/evil/asr/start-asr.sh"
export TTS_DIR="$HOME/dct-ai/tts"
check "driver uninstall ignores client paths" '[ "$(run_driver --driver --action uninstall --purge --purge-data --prefix "$CASE/evil/prefix" --data-dir "$CASE/evil/data" --tts-dir "$CASE/evil/tts" --asr-dir "$CASE/evil/asr" --asr-model-dir "$CASE/evil/model" --report-dir "$CASE/report")" = 0 ]'
check "client path targets untouched" '[ -d "$CASE/evil/prefix" ] && [ -f "$CASE/evil/data/config.json" ] && [ -d "$CASE/evil/tts" ] && [ -d "$CASE/evil/asr" ]'
check "default targets deleted" '[ ! -d "$HOME/dct-ai" ] && [ ! -d "$HOME/dct-ai/tts" ]'

reset_case driver-uninstall-foreign
echo "nanobot-gateway=/opt/other-project/server.js" > "$FAKE_PM2_APPS"
check "driver uninstall foreign exits 1" '[ "$(run_driver --driver --action uninstall --report-dir "$CASE/report")" = 1 ]'
check "driver uninstall foreign protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check "driver uninstall foreign refused" 'grep -Fq "\"id\":\"uninstall_gateway\",\"state\":\"failed\"" "$OUT" && grep -q "不属于本栈" "$OUT" && grep -q "保留" "$OUT"'
check "driver uninstall foreign never deleted" '! grep -q "pm2 delete" "$FAKE_PM2_LOG" && [ ! -s "$FAKE_FORBIDDEN" ]'
check "driver uninstall foreign failed result" 'grep -Fq "\"failed\":[\"uninstall_gateway\"]" "$OUT" && grep -Fq "\"exit_code\":1" "$OUT" && tail -1 "$OUT" | grep -Fq "\"rc\":1"'
check "driver uninstall foreign stops" '! grep -qE "\"id\":\"uninstall_(tts|stt|asr)\",\"state\":\"(running|done)\"" "$OUT"'

reset_case driver-uninstall-foreign-skip
mkdir -p "$HOME/dct-ai/tts" "$HOME/dct-ai/data"
echo '{}' > "$HOME/dct-ai/data/config.json"
export TTS_DIR="$HOME/dct-ai/tts"
{
  echo "nanobot-gateway=/opt/other-project/server.js"
  echo "nanobot-tts=$HOME/dct-ai/tts/python/bin/python"
} > "$FAKE_PM2_APPS"
check "driver uninstall skip exits 1" '[ "$(run_driver_cmds "$CMD_SKIP" --driver --action uninstall --report-dir "$CASE/report")" = 1 ]'
check "driver uninstall skip runs rest" 'grep -Fq "\"id\":\"uninstall_gateway\",\"state\":\"skipped\"" "$OUT" && grep -Fq "\"id\":\"uninstall_tts\",\"state\":\"done\"" "$OUT" && grep -Fq "\"id\":\"uninstall_stt\",\"state\":\"already_ready\"" "$OUT"'
check "driver uninstall skip result" 'grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG" && ! grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && grep -Fq "\"failed\":[\"uninstall_gateway\"]" "$OUT" && grep -Fq "\"kept\":[\"uninstall_stt\",\"uninstall_asr\"]" "$OUT"'

reset_case remove-dir-guard
sed '$d' "$WIZ" > "$CASE/funcs.sh"
cat > "$CASE/guard.sh" <<'EOS'
#!/bin/bash
set -uo pipefail
source "$1"
set +e
LOG_FILE="$2"; : > "$LOG_FILE"
rc_all=0
for p in / /etc /usr /var /opt /root /home /tmp "$HOME" ""; do
  o="$(remove_dir "$p" "测试" 2>&1)"; r=$?
  printf 'CASE=[%s] RC=%s OUT=%s\n' "$p" "$r" "$o"
  [ "$r" -ne 0 ] || rc_all=1
  case "$o" in *"拒绝删除"*) ;; *) rc_all=1 ;; esac
done
mkdir -p "$3"
printf x > "$3/keep"
o="$(remove_dir "$3" "测试目录" 2>&1)"; r=$?
printf 'CASE=[removable] RC=%s OUT=%s\n' "$r" "$o"
[ "$r" -eq 0 ] && [ ! -d "$3" ] || rc_all=1
exit "$rc_all"
EOS
guard_rc=0
bash "$CASE/guard.sh" "$CASE/funcs.sh" "$CASE/guard.log" "$CASE/removable" > "$CASE/guard.out" 2>&1 || guard_rc=$?
check "remove_dir rejects forbidden and empty" '[ "$guard_rc" = 0 ] && [ "$(grep -c "RC=1" "$CASE/guard.out")" = 10 ] && grep -q "拒绝删除空路径" "$CASE/guard.out"'
check "remove_dir allowed subdir still removed" 'grep -qF "CASE=[removable] RC=0" "$CASE/guard.out" && [ ! -d "$CASE/removable" ]'
check "remove_dir guard leaves protected dirs" '[ -d /etc ] && [ -d /tmp ] && [ -d "$HOME" ]'

reset_case remove-dir-purge-guard
export TTS_DIR=/etc
echo "nanobot-tts=/etc/python/bin/python" > "$FAKE_PM2_APPS"
check "purge guard exits 1" '[ "$(run_wiz --uninstall --yes --purge --prefix /etc --data-dir "$CASE/data")" = 1 ]'
check "purge guard refuses" 'grep -q "拒绝删除 /etc" "$OUT" && grep -q "卸载未完成" "$OUT" && ! grep -q "卸载完成" "$OUT"'
check "purge guard leaves /etc" '[ -d /etc ] && grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'

reset_case purge-detail-gateway
export TTS_DIR="$CASE/tts" STT_DIR="$CASE/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
check "purge detail gateway-only exits 0" '[ "$(run_driver --driver --action uninstall --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail gateway-only lists only gateway dir and deleted data" '[ "$detail" = "程序目录：$HOME/dct-ai；数据目录：删除（$HOME/dct-ai/data）" ]'
check "purge detail gateway-only matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/dct-ai/data"'

reset_case purge-detail-multi
export TTS_DIR="$HOME/dct-ai/tts" STT_DIR="$HOME/dct-ai/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts" "$HOME/dct-ai/stt" "$CASE/asr"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
check "purge detail multi exits 0" '[ "$(run_driver --driver --action uninstall --components stt,tts,gateway,asr --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail multi keeps stable component order" '[ "$detail" = "程序目录：$HOME/dct-ai、$HOME/dct-ai/tts、$HOME/dct-ai/stt、$CASE/asr；数据目录：删除（$HOME/dct-ai/data）" ]'
check "purge detail multi matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/dct-ai/tts" "$HOME/dct-ai/stt" "$CASE/asr" "$HOME/dct-ai/data"'

reset_case purge-detail-keep
export TTS_DIR="$CASE/tts" STT_DIR="$HOME/dct-ai/stt" ASR_DIR="$CASE/asr-missing"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$CASE/tts" "$HOME/dct-ai/stt"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
check "purge detail keep exits 0" '[ "$(run_driver --driver --action uninstall --components gateway,tts,stt,asr --keep tts --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail keep omits kept tts and uninstalled asr" '[ "$detail" = "程序目录：$HOME/dct-ai、$HOME/dct-ai/stt；数据目录：删除（$HOME/dct-ai/data）" ] && [ -d "$CASE/tts" ]'
check "purge detail keep matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/dct-ai/stt" "$HOME/dct-ai/data"'

reset_case purge-detail-no-data
export TTS_DIR="$HOME/dct-ai/tts" STT_DIR="$HOME/dct-ai/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/tts" "$HOME/.nanobot"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/.nanobot/config.json"
check "purge detail without purge-data exits 0" '[ "$(run_driver --driver --action uninstall --components gateway,tts --purge --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail without purge-data keeps external data dir" '[ "$detail" = "程序目录：$HOME/dct-ai、$HOME/dct-ai/tts；数据目录：保留" ] && [ -d "$HOME/.nanobot" ]'
check "purge detail without purge-data matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/dct-ai/tts" "$HOME/.nanobot"'

reset_case purge-detail-nested-no-data
export TTS_DIR="$CASE/tts" STT_DIR="$CASE/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
check "purge detail nested no purge-data exits 0" '[ "$(run_driver --driver --action uninstall --purge --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail nested no purge-data keeps prefix and data" '[ "$detail" = "程序目录：保留；数据目录：保留" ] && [ -f "$HOME/dct-ai/data/config.json" ]'
check "purge detail nested no purge-data matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/dct-ai/data"'

reset_case purge-detail-keep-gateway-data
export TTS_DIR="$HOME/dct-ai/tts" STT_DIR="$HOME/dct-ai/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/dct-ai/data" "$HOME/dct-ai/tts"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/dct-ai/data/config.json"
check "purge detail keep gateway exits 0" '[ "$(run_driver --driver --action uninstall --components gateway,tts --keep gateway --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail keep gateway keeps nested data" '[ "$detail" = "程序目录：$HOME/dct-ai/tts；数据目录：保留" ] && [ -f "$HOME/dct-ai/data/config.json" ]'
check "purge detail keep gateway matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai/tts" "$HOME/dct-ai/data"'

reset_case purge-detail-outside-data
export TTS_DIR="$CASE/tts" STT_DIR="$CASE/stt" ASR_DIR="$CASE/asr"
mkdir -p "$HOME/dct-ai/python/bin" "$HOME/.nanobot"
printf '#!/bin/bash\nexit 0\n' > "$HOME/dct-ai/python/bin/nanobot"; chmod +x "$HOME/dct-ai/python/bin/nanobot"
echo '{}' > "$HOME/.nanobot/config.json"
check "purge detail outside data exits 0" '[ "$(run_driver --driver --action uninstall --purge --purge-data --report-dir "$CASE/report")" = 0 ]'
detail="$(purge_detail "$OUT")"
check "purge detail outside data claims deleted data dir" '[ "$detail" = "程序目录：$HOME/dct-ai；数据目录：删除（$HOME/.nanobot）" ]'
check "purge detail outside data matches deleted dirs" 'purge_matches_deleted "$detail" "$HOME/dct-ai" "$HOME/.nanobot"'

reset_case driver-uninstall-invalid
check "driver uninstall invalid keep exits 1" '[ "$(run_driver --driver --action uninstall --keep bogus --report-dir "$CASE/report")" = 1 ]'
check "driver uninstall invalid keep no events" 'head -1 "$OUT" | grep -Fq "\"type\":\"hello\"" && ! grep -qE "\"type\":\"(plan|step|log|result)\"" "$OUT" && tail -1 "$OUT" | grep -Fq "\"rc\":1" && grep -q "无效的保留组件：bogus" "$CASE/err" && [ ! -e "$CASE/report" ]'
check "driver uninstall invalid components exits 1" '[ "$(run_driver --driver --action uninstall --components main --report-dir "$CASE/report")" = 1 ]'
check "driver uninstall invalid components no events" 'head -1 "$OUT" | grep -Fq "\"type\":\"hello\"" && ! grep -qE "\"type\":\"(plan|step|log|result)\"" "$OUT" && tail -1 "$OUT" | grep -Fq "\"rc\":1" && grep -q "无效的卸载组件：main" "$CASE/err" && [ ! -e "$CASE/report" ]'

# ---------------------------------------------------------------- model config (02)
# 1. explicit args + env key: writes provider/preset/defaults, backup, report, no key leak
reset_case model-explicit
export FAKE_HEALTH_ALWAYS=1
MODEL_SECRET="sk-test-model-secret-9f3a"
export NANOBOT_MODEL_API_KEY="$MODEL_SECRET"
export INSTALL_STACK_LOG="$CASE/install.log"
check "model explicit install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18871 --ws-port 18872 --model-api-base "http://127.0.0.1:18000/v1/" --model-id "qwen3-8b" --report-dir "$CASE/report")" = 0 ]'
check_json "model explicit config merged" "$CASE/data/config.json" 'd["agents"]["defaults"]["model"]=="qwen3-8b" and d["agents"]["defaults"]["provider"]=="custom-127-0-0-1" and d["agents"]["defaults"]["modelPreset"]=="qwen3-8b" and d["modelPresets"]["qwen3-8b"]=={"model":"qwen3-8b","provider":"custom-127-0-0-1"} and d["providers"]["custom-127-0-0-1"]["apiBase"]=="http://127.0.0.1:18000/v1" and d["providers"]["custom-127-0-0-1"]["apiKey"]=="'"$MODEL_SECRET"'" and d["providers"]["custom-127-0-0-1"]["api"]["preferredApi"]=="chat_completions" and d["gateway"]["port"]==18871 and d["channels"]["websocket"]["port"]==18872'
check "model step runs between config and gateway" 'grep -q "执行：config" "$OUT" && grep -q "执行：model" "$OUT" && grep -q "执行：gateway" "$OUT" && [ "$(grep -n "执行：config" "$OUT" | cut -d: -f1)" -lt "$(grep -n "执行：model" "$OUT" | cut -d: -f1)" ] && [ "$(grep -n "执行：model" "$OUT" | cut -d: -f1)" -lt "$(grep -n "执行：gateway" "$OUT" | cut -d: -f1)" ]'
check "model report section" 'r="$(report_of)"; grep -q "## 模型配置" "$r" && grep -q "provider：custom-127-0-0-1" "$r" && grep -q "preset：qwen3-8b" "$r" && grep -q "model：qwen3-8b" "$r" && grep -q "apiBase：http://127.0.0.1:18000/v1" "$r" && grep -q "配置文件：$CASE/data/config.json" "$r" && grep -q -- "- model：done" "$r"'
check "model backup created" '[ "$(ls "$CASE/data"/config.json.bak.* 2>/dev/null | wc -l | tr -d " ")" = 1 ]'
check "model key not leaked to output/log/report" '! grep -qF "$MODEL_SECRET" "$OUT" && ! grep -qF "$MODEL_SECRET" "$CASE/install.log" && ! grep -qF "$MODEL_SECRET" "$(report_of)" && ! grep -qF "$MODEL_SECRET" "$FAKE_NANOBOT_LOG" && grep -q "argv=" "$CASE/install.log"'
cp "$CASE/data/config.json" "$CASE/config.first"
ino_before="$(stat -c %i "$CASE/data/config.json" 2>/dev/null || stat -f %i "$CASE/data/config.json")"
unset NANOBOT_MODEL_API_KEY
check "model rerun exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18871 --ws-port 18872 --model-api-base "http://127.0.0.1:18000/v1" --model-id "qwen3-8b" --report-dir "$CASE/report2")" = 0 ]'
INO_AFTER="$(stat -c %i "$CASE/data/config.json" 2>/dev/null || stat -f %i "$CASE/data/config.json")"
check "model rerun idempotent" 'cmp -s "$CASE/config.first" "$CASE/data/config.json" && [ "$INO_AFTER" = "$ino_before" ] && [ "$(ls "$CASE/data"/config.json.bak.* 2>/dev/null | wc -l | tr -d " ")" = 1 ]'
check_json "model rerun keeps existing key" "$CASE/data/config.json" 'd["providers"]["custom-127-0-0-1"]["apiKey"]=="'"$MODEL_SECRET"'"'

# 2. merge keeps existing fields, other providers/presets, backups, no key when env empty
reset_case model-merge
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18999},
  "channels": {"websocket": {"enabled": true, "host": "10.0.0.9", "port": 18998}},
  "extras": {"keep": "yes"},
  "customTop": {"nested": [1, 2]},
  "providers": {"legacy": {"displayName": "Legacy", "apiBase": "http://10.1.1.1:8000/v1", "apiKey": "legacy-key"}},
  "modelPresets": {"legacy-preset": {"model": "legacy-model", "provider": "legacy"}},
  "agents": {"defaults": {"modelPreset": "legacy-preset", "model": "legacy-model", "provider": "legacy", "extra": 1}, "other": {"x": true}}
}
JSON
check "merge install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18873 --ws-port 18874 --model-api-base "http://10.2.2.2:8000/v1" --model-id "new-model" --report-dir "$CASE/report")" = 0 ]'
check_json "merge preserved existing fields" "$CASE/data/config.json" 'd["gateway"]["port"]==18999 and d["channels"]["websocket"]["port"]==18998 and d["extras"]["keep"]=="yes" and d["customTop"]["nested"]==[1,2] and d["providers"]["legacy"]["apiKey"]=="legacy-key" and d["modelPresets"]["legacy-preset"]=={"model":"legacy-model","provider":"legacy"} and d["agents"]["defaults"]["extra"]==1 and d["agents"]["other"]["x"] is True'
check_json "merge wrote new model and defaults" "$CASE/data/config.json" 'd["agents"]["defaults"]["model"]=="new-model" and d["agents"]["defaults"]["provider"]=="custom-10-2-2-2" and d["agents"]["defaults"]["modelPreset"]=="new-model" and d["providers"]["custom-10-2-2-2"]["apiBase"]=="http://10.2.2.2:8000/v1" and d["modelPresets"]["new-model"]["provider"]=="custom-10-2-2-2" and "apiKey" not in d["providers"]["custom-10-2-2-2"]'
check "merge backup created" '[ "$(ls "$CASE/data"/config.json.bak.* 2>/dev/null | wc -l | tr -d " ")" = 1 ]'

# 3. existing config auto reuse: data_dir config without model args
reset_case model-reuse-existing
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
cat > "$CASE/data/config.json" <<'JSON'
{
  "gateway": {"host": "0.0.0.0", "port": 18901},
  "providers": {"local": {"displayName": "Local", "apiBase": "http://127.0.0.1:19000/v1", "apiKey": "existing-key"}},
  "modelPresets": {"qwen3-32b": {"model": "qwen3-32b", "provider": "local"}},
  "agents": {"defaults": {"modelPreset": "qwen3-32b", "model": "qwen3-32b", "provider": "local"}}
}
JSON
check "reuse existing install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18875 --ws-port 18876 --report-dir "$CASE/report")" = 0 ]'
check_json "reuse existing kept model and key" "$CASE/data/config.json" 'd["providers"]["local"]["apiKey"]=="existing-key" and d["agents"]["defaults"]["model"]=="qwen3-32b" and d["agents"]["defaults"]["provider"]=="local" and d["agents"]["defaults"]["modelPreset"]=="qwen3-32b" and d["providers"]["local"]["apiBase"]=="http://127.0.0.1:19000/v1"'
check "reuse existing report shows model" 'r="$(report_of)"; grep -q "provider：local" "$r" && grep -q "preset：qwen3-32b" "$r" && grep -q "model：qwen3-32b" "$r" && grep -q "apiBase：http://127.0.0.1:19000/v1" "$r" && grep -q "配置文件：$CASE/data/config.json" "$r"'

# 4. driver defaults event exposes detected model defaults
reset_case driver-detect-model-home
mkdir -p "$CASE/home/.nanobot"
cat > "$CASE/home/.nanobot/config.json" <<'JSON'
{"providers":{"local":{"apiBase":"http://127.0.0.1:19000/v1"}},"modelPresets":{"qwen3-32b":{"model":"qwen3-32b","provider":"local"}},"agents":{"defaults":{"modelPreset":"qwen3-32b","model":"qwen3-32b","provider":"local"}}}
JSON
check "driver detect model home exits 0" '[ "$(run_driver --driver --action detect)" = 0 ]'
check_event "driver detect model defaults from home" "$OUT" defaults 'e["defaults"]["model_api_base"]=="http://127.0.0.1:19000/v1" and e["defaults"]["model_id"]=="qwen3-32b" and e["defaults"]["model_source"]=="'"$CASE/home/.nanobot/config.json"'" and e["defaults"]["data_dir"]=="'"$CASE/home/.nanobot"'"'

reset_case driver-detect-model-priority
mkdir -p "$CASE/data" "$CASE/home/.nanobot"
cat > "$CASE/data/config.json" <<'JSON'
{"providers":{"local":{"apiBase":"http://10.9.9.9:9000/v1"}},"modelPresets":{"data-model":{"model":"data-model","provider":"local"}},"agents":{"defaults":{"modelPreset":"data-model","model":"data-model","provider":"local"}}}
JSON
cat > "$CASE/home/.nanobot/config.json" <<'JSON'
{"providers":{"local":{"apiBase":"http://10.8.8.8:8000/v1"}},"modelPresets":{"home-model":{"model":"home-model","provider":"local"}},"agents":{"defaults":{"modelPreset":"home-model","model":"home-model","provider":"local"}}}
JSON
check "driver detect model priority exits 0" '[ "$(run_driver --driver --action detect --data-dir "$CASE/data")" = 0 ]'
check_event "driver detect model prefers data_dir" "$OUT" defaults 'e["defaults"]["model_api_base"]=="http://10.9.9.9:9000/v1" and e["defaults"]["model_id"]=="data-model" and e["defaults"]["model_source"]=="'"$CASE/data/config.json"'"'

reset_case driver-detect-model-fallback
mkdir -p "$CASE/data" "$CASE/home/.nanobot"
echo '{"gateway":{"port":18790}}' > "$CASE/data/config.json"
cat > "$CASE/home/.nanobot/config.json" <<'JSON'
{"providers":{"local":{"apiBase":"http://10.7.7.7:7000/v1"}},"modelPresets":{"home-model":{"model":"home-model","provider":"local"}},"agents":{"defaults":{"modelPreset":"home-model","model":"home-model","provider":"local"}}}
JSON
check "driver detect model fallback exits 0" '[ "$(run_driver --driver --action detect --data-dir "$CASE/data")" = 0 ]'
check_event "driver detect model falls back to home" "$OUT" defaults 'e["defaults"]["model_api_base"]=="http://10.7.7.7:7000/v1" and e["defaults"]["model_id"]=="home-model" and e["defaults"]["model_source"]=="'"$CASE/home/.nanobot/config.json"'"'

# 5. invalid URL/model validation for --yes and model_id
reset_case model-invalid-url
check "invalid model url exits 1" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18877 --ws-port 18878 --model-api-base "ftp://bad" --model-id "qwen3" --report-dir "$CASE/report")" = 1 ] && grep -q "模型 API 地址仅支持 http:// 或 https://" "$OUT" && [ ! -e "$CASE/data/config.json" ]'
check "invalid model id exits 1" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18877 --ws-port 18878 --model-api-base "http://127.0.0.1:18000/v1" --model-id "bad name" --report-dir "$CASE/report")" = 1 ] && grep -q "模型名称包含无效字符" "$OUT" && [ ! -e "$CASE/data/config.json" ]'

# 6. model write failure follows the ordinary step failure handling
reset_case model-write-fail
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
printf '{"providers": "broken"}\n' > "$CASE/data/config.json"
check "model write fail retry skip exits 1" '[ "$(run_driver_cmds "$CMD_RETRY $CMD_SKIP" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18879 --ws-port 18880 --model-api-base "http://127.0.0.1:18000/v1" --model-id "qwen3-8b" --report-dir "$CASE/report")" = 1 ]'
check "model write fail retried then skipped" '[ "$(grep -c "\"id\":\"model\",\"state\":\"running\"" "$OUT")" = 2 ] && grep -q "\"id\":\"model\",\"state\":\"failed\"" "$OUT" && grep -q "\"id\":\"model\",\"state\":\"skipped\"" "$OUT" && grep -q "\"id\":\"gateway\",\"state\":\"done\"" "$OUT"'
check "model write fail logs reason and result" 'grep -q "配置文件字段 providers 类型不正确" "$OUT" && grep -Fq "\"failed\":[\"model\"]" "$OUT"'
check "model write fail report unconfigured" 'grep -q "model（见日志）" "$(report_of)" && grep -q "未配置模型" "$(report_of)"'
check_event "model write fail result model unconfigured" "$OUT" result 'e["model"]=={"configured":False,"provider":"","preset":"","model":"","api_base":"","config_path":""}'

reset_case model-write-abort
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
printf '{"providers": "broken"}\n' > "$CASE/data/config.json"
mkfifo "$CASE/cmd"
exec 3<> "$CASE/cmd"
: > "$OUT"
(
  cd "$DLV"
  bash "$WIZ" --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18881 --ws-port 18882 --model-api-base "http://127.0.0.1:18000/v1" --model-id "qwen3-8b" --report-dir "$CASE/report" < "$CASE/cmd" 2> "$CASE/err" | {
    while IFS= read -r line; do
      printf '%s\n' "$line" >> "$OUT"
      case "$line" in
        *'"id":"model","state":"failed"'*) printf '%s\n' "$CMD_ABORT" >&3 ;;
      esac
    done
  }
) &
wait "$!"; abort_rc=$?
exec 3>&-
echo "$abort_rc" > "$CASE/rc"
check "model write fail abort exits 1" '[ "$abort_rc" = 1 ]'
check "model write fail abort stops" 'grep -q "\"id\":\"model\",\"state\":\"failed\"" "$OUT" && grep -q "\"id\":\"model\",\"state\":\"aborted\"" "$OUT" && ! grep -qE "\"id\":\"gateway\",\"state\":\"(running|done)\"" "$OUT" && grep -Fq "\"exit_code\":1" "$OUT"'

# 7. missing python3 skips the model step and annotates the report
reset_case model-no-python
export FAKE_HEALTH_ALWAYS=1
export INSTALL_STACK_LOG="$CASE/install.log"
NO_PY="$CASE/nopy-bin"; mkdir -p "$NO_PY"
for f in /bin/* /usr/bin/*; do
  b="${f##*/}"
  case "$b" in python*) continue ;; esac
  [ -e "$NO_PY/$b" ] || ln -s "$f" "$NO_PY/$b" 2>/dev/null || true
done
for f in "$BIN"/*; do ln -sf "$f" "$NO_PY/${f##*/}"; done
check "no python3 path really lacks python3" '! ( PATH="$NO_PY" /bin/bash -c "command -v python3" >/dev/null 2>&1 )'
check "model without python3 exits 0" '[ "$(PATH="$NO_PY" run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18883 --ws-port 18884 --model-api-base "http://127.0.0.1:18000/v1" --model-id "qwen3-8b" --report-dir "$CASE/report")" = 0 ]'
check "model without python3 report notes skip" 'grep -q "## 模型配置" "$(report_of)" && grep -q "未配置模型（缺少 python3，已跳过模型配置）" "$(report_of)" && ! grep -q "provider：" "$(report_of)"'
check "model without python3 not in steps" '! grep -q "执行：model" "$OUT" && ! grep -qE "^  model +" "$OUT"'
check_json "model without python3 wrote no model config" "$CASE/data/config.json" '"modelPresets" not in d and "providers" not in d'

# 8. driver install with model: plan/step/result + no key in events/log/report
reset_case model-driver-install
export FAKE_HEALTH_ALWAYS=1
MODEL_SECRET="sk-driver-model-secret-77c1"
export NANOBOT_MODEL_API_KEY="$MODEL_SECRET"
export INSTALL_STACK_LOG="$CASE/install.log"
check "driver model install exits 0" '[ "$(run_driver --driver --action install --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18885 --ws-port 18886 --model-api-base "http://127.0.0.1:18001/v1" --model-id "qwen3-8b" --report-dir "$CASE/report")" = 0 ]'
check "driver model install protocol ok" 'python3 "$INSTALL_PROTO" "$OUT"'
check_event "driver model plan has model between config and gateway" "$OUT" plan '[s["id"] for s in e["steps"]]==["main","config","auth_default","model","gateway","lan"] and e["steps"][3]["title"]=="配置模型"'
check "driver model step lifecycle" 'grep -q "\"id\":\"model\",\"state\":\"pending\"" "$OUT" && grep -q "\"id\":\"model\",\"state\":\"running\"" "$OUT" && grep -q "\"id\":\"model\",\"state\":\"done\"" "$OUT"'
check_event "driver model result fields" "$OUT" result 'e["model"]["configured"] is True and e["model"]["provider"]=="custom-127-0-0-1" and e["model"]["preset"]=="qwen3-8b" and e["model"]["model"]=="qwen3-8b" and e["model"]["api_base"]=="http://127.0.0.1:18001/v1" and e["model"]["config_path"]=="'"$CASE/data/config.json"'" and sorted(e["model"])==["api_base","config_path","configured","model","preset","provider"]'
check_json "driver model wrote config and key" "$CASE/data/config.json" 'd["providers"]["custom-127-0-0-1"]["apiKey"]=="'"$MODEL_SECRET"'" and d["agents"]["defaults"]["model"]=="qwen3-8b" and d["modelPresets"]["qwen3-8b"]["provider"]=="custom-127-0-0-1"'
check "driver model key not echoed" '! grep -qF "$MODEL_SECRET" "$OUT" && ! grep -qF "$MODEL_SECRET" "$CASE/err" && ! grep -qF "$MODEL_SECRET" "$CASE/install.log" && ! grep -qF "$MODEL_SECRET" "$(report_of)"'
check "driver model report section" 'grep -q "## 模型配置" "$(report_of)" && grep -q "provider：custom-127-0-0-1" "$(report_of)" && grep -q "model：qwen3-8b" "$(report_of)" && grep -q "配置文件：$CASE/data/config.json" "$(report_of)" && grep -q -- "- model：done" "$(report_of)"'

# ---------------------------------------------------------------- model TUI (03)
MODEL_UI="$REPO/packaging/install-stack-model-ui.sh"

# Stubbed whiptail: logs argv and answers interactive dialogs from a queue file
# (one line per --inputbox/--passwordbox/--menu/--checklist call).
cat > "$BIN/whiptail" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "${WHIPTAIL_LOG:-/dev/null}"
kind=""
for a in "$@"; do
  case "$a" in --inputbox|--passwordbox|--menu|--checklist|--msgbox|--yesno|--textbox|--gauge) kind="$a" ;; esac
done
[ "$kind" = "--gauge" ] && { cat >/dev/null; exit 0; }
case "$kind" in
  --inputbox|--passwordbox|--menu|--checklist)
    q="${WHIPTAIL_QUEUE:-}"; ans=""
    if [ -n "$q" ] && [ -s "$q" ]; then
      IFS= read -r ans < "$q"
      tail -n +2 "$q" > "$q.next" 2>/dev/null || : > "$q.next"
      mv "$q.next" "$q"
    fi
    printf '%s\n' "$ans" >&2 ;;
esac
exit 0
EOF
chmod +x "$BIN/whiptail"

# 10. text TUI: detected config prefills, existing default is first, change
# selection + key, and the key never reaches output/log/report.
reset_case tui-model-text
export FAKE_HEALTH_ALWAYS=1
export INSTALL_STACK_LOG="$CASE/install.log"
mkdir -p "$CASE/data"
start_model_server "$CASE/model-server" 200 '{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}'
cat > "$CASE/data/config.json" <<JSON
{"providers":{"local":{"displayName":"Local","apiBase":"$MODEL_URL","apiKey":"existing-key"}},"modelPresets":{"qwen3-32b":{"model":"qwen3-32b","provider":"local"}},"agents":{"defaults":{"modelPreset":"qwen3-32b","model":"qwen3-32b","provider":"local"}}}
JSON
TUI_SECRET="sk-tui-secret-31c7"
write_input "" "1" "$CASE/prefix" "$CASE/data" 18901 18902 "" "$TUI_SECRET" "2"
check "tui model text install exits 0" '[ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18901 --ws-port 18902 --report-dir "$CASE/report")" = 0 ]'
check "tui model shows detected source and default" 'grep -q "检测到已有模型配置：$CASE/data/config.json" "$OUT" && grep -q "模型服务 URL：$MODEL_URL" "$OUT" && grep -q "默认模型：qwen3-32b" "$OUT"'
check "tui model menu puts existing default first" 'grep -q "1) qwen3-32b（已有默认）" "$OUT" && [ "$(grep -n "qwen3-32b（已有默认）" "$OUT" | cut -d: -f1)" -lt "$(grep -n "2) qwen3-8b" "$OUT" | cut -d: -f1)" ]'
check "tui model fetch used the typed key" 'grep -qF "Bearer $TUI_SECRET" "$CASE/model-server/requests.log"'
check_json "tui model changed selection and key" "$CASE/data/config.json" 'd["agents"]["defaults"]["model"]=="qwen3-8b" and d["agents"]["defaults"]["provider"]=="local" and d["providers"]["local"]["apiKey"]=="'"$TUI_SECRET"'"'
check "tui model step ran and report shows model" 'grep -q "执行：model" "$OUT" && grep -q "配置模型 → local / qwen3-8b" "$OUT" && grep -q -- "- model：done" "$(report_of)" && grep -q "provider：local" "$(report_of)" && grep -q "model：qwen3-8b" "$(report_of)"'
check "tui model key not echoed" '! grep -qF "$TUI_SECRET" "$OUT" && ! grep -qF "$TUI_SECRET" "$CASE/install.log" && ! grep -qF "$TUI_SECRET" "$(report_of)"'
stop_model_server

# 11. fetch error (HTTP 500) shows a Chinese error and the retry menu; retry succeeds.
reset_case tui-model-retry
export FAKE_HEALTH_ALWAYS=1
start_model_server "$CASE/model-server" 200 '{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}' 500
write_input "" "1" "$CASE/prefix" "$CASE/data" 18911 18912 "$MODEL_URL" "" "1" "1"
check "tui model retry install exits 0" '[ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18911 --ws-port 18912 --report-dir "$CASE/report")" = 0 ]'
check "tui model shows Chinese fetch error and choices" 'grep -q "获取模型列表失败" "$OUT" && grep -q "模型服务返回错误（HTTP 500）" "$OUT" && grep -q "重试" "$OUT" && grep -q "手动输入模型名（非必填）" "$OUT" && grep -q "暂不配置" "$OUT"'
check_json "tui model retry wrote selection" "$CASE/data/config.json" 'd["agents"]["defaults"]["model"]=="qwen3-8b" and d["agents"]["defaults"]["provider"]=="custom-127-0-0-1" and "apiKey" not in d["providers"]["custom-127-0-0-1"]'
stop_model_server

# 12. empty model list falls back to a manually typed model name.
reset_case tui-model-manual
export FAKE_HEALTH_ALWAYS=1
start_model_server "$CASE/model-server" 200 '{"data":[]}'
write_input "" "1" "$CASE/prefix" "$CASE/data" 18921 18922 "$MODEL_URL" "" "2" "manual-model"
check "tui model manual install exits 0" '[ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18921 --ws-port 18922 --report-dir "$CASE/report")" = 0 ]'
check "tui model empty list is reported in Chinese" 'grep -q "模型列表为空" "$OUT" && grep -q "手动输入模型名（非必填）" "$OUT"'
check_json "tui model manual name written" "$CASE/data/config.json" 'd["agents"]["defaults"]["model"]=="manual-model" and d["agents"]["defaults"]["provider"]=="custom-127-0-0-1"'
stop_model_server

# 13. no python3: tell the user and skip the model screen without blocking.
reset_case tui-model-no-python
export FAKE_HEALTH_ALWAYS=1
write_input "" "1" "$CASE/prefix" "$CASE/data" 18931 18932
check "tui model without python3 exits 0" '(
  PATH="$NO_PY"
  [ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18931 --ws-port 18932 --report-dir "$CASE/report")" = 0 ]
)'
check "tui model without python3 says so and skips" 'grep -q "未检测到 python3" "$OUT" && grep -q "已跳过模型配置" "$OUT" && ! grep -q "执行：model" "$OUT"'
check_json "tui model without python3 wrote no model" "$CASE/data/config.json" '"modelPresets" not in d and "providers" not in d'

# 14. stubbed whiptail: --passwordbox is used, the menu args list models and
# fallbacks, the detected URL is the inputbox default, and a blank key is kept.
reset_case tui-model-whiptail
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
start_model_server "$CASE/model-server" 200 '{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}'
cat > "$CASE/data/config.json" <<JSON
{"providers":{"local":{"displayName":"Local","apiBase":"$MODEL_URL","apiKey":"existing-key"}},"modelPresets":{"qwen3-32b":{"model":"qwen3-32b","provider":"local"}},"agents":{"defaults":{"modelPreset":"qwen3-32b","model":"qwen3-32b","provider":"local"}}}
JSON
write_input
export WHIPTAIL_LOG="$CASE/whiptail.log" WHIPTAIL_QUEUE="$CASE/whiptail.queue"
printf '%s\n' continue main "$CASE/prefix" "$CASE/data" 18941 18942 "" "" m1 > "$WHIPTAIL_QUEUE"
check "tui whiptail install exits 0" '[ "$(run_wiz_ui whiptail "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18941 --ws-port 18942 --report-dir "$CASE/report")" = 0 ]'
check "tui whiptail uses --passwordbox" 'grep -q -- "--passwordbox" "$WHIPTAIL_LOG" && grep -q "API Key（可选）" "$WHIPTAIL_LOG"'
check "tui whiptail menu lists models and fallbacks" 'grep -q -- "--menu" "$WHIPTAIL_LOG" && grep -q "qwen3-32b（已有默认）" "$WHIPTAIL_LOG" && grep -q "qwen3-8b" "$WHIPTAIL_LOG" && grep -q "手动输入模型名" "$WHIPTAIL_LOG" && grep -q "暂不配置" "$WHIPTAIL_LOG"'
check "tui whiptail inputbox prefills detected url" 'grep -q -- "--inputbox" "$WHIPTAIL_LOG" && grep -qF "$MODEL_URL" "$WHIPTAIL_LOG"'
check_json "tui whiptail keeps existing key and choice" "$CASE/data/config.json" 'd["providers"]["local"]["apiKey"]=="existing-key" and d["agents"]["defaults"]["model"]=="qwen3-32b"'
check "tui whiptail no key echoed" '! grep -qF "existing-key" "$WHIPTAIL_LOG" && ! grep -qF "existing-key" "$OUT"'
stop_model_server

# 15. not installing the main component: no model screen at all.
reset_case tui-model-not-main
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/tts"; : > "$CASE/tts/ecosystem.tts.config.js"
write_input
export WHIPTAIL_LOG="$CASE/whiptail.log" WHIPTAIL_QUEUE="$CASE/whiptail.queue"
printf '%s\n' continue tts "$CASE/prefix" "$CASE/tts" 18091 > "$WHIPTAIL_QUEUE"
check "tui tts-only install exits 0" '[ "$(run_wiz_ui whiptail "$CASE/in.txt" --prefix "$CASE/prefix" --report-dir "$CASE/report")" = 0 ]'
check "tui tts-only has no model screen" '! grep -q -- "--passwordbox" "$WHIPTAIL_LOG" && ! grep -q "模型服务 URL" "$OUT" && ! grep -q "配置模型" "$OUT"'

# 16. no TTY without --yes: non-interactive model defaults, no prompts.
reset_case tui-model-no-tty
export FAKE_HEALTH_ALWAYS=1
mkdir -p "$CASE/data"
cat > "$CASE/data/config.json" <<'JSON'
{"providers":{"local":{"displayName":"Local","apiBase":"http://127.0.0.1:19000/v1","apiKey":"existing-key"}},"modelPresets":{"qwen3-32b":{"model":"qwen3-32b","provider":"local"}},"agents":{"defaults":{"modelPreset":"qwen3-32b","model":"qwen3-32b","provider":"local"}}}
JSON
check "no-tty model install exits 0" '[ "$(run_wiz --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18951 --ws-port 18952 --report-dir "$CASE/report")" = 0 ]'
check "no-tty plan shows detected model and no prompts" 'grep -q "配置模型 → local / qwen3-32b" "$OUT" && ! grep -q "模型服务 URL" "$OUT" && ! grep -q "API Key（可选）" "$OUT"'
check_json "no-tty kept detected model and key" "$CASE/data/config.json" 'd["providers"]["local"]["apiKey"]=="existing-key" and d["agents"]["defaults"]["model"]=="qwen3-32b"'
check "no-tty report shows model" 'grep -q "provider：local" "$(report_of)" && grep -q "model：qwen3-32b" "$(report_of)"'

# 17. --yes with only a URL is treated as unconfigured and does not fail.
reset_case model-url-only
export FAKE_HEALTH_ALWAYS=1
check "url-only install exits 0" '[ "$(run_wiz --yes --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18961 --ws-port 18962 --model-api-base "http://127.0.0.1:18000/v1" --report-dir "$CASE/report")" = 0 ]'
check "url-only plan says unconfigured and skips model" 'grep -q "模型：未配置模型" "$OUT" && ! grep -q "执行：model" "$OUT" && grep -q "未配置模型" "$(report_of)"'
check_json "url-only wrote no model fields" "$CASE/data/config.json" '"modelPresets" not in d and "providers" not in d'

# 18. blank URL means "do not configure" and still installs.
reset_case tui-model-url-blank
export FAKE_HEALTH_ALWAYS=1
write_input "" "1" "$CASE/prefix" "$CASE/data" 18971 18972 ""
check "tui blank url install exits 0" '[ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18971 --ws-port 18972 --report-dir "$CASE/report")" = 0 ]'
check "tui blank url skips model" 'grep -q "模型：未配置模型" "$OUT" && ! grep -q "执行：model" "$OUT" && grep -q "未配置模型" "$(report_of)"'
check_json "tui blank url wrote no model" "$CASE/data/config.json" '"modelPresets" not in d and "providers" not in d'

# 19. empty list + "暂不配置" continues without a model step.
reset_case tui-model-skip
export FAKE_HEALTH_ALWAYS=1
start_model_server "$CASE/model-server" 200 '{"data":[]}'
write_input "" "1" "$CASE/prefix" "$CASE/data" 18981 18982 "$MODEL_URL" "" "3"
check "tui empty list skip exits 0" '[ "$(run_wiz_ui text "$CASE/in.txt" --components main --prefix "$CASE/prefix" --data-dir "$CASE/data" --gw-port 18981 --ws-port 18982 --report-dir "$CASE/report")" = 0 ]'
check "tui empty list skip continues without model" 'grep -q "模型列表为空" "$OUT" && grep -q "暂不配置" "$OUT" && ! grep -q "执行：model" "$OUT" && grep -q "未配置模型" "$(report_of)"'
check_json "tui empty list skip wrote no model" "$CASE/data/config.json" '"modelPresets" not in d and "providers" not in d'
stop_model_server


# 20. structural guards: line count and single shared implementation
WIZ_LINES="$(wc -l < "$WIZ" | tr -d ' ')"
if [ "$WIZ_LINES" -le 2000 ]; then
  ok "install-stack.sh line guard ($WIZ_LINES <= 2000)"
else
  bad "install-stack.sh line guard ($WIZ_LINES > 2000): 将模型逻辑移入 packaging/webui/model_config.py 或独立模块，不要在 install-stack.sh 内联检测/拉取/合并"
fi
check "model step delegates detect/write to shared module" 'grep -qF "model_config.py\" detect" "$WIZ" && grep -qF "\"\$helper\" write" "$WIZ"'
check "no inline model merge/fetch in install-stack.sh (move such logic into packaging/webui/model_config.py)" '! grep -nE "modelPresets|model_presets|supportedApis|chat_completions|urllib|http\.client|requests\.|wget|curl[^#]*(/models|model_api)|json\.dump" "$WIZ"'
check "scripts never read or echo the model API key" '! grep -qF "NANOBOT_MODEL_API_KEY" "$WIZ" && ! grep -qF "NANOBOT_MODEL_API_KEY" "$REPO/packaging/install-stack-driver.sh"'
check "driver stays protocol v1" 'grep -q "^DRIVER_PROTOCOL_VERSION=1$" "$REPO/packaging/install-stack-driver.sh"'
check "protocol fixture covers model fields" 'grep -Fq "\"model_api_base\"" "$FIXTURE" && grep -Fq "\"model_id\"" "$FIXTURE" && grep -Fq "\"model_source\"" "$FIXTURE" && grep -Fq "\"id\":\"model\"" "$FIXTURE" && grep -Fq "\"model\":{\"configured\":true" "$FIXTURE"'
check "protocol fixture keeps v1 and known event types" 'python3 -c "import json,sys; rows=[json.loads(l) for l in open(sys.argv[1], encoding=\"utf-8\") if l.strip()]; known={\"hello\",\"items\",\"components\",\"defaults\",\"field\",\"plan\",\"step\",\"log\",\"result\",\"end\"}; sys.exit(0 if rows and all(r.get(\"v\")==1 and r.get(\"type\") in known for r in rows) else 1)" "$FIXTURE"'
check "model TUI screen is a sourced module" '[ -f "$MODEL_UI" ] && grep -qF "install-stack-model-ui.sh" "$WIZ"'
check "model TUI never echoes the key" 'grep -q -- "--passwordbox" "$MODEL_UI" && grep -q "read -rs" "$MODEL_UI" && ! grep -qE "(say|log).*NANOBOT_MODEL_API_KEY" "$MODEL_UI"'
check "model TUI delegates fetch to the shared module" 'grep -qF "model_config.py\" fetch" "$MODEL_UI" && ! grep -nE "urllib|http\.client|requests\.|json\.dump" "$MODEL_UI"'

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
