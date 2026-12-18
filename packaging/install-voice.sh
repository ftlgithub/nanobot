#!/bin/bash
# Isolated PM2/systemd installer for the nanobot voice stack.
#
# Safe on hosts where PM2 already runs other applications:
#   - only ever starts/stops/deletes the apps it owns (checked by script path)
#   - never runs `pm2 save`, `pm2 resurrect`, `pm2 kill`, `pm2 delete all`,
#     `pm2 update` or `pm2 startup`
#   - boot persistence uses one dedicated systemd unit per app that runs
#     `pm2 start <ecosystem> --only <name>`, leaving dump.pm2 untouched
#     (same pattern as the Node-RED installer)
#
# Usage:
#   install-voice.sh <component> [install|uninstall|status]
#   components: gateway | tts | stt | asr | all | status
#
# Environment:
#   NANOBOT_PREFIX / NANOBOT_DATA_DIR    instance paths (auto-detected like nbctl.sh)
#   NANOBOT_GW_PORT / NANOBOT_WS_PORT    default 18790 / 8765
#   PM2_NS                              app name prefix (default nanobot)
#   TTS_DIR / STT_DIR / ASR_DIR          installed bundle dirs
#   TTS_HOST / STT_HOST                  set 0.0.0.0 to expose on the LAN (default loopback)
#   SYSTEMD=auto|yes|no                  create boot units (auto: root or sudo)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PM2_NS="${PM2_NS:-nanobot}"
GW_NAME="${PM2_NS}-gateway"
TTS_NAME="${TTS_NAME:-${PM2_NS}-tts}"
STT_NAME="${STT_NAME:-${PM2_NS}-stt}"
GW_PORT="${NANOBOT_GW_PORT:-18790}"
WS_PORT="${NANOBOT_WS_PORT:-8765}"
TTS_DIR="${TTS_DIR:-/opt/nanobot-tts-linux-x64-metax-v0.4.2}"
STT_DIR="${STT_DIR:-/opt/nanobot-stt}"
ASR_DIR="${ASR_DIR:-/opt/nanobot-asr-linux-x64-metax-v0.4.2}"
SYSTEMD="${SYSTEMD:-auto}"
UNIT_DIR="/etc/systemd/system"

info() { echo "==> $*"; }
warn() { echo "!!! $*" >&2; }
die() { echo "install-voice: $*" >&2; exit 1; }

need_pm2() { command -v pm2 >/dev/null 2>&1 || die "pm2 not found"; }
PM2_BIN="$(command -v pm2 2>/dev/null || true)"
NODE_BIN_DIR="$(dirname "$(command -v node 2>/dev/null || echo /usr/bin/node)")"

# ---------------------------------------------------------------- paths (same rules as nbctl.sh)
has_prefix() {
  local prefix="$1"
  [ -x "$prefix/python/bin/nanobot" ] && { [ -x "$prefix/python/bin/python" ] || [ -x "$prefix/python/bin/python3" ]; }
}

