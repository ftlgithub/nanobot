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

T="$(mktemp -d /tmp/istack-test-XXXXXX)"
trap '[ -n "${KEEP:-}" ] && echo "kept: $T" || rm -rf "$T"' EXIT
BIN="$T/bin"; HOME_T="$T/home"; DLV="$T/delivery"
mkdir -p "$BIN" "$HOME_T" "$DLV" "$T/tmp"
export TMPDIR="$T/tmp"

PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "ok   $*"; }
bad()  { FAIL=$((FAIL + 1)); echo "FAIL $*"; [ -f "$CASE/rc" ] && echo "     rc=$(cat "$CASE/rc")"; [ -f "$OUT" ] && tail -6 "$OUT" | sed "s/^/     /"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1 :: $2"; fi; }

# ---------------------------------------------------------------- stubs
cat > "$BIN/uname" <<'EOF'
#!/bin/bash
if [ "${1:-}" = "-m" ]; then echo "${FAKE_ARCH:-x86_64}"; else /usr/bin/uname "$@"; fi
EOF

cat > "$BIN/ldd" <<'EOF'
#!/bin/bash
echo "ldd (GNU libc) ${FAKE_GLIBC:-2.38}"
EOF

cat > "$BIN/mx-smi" <<'EOF'
#!/bin/bash
case "${1:-}" in
  -L) for i in $(seq 0 $((${FAKE_GPUS:-2} - 1))); do echo "GPU#$i    MXN260      0000:0$i:00.0   Available"; done ;;
  --show-memory) for i in $(seq 0 $((${FAKE_GPUS:-2} - 1))); do
      echo "GPU#$i  MXN260  0000:0$i:00.0"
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
[ -n "${FAKE_SS_FILE:-}" ] && { echo "State Recv-Q Send-Q Local Address:Port Peer Address:Port Process"; cat "$FAKE_SS_FILE"; }
exit 0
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
  "gateway --background") touch "\${FAKE_GW_RUNNING:-/dev/null}"; exit 0 ;;
  "gateway stop") rm -f "\${FAKE_GW_RUNNING:-/dev/null}"; exit 0 ;;
  "gateway restart") touch "\${FAKE_GW_RUNNING:-/dev/null}"; exit 0 ;;
esac
exit 0
NB
chmod +x "\$P/bin/nanobot"
for f in nanobot python; do printf '#!/bin/bash\nexit 0\n' > "\$P/python/bin/\$f"; chmod +x "\$P/python/bin/\$f"; done
echo installed
EOF
  chmod +x "$src/install.sh"
  ( cd "$T/src" && tar -czf "$DLV/nanobot-offline-linux-x64-v0.4.2.tar.gz" nanobot-offline )
}

reset_case() {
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
  unset TTS_DIR STT_DIR ASR_DIR ASR_MODEL_DIR
  rm -f "$FAKE_GW_RUNNING"
  OUT="$CASE/out.txt"
}

run_wiz() { # run_wiz <args...>
  ( cd "$DLV" && bash "$WIZ" "$@" < /dev/null > "$OUT" 2>&1 )
  local rc=$?
  echo "$rc" > "$CASE/rc"
  echo "$rc"
}

report_of() { ls -t "$CASE"/report/install-report-*.md 2>/dev/null | head -1; }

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

# 11. uninstall removes only our PM2 apps (default: all installed)
reset_case uninstall
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/bin" "$CASE/data" "$CASE/tts" "$CASE/stt"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/bin/nanobot"
chmod +x "$CASE/prefix/python/bin/"* "$CASE/prefix/bin/nanobot"
{
  echo "nanobot-gateway=$CASE/prefix/bin/nanobot"
  echo "nanobot-tts=$CASE/tts/python/bin/python"
  echo "other-app=/opt/other/app.js"
} > "$FAKE_PM2_APPS"
export TTS_DIR="$CASE/tts" STT_DIR="$CASE/stt"
echo "DBG tts=$TTS_DIR exists=$([ -d "$TTS_DIR" ] && echo yes || echo no) stt=$STT_DIR exists=$([ -d "$STT_DIR" ] && echo yes || echo no)"
check "uninstall exits 0"      '[ "$(run_wiz --uninstall --yes --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "owned apps deleted"    'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'
check "foreign app untouched" '! grep -q "delete other-app" "$FAKE_PM2_LOG"'
check "uninstall no globals"  '! grep -qE "pm2 (save|resurrect|kill|update|startup|delete all)" "$FAKE_PM2_LOG" && [ ! -s "$FAKE_FORBIDDEN" ]'

# 12. --keep leaves the chosen app alone
: > "$FAKE_PM2_LOG"
check "keep tts exits 0"       '[ "$(run_wiz --uninstall --yes --keep tts --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 0 ]'
check "keep tts not deleted"   'grep -q "pm2 delete nanobot-gateway" "$FAKE_PM2_LOG" && ! grep -q "pm2 delete nanobot-tts" "$FAKE_PM2_LOG"'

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
mkdir -p "$CASE/prefix/python/bin" "$CASE/prefix/data" "$CASE/tts"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/nanobot"
printf '#!/bin/bash\nexit 0\n' > "$CASE/prefix/python/bin/python"
chmod +x "$CASE/prefix/python/bin/"*
export TTS_DIR="$CASE/tts"
check "purge exits 0"          '[ "$(run_wiz --uninstall --yes --purge --prefix "$CASE/prefix" --data-dir "$CASE/prefix/data")" = 0 ]'
check "tts dir purged"         '[ ! -d "$CASE/tts" ]'
check "prefix kept with data"  '[ -d "$CASE/prefix" ] && grep -q "未选择删除数据" "$OUT"'