find_prefix() {
  if [ -n "${NANOBOT_PREFIX:-}" ]; then echo "$NANOBOT_PREFIX"; return; fi
  if has_prefix "$SCRIPT_DIR"; then echo "$SCRIPT_DIR"; return; fi
  local nb candidate resolved link
  nb="$(command -v nanobot 2>/dev/null || true)"
  if [ -n "$nb" ]; then
    resolved="$nb"
    while [ -L "$resolved" ]; do
      link="$(readlink "$resolved")"
      case "$link" in
        /*) resolved="$link" ;;
        *) resolved="$(cd "$(dirname "$resolved")" && pwd)/$link" ;;
      esac
    done
    candidate="$(dirname "$(dirname "$(dirname "$resolved")")")"
    if has_prefix "$candidate"; then echo "$candidate"; return; fi
  fi
  for candidate in "$HOME/nanobot-offline" "$HOME/dct-ai" /opt/nanobot-offline /opt/dct-ai; do
    if has_prefix "$candidate"; then echo "$candidate"; return; fi
  done
  echo "$HOME/nanobot-offline"
}

find_data_dir() {
  local prefix="$1" candidate
  if [ -n "${NANOBOT_DATA_DIR:-}" ]; then echo "$NANOBOT_DATA_DIR"; return; fi
  for candidate in "$prefix/data" "$HOME/nanobot-fresh" "$HOME/.nanobot"; do
    if [ -f "$candidate/config.json" ] || [ -d "$candidate/workspace" ]; then echo "$candidate"; return; fi
  done
  echo "$HOME/nanobot-fresh"
}

PREFIX="$(find_prefix)"
DATA_DIR="$(find_data_dir "$PREFIX")"
CFG="$DATA_DIR/config.json"
WS_DIR="$DATA_DIR/workspace"
ECO_DIR="$DATA_DIR/pm2"

# ---------------------------------------------------------------- pm2 helpers
pm2_app_exists() { pm2 describe "$1" >/dev/null 2>&1; }

# Print the script path PM2 runs for an app (empty when unknown).
pm2_app_script() {
  pm2 jlist 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
try:
    apps = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for a in apps:
    if a.get("name") == name:
        env = a.get("pm2_env") or {}
        print(env.get("pm_exec_path") or "")
        break
' "$1" 2>/dev/null || true
}

# Refuse to touch an app with the same name that we do not own.
guard_own_app() {
  local name="$1"; shift
  local script allowed ok=0
  pm2_app_exists "$name" || return 0
  script="$(pm2_app_script "$name")"
  for allowed in "$@"; do
    case "$script" in "$allowed"*) ok=1 ;; esac
  done
  if [ "$ok" != 1 ]; then
    die "PM2 已有同名应用 '$name'（script: ${script:-unknown}），不是本安装器创建的；请改名：PM2_NS / TTS_NAME / STT_NAME"
  fi
}

pm2_delete_own() {
  local name="$1"; shift
  guard_own_app "$name" "$@"
  if pm2_app_exists "$name"; then
    pm2 delete "$name" >/dev/null
    info "已从 PM2 删除 ${name}（其他应用未动）"
  fi
}

show_pm2_snapshot() {
  info "当前 PM2 应用列表（仅展示，不修改）："
  pm2 ls 2>/dev/null | sed -n '1,40p' || true
}

# ---------------------------------------------------------------- systemd units
can_systemd() {
  [ "$SYSTEMD" = "no" ] && return 1
  [ -d "$UNIT_DIR" ] || return 1
  if [ "$(id -u)" = 0 ]; then return 0; fi
  command -v sudo >/dev/null 2>&1
}

write_unit() {
  local name="$1" eco="$2" app="$3"; shift 3
  local unit="$UNIT_DIR/${name}.service" content extra=""
  local kv
  for kv in "$@"; do extra+="Environment=${kv}"$'\n'; done
  content="[Unit]
Description=nanobot voice stack: ${app} (isolated PM2 app)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
User=$(id -un)
Environment=HOME=${HOME}
Environment=PATH=${NODE_BIN_DIR}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
${extra}ExecStart=${PM2_BIN} start ${eco} --only ${app}

[Install]
WantedBy=multi-user.target
"
  info "写入 systemd 单元 ${unit}（只启动 ${app}，不触碰 dump.pm2）"
  if [ "$(id -u)" = 0 ]; then
    printf '%s' "$content" > "$unit"
    systemctl daemon-reload
    systemctl enable "$(basename "$unit")" >/dev/null
  else
    printf '%s' "$content" | sudo tee "$unit" >/dev/null
    sudo systemctl daemon-reload
    sudo systemctl enable "$(basename "$unit")" >/dev/null
  fi
}

remove_unit() {
  local name="$1"
  local unit="$UNIT_DIR/${name}.service"
  [ -f "$unit" ] || return 0
  info "移除 systemd 单元 $unit"
  if [ "$(id -u)" = 0 ]; then
    systemctl disable "${name}.service" >/dev/null 2>&1 || true
    rm -f "$unit"; systemctl daemon-reload
  else
    sudo systemctl disable "${name}.service" >/dev/null 2>&1 || true
    sudo rm -f "$unit"; sudo systemctl daemon-reload
  fi
}

# ---------------------------------------------------------------- gateway
gateway_install() {
  need_pm2
  has_prefix "$PREFIX" || die "不是有效的 nanobot 安装目录：${PREFIX}（可用 NANOBOT_PREFIX 指定）"
  local nb="$PREFIX/bin/nanobot"
  mkdir -p "$ECO_DIR"
  local eco="$ECO_DIR/ecosystem.nanobot.json"

  # Take over from the nbctl background daemon only if it is our own gateway.
  if ss -ltn 2>/dev/null | grep -qE ":(${GW_PORT}|${WS_PORT}) "; then
    if [ -x "$PREFIX/nbctl.sh" ]; then
      info "端口 $GW_PORT/$WS_PORT 已被占用，尝试停止现有网关守护进程"
      bash "$PREFIX/nbctl.sh" stop >/dev/null 2>&1 || true
      sleep 2
    fi
    if ss -ltn 2>/dev/null | grep -qE ":(${GW_PORT}|${WS_PORT}) "; then
      die "端口 $GW_PORT/$WS_PORT 仍被占用：ss -ltnp | grep -E ':(18790|8765)' 排查"
    fi
  fi

  guard_own_app "$GW_NAME" "$PREFIX"
  info "生成 PM2 配置 $eco"
  cat > "$eco" <<EOF
{
  "apps": [
    {
      "name": "${GW_NAME}",
      "script": "${nb}",
      "args": ["gateway", "--foreground", "--port", "${GW_PORT}", "--workspace", "${WS_DIR}", "--config", "${CFG}"],
      "cwd": "${DATA_DIR}",
      "interpreter": "none",
      "env": {
        "HOME": "${HOME}",
        "PATH": "${NODE_BIN_DIR}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
      },
      "autorestart": true,
      "max_restarts": 10,
      "min_uptime": "10s"
    }
  ]
}
EOF
  info "启动 ${GW_NAME}（只会新增/更新这一个应用）"
  pm2 start "$eco" --only "$GW_NAME" >/dev/null
  wait_gateway
  if can_systemd; then write_unit "$GW_NAME" "$eco" "$GW_NAME"; else warn "跳过 systemd 开机自启（非 root 且无 sudo，或 SYSTEMD=no）"; fi
  info "完成：网关已由 PM2 常驻（${GW_NAME}）"
}

wait_gateway() {
  local i
  for ((i = 0; i < 60; i++)); do
    if curl -s -m 2 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${GW_PORT}/health" | grep -q 200; then
      info "网关健康检查通过：http://127.0.0.1:${GW_PORT}/health"
      return 0
    fi
    sleep 2
  done
  pm2 logs "$GW_NAME" --lines 30 --nostream 2>/dev/null | tail -30
  die "网关未在 120 秒内就绪"
}

# ---------------------------------------------------------------- tts
tts_install() {
  need_pm2
  local eco="$TTS_DIR/ecosystem.tts.config.js"
  [ -f "$eco" ] || die "未找到 ${eco}（用 TTS_DIR 指定）"
  guard_own_app "$TTS_NAME" "$TTS_DIR"
  info "启动 ${TTS_NAME}（TTS，只操作该应用）"
  ( cd "$TTS_DIR" && TTS_NAME="$TTS_NAME" TTS_HOST="${TTS_HOST:-}" TTS_PORT="$TTS_PORT" \
      pm2 start "$eco" --only "$TTS_NAME" >/dev/null )
  if can_systemd; then
    write_unit "$TTS_NAME" "$eco" "$TTS_NAME" "TTS_NAME=${TTS_NAME}" "TTS_HOST=${TTS_HOST:-127.0.0.1}" "TTS_PORT=${TTS_PORT}"
  else
    warn "跳过 systemd 开机自启"
  fi
  info "完成：curl http://127.0.0.1:${TTS_PORT}/health"
}

# ---------------------------------------------------------------- stt
stt_bundle_dir() {
  local d
  for d in "$STT_DIR/linux-x64" "$STT_DIR"/*-x64; do
    [ -d "$d" ] && { echo "$d"; return; }
  done
  echo "$STT_DIR/linux-x64"
}

stt_install() {
  need_pm2
  local eco="$STT_DIR/ecosystem.stt.config.js" bdir
  [ -f "$eco" ] || die "未找到 ${eco}（用 STT_DIR 指定）"
  bdir="$(stt_bundle_dir)"
  [ -x "$bdir/bin/whisper-server" ] || die "未找到 whisper-server：$bdir/bin"
  guard_own_app "$STT_NAME" "$STT_DIR"
  # Adopt a legacy app only when its binary really is our bundle.
  if pm2_app_exists whisper-server && [ "$STT_NAME" != whisper-server ]; then
    case "$(pm2_app_script whisper-server)" in
      "$STT_DIR"*|"$bdir"*) pm2 delete whisper-server >/dev/null; info "已将旧应用 whisper-server 迁移为 $STT_NAME" ;;
      *) warn "存在其他项目的 whisper-server，保持不动" ;;
    esac
  fi
  info "启动 ${STT_NAME}（STT）"
  ( cd "$STT_DIR" && BUNDLE_DIR="$bdir" STT_NAME="$STT_NAME" STT_HOST="${STT_HOST:-}" \
      pm2 start "$eco" --only "$STT_NAME" >/dev/null )
  if can_systemd; then
    write_unit "$STT_NAME" "$eco" "$STT_NAME" \
      "BUNDLE_DIR=${bdir}" "STT_NAME=${STT_NAME}" "STT_HOST=${STT_HOST:-127.0.0.1}"
  fi
  info "完成：curl -X POST http://127.0.0.1:9090/audio/transcriptions -F file=@x.wav -F model=whisper-1"
}

# ---------------------------------------------------------------- asr
asr_install() {
  local ctl="$ASR_DIR/start-asr.sh"
  [ -x "$ctl" ] || die "未找到 ${ctl}（用 ASR_DIR 指定）"
  "$ctl" start
}

# ---------------------------------------------------------------- uninstall
uninstall_component() {
  local comp="$1"
  case "$comp" in
    gateway)
      need_pm2; pm2_delete_own "$GW_NAME" "$PREFIX"; remove_unit "$GW_NAME" ;;
    tts)
      need_pm2; pm2_delete_own "$TTS_NAME" "$TTS_DIR"; remove_unit "$TTS_NAME" ;;
    stt)
      need_pm2; pm2_delete_own "$STT_NAME" "$STT_DIR"; remove_unit "$STT_NAME" ;;
    asr)
      [ -x "$ASR_DIR/start-asr.sh" ] && "$ASR_DIR/start-asr.sh" stop || warn "未找到 $ASR_DIR/start-asr.sh" ;;
    *) die "未知组件：$comp" ;;
  esac
  info "卸载完成（${comp}）；程序文件与数据保留"
}

# ---------------------------------------------------------------- status
show_status() {
  show_pm2_snapshot
  if command -v docker >/dev/null 2>&1; then
    docker ps --filter name=qwen3-asr --format 'ASR container: {{.Names}} {{.Status}}' || true
  fi
  local p path code ws_host
  # The WS channel may bind to a specific interface, not loopback.
  ws_host="$(hostname -I 2>/dev/null | awk '{print $1}')"
  ws_host="${ws_host:-127.0.0.1}"
  for p in "$GW_PORT" "$WS_PORT" "$TTS_PORT" 9090 9100; do
    local host=127.0.0.1
    case "$p" in
      "$WS_PORT") path=/webui/bootstrap; host="$ws_host" ;;
      *) path=/health ;;
    esac
    code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "http://$host:$p$path" || true)"
    printf 'port %-5s http %s%s\n' "$p" "${code:-000}" "$( [ "${code:-000}" = 000 ] && echo '  (未监听)' || true)"
  done
  for u in "$UNIT_DIR/${GW_NAME}.service" "$UNIT_DIR/${TTS_NAME}.service" "$UNIT_DIR/${STT_NAME}.service"; do
    [ -f "$u" ] && echo "unit: $u ($(systemctl is-enabled "$(basename "$u")" 2>/dev/null || echo '?'))"
  done
}

# ---------------------------------------------------------------- main
action="${2:-install}"
case "${1:-}" in
  gateway|tts|stt|asr)
    case "$action" in
      install) "${1}_install" ;;
      uninstall) uninstall_component "$1" ;;
      status) show_status ;;
      *) die "未知动作：${action}（install|uninstall|status）" ;;
    esac
    ;;
  all)
    case "$action" in
      install) gateway_install; tts_install; stt_install; asr_install ;;
      uninstall) uninstall_component gateway; uninstall_component tts; uninstall_component stt; uninstall_component asr ;;
      *) die "all 只支持 install|uninstall" ;;
    esac
    ;;
  status|"")
    show_status
    ;;
  *)
    die "用法：$0 <gateway|tts|stt|asr|all|status> [install|uninstall|status]"
    ;;
esac