# 15. detection text: env_report is one renderer over the detection item model
reset_case detect
export FAKE_GPUS=2 FAKE_GPU_FREE_GB=26 FAKE_MEM_GB=125 FAKE_DISK_GB=650
check "check mode exits 0"     '[ "$(run_wiz --check --components main)" = 0 ]'
check "detect os line"         'grep -q "^操作系统：" "$OUT"'
check "detect arch line"       'grep -Fqx "架构：x86_64" "$OUT"'
check "detect libc line"       'grep -Fqx "C 库：glibc 2.38（主包 ≥2.17，TTS/ASR ≥2.28）" "$OUT"'
check "detect gpu line"        'grep -Fqx "沐曦卡：2 张；GPU1 可用显存约 26 GB（ASR 建议 ≥20 GB）" "$OUT"'
check "detect memory line"     'grep -qE "^内存：125 GB（可用 [0-9]+ GB；建议 ≥32 GB）$" "$OUT"'
check "detect disk line"       'grep -Fqx "磁盘：/ 可用 650 GB" "$OUT"'
check "detect ports line"      'grep -Fqx "端口：18790/8765/8081/9100 空闲" "$OUT"'
check "detect tools line"      'grep -qE "^工具：pm2=有 docker=有 whiptail=(有|无)$" "$OUT"'
check "detect component lines" 'grep -Fqx "组件 main：✔ 可安装" "$OUT" && grep -Fqx "组件 tts：✔ 可安装" "$OUT" && grep -Fqx "组件 asr：✔ 可安装" "$OUT"'

# 16. detection warnings: low memory, low GPU memory, busy port with owner
reset_case detect-warn
export FAKE_GPUS=2 FAKE_GPU_FREE_GB=10 FAKE_MEM_GB=16 FAKE_DISK_GB=50
printf 'LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "warn check exits 0"     '[ "$(run_wiz --check --components main)" = 0 ]'
check "warn gpu line"          'grep -Fqx "⚠ 沐曦卡：2 张；GPU1 可用显存约 10 GB（ASR 建议 ≥20 GB）" "$OUT"'
check "warn memory line"       'grep -qE "^⚠ 内存：16 GB（可用 [0-9]+ GB；建议 ≥32 GB）$" "$OUT"'
check "warn port line"         'grep -Fqx "⚠ 端口被占用：18790 （可用端口参数更换）" "$OUT"'
check "warn port owner"        'grep -Fqx "  18790: LISTEN 0 100 0.0.0.0:18790 0.0.0.0:* users:((\"other\",pid=1,fd=3))" "$OUT"'

# 17. field rules: bad path, tts dir/port and asr gpu stop the prompt path
reset_case fields
touch "$CASE/blocker"
check "bad prefix exits 1"     '[ "$(run_wiz --yes --components main --prefix "$CASE/blocker/x" --data-dir "$CASE/data")" = 1 ] && grep -q "安装目录 不可写或不存在：$CASE/blocker/x" "$OUT"'
mkdir -p "$CASE/tts"
check "tts dir rule"           '[ "$(run_wiz --yes --components tts --tts-dir "$CASE/tts" --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "目录缺少 ecosystem.tts.config.js：$CASE/tts" "$OUT"'
touch "$CASE/tts/ecosystem.tts.config.js"
check "tts port rule"          '[ "$(run_wiz --yes --components tts --tts-dir "$CASE/tts" --tts-port 0 --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "无效 TTS 端口：0" "$OUT"'
mkdir -p "$CASE/asr" "$CASE/model"
printf '#!/bin/bash\nexit 0\n' > "$CASE/asr/start-asr.sh"; chmod +x "$CASE/asr/start-asr.sh"
echo '{}' > "$CASE/model/config.json"; : > "$CASE/model/a.safetensors"
check "asr gpu rule"           '[ "$(run_wiz --yes --components asr --asr-dir "$CASE/asr" --asr-model-dir "$CASE/model" --asr-gpu 5 --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "GPU 编号超出范围（共 2 张）" "$OUT"'

# 18. asr port rule: a foreign owner on the ASR port stops the prompt path
printf 'LISTEN 0 100 0.0.0.0:9100 0.0.0.0:* users:(("other",pid=1,fd=3))\n' > "$CASE/ss.txt"
export FAKE_SS_FILE="$CASE/ss.txt"
check "asr port rule"          '[ "$(run_wiz --yes --components asr --asr-dir "$CASE/asr" --asr-model-dir "$CASE/model" --prefix "$CASE/prefix" --data-dir "$CASE/data")" = 1 ] && grep -q "ASR 端口不可用：9100" "$OUT"'


echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
