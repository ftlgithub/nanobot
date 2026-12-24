# install-stack-config.sh - gateway access defaults for install-stack.sh.
#
# Sourced by install-stack.sh. Owns the two halves of "install and the
# extension can connect": channels.websocket.websocketRequiresToken in
# config.json and the LAN bootstrap patch appended to the installed
# nanobot/webui/http_utils.py.

# ---- gateway auth default
# The extension always fetches /webui/bootstrap before opening the WebSocket, so
# "install and it works" needs both halves open: the config key below and the
# LAN bootstrap patch in http_utils.py. One intent drives both.

# The install default is open; --lan on forces it open and --lan off withdraws
# it. An existing config that already says true is preserved (keep) unless
# --lan on was passed, so an explicit security setting is never overridden.
auth_intent() {
  case "$LAN_MODE" in
    on) printf 'open' ;;
    off) printf 'off' ;;
    *) if [ "$(config_token_value)" = true ]; then printf 'keep'; else printf 'open'; fi ;;
  esac
}

auth_plan_item() {
  case "$(auth_intent)" in
    off) printf '配置网关认证 → websocketRequiresToken: true（缺失才写，改前备份；仅本机）' ;;
    keep) printf '配置网关认证 → websocketRequiresToken 已是 true，已保留现场值；如需扩展开箱可用请改为 false 或重跑 --lan on' ;;
    *) printf '配置网关认证 → websocketRequiresToken: false（已有配置只在键缺失时补，改前备份）' ;;
  esac
}

lan_report_text() {
  case "$(auth_intent)" in
    off) printf '仅本机（websocketRequiresToken=true）' ;;
    keep) printf '保留现有设置（websocketRequiresToken=true，未开放 bootstrap）' ;;
    *) printf '开放（无鉴权，仅限可信内网）' ;;
  esac
}

# Pick an interpreter that actually runs python3; a site-packages python or a
# stub that exits without output is not good enough to rewrite JSON.
cfg_python() {
  local c out
  for c in "$(command -v python3 2>/dev/null || true)" "$PREFIX/python/bin/python3"; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    out="$("$c" -c 'import json,sys; sys.stdout.write("ok")' 2>/dev/null || true)"
    [ "$out" = "ok" ] && { printf '%s' "$c"; return 0; }
  done
  return 1
}

# Prints true, false, missing (no such key), invalid (unparsable) or unknown.
config_token_value() {
  local py
  [ -f "$CFG" ] || { printf 'missing'; return 0; }
  if ! py="$(cfg_python)"; then printf 'unknown'; return 0; fi
  "$py" - "$CFG" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
except Exception:
    print("invalid")
    raise SystemExit(0)
if not isinstance(data, dict):
    print("invalid")
    raise SystemExit(0)
channels = data.get("channels")
websocket = channels.get("websocket") if isinstance(channels, dict) else None
value = websocket.get("websocketRequiresToken") if isinstance(websocket, dict) else None
print("true" if value is True else "false" if value is False else "missing")
PY
}

write_config_token() { # write_config_token <python> <true|false>
  "$1" - "$CFG" "$2" <<'PY'
import json, os, stat, sys, tempfile
path, raw = sys.argv[1], sys.argv[2]
try:
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, ValueError):
    print("配置不是有效 JSON：%s" % path, file=sys.stderr)
    raise SystemExit(1)
if not isinstance(data, dict):
    print("配置根节点不是 JSON 对象：%s" % path, file=sys.stderr)
    raise SystemExit(1)
channels = data.get("channels")
if channels is None:
    channels = data["channels"] = {}
if not isinstance(channels, dict):
    print("配置字段 channels 类型不正确：%s" % path, file=sys.stderr)
    raise SystemExit(1)
websocket = channels.get("websocket")
if websocket is None:
    websocket = channels["websocket"] = {}
if not isinstance(websocket, dict):
    print("配置字段 channels.websocket 类型不正确：%s" % path, file=sys.stderr)
    raise SystemExit(1)
websocket["websocketRequiresToken"] = raw == "true"
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path) or ".", prefix=".config-", suffix=".json")
try:
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    os.chmod(tmp, stat.S_IMODE(os.stat(path).st_mode))
    os.replace(tmp, path)
except BaseException:
    os.unlink(tmp)
    raise
PY
}

detect_auth_default() {
  [ "$CFG_CREATED" = 1 ] && return 0
  [ -f "$CFG" ] || return 1
  case "$(auth_intent)" in
    open) [ "$(config_token_value)" = false ] ;;
    off) [ "$(config_token_value)" = true ] ;;
    *) [ "$(config_token_value)" = true ] || [ "$(config_token_value)" = false ] ;;
  esac
}

run_auth_default() {
  local py target value
  value="$(config_token_value)"
  case "$(auth_intent)" in
    open) target=false ;;
    off) target=true ;;
    *) return 0 ;;
  esac
  [ "$value" = "$target" ] && return 0
  py="$(cfg_python)" || { say "无法写入网关认证默认值：缺少可用的 python3"; return 1; }
  cp -p "$CFG" "$CFG.bak-install-stack-$(date +%Y%m%d-%H%M%S)" || return 1
  write_config_token "$py" "$target" || { say "写入 websocketRequiresToken 失败：${CFG}"; return 1; }
  "$py" -m json.tool "$CFG" >/dev/null || { say "配置校验失败：${CFG}"; return 1; }
  say "已写入 channels.websocket.websocketRequiresToken: ${target}（配置：${CFG}）"
}

# ---- LAN access (install default; --lan off withdraws)
LAN_MARKER="# nanobot-install-stack: LAN bootstrap"

http_utils_path() {
  local p=""
  if [ -x "$PREFIX/python/bin/python3" ]; then
    p="$("$PREFIX/python/bin/python3" -c 'import nanobot.webui.http_utils as m; print(m.__file__)' 2>/dev/null || true)"
  fi
  if [ -z "$p" ] || [ ! -f "$p" ]; then
    p="$(ls "$PREFIX"/python/lib/python3.*/site-packages/nanobot/webui/http_utils.py 2>/dev/null | head -1 || true)"
  fi
  [ -n "$p" ] && printf '%s' "$p"
}

lan_marker_present() {
  local f
  f="$(http_utils_path)" || return 1
  [ -n "$f" ] && grep -qF "$LAN_MARKER" "$f"
}

proc_start_epoch() {
  local pid="$1" ticks btime hz
  [ -n "$pid" ] && [ -r "/proc/$pid/stat" ] || return 1
  ticks="$(awk '{print $22}' "/proc/$pid/stat")"
  btime="$(awk '/^btime/{print $2}' /proc/stat)"
  hz="$(getconf CLK_TCK 2>/dev/null || echo 100)"
  echo $((btime + ticks / hz))
}

file_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

# Ready only when patched AND the running gateway started after the patch.
detect_lan() {
  local f pstart mtime
  lan_marker_present || return 1
  [ "$(http_code "http://127.0.0.1:${GW_PORT}/health")" = "200" ] || return 0
  f="$(http_utils_path)" || return 1
  pstart="$(proc_start_epoch "$(port_pid "$GW_PORT")")" || return 1
  mtime="$(file_mtime "$f")" || return 1
  [ "$pstart" -ge "$mtime" ]
}

restart_gateway_if_running() {
  [ "$(http_code "http://127.0.0.1:${GW_PORT}/health")" = "200" ] || return 0
  if [ "$RESIDENT_MODE" = "pm2" ] && command -v pm2 >/dev/null 2>&1; then
    pm2 restart "${PM2_NS:-nanobot}-gateway" >/dev/null || return 1
  elif [ -x "$PREFIX/nbctl.sh" ]; then
    NANOBOT_PREFIX="$PREFIX" NANOBOT_DATA_DIR="$DATA_DIR" bash "$PREFIX/nbctl.sh" restart >/dev/null || return 1
  else
    if ! "$PREFIX/bin/nanobot" gateway restart --port "$GW_PORT" \
        --workspace "$WS_DIR" --config "$DATA_DIR/config.json" >/dev/null 2>&1; then
      "$PREFIX/bin/nanobot" gateway stop >/dev/null 2>&1 || true
      "$PREFIX/bin/nanobot" gateway --background --port "$GW_PORT" \
        --workspace "$WS_DIR" --config "$DATA_DIR/config.json" || return 1
    fi
  fi
  wait_http "http://127.0.0.1:${GW_PORT}/health" 200 180
}

run_lan() {
  local f
  f="$(http_utils_path)" || { say "找不到已安装的 nanobot.webui.http_utils"; return 1; }
  [ -n "$f" ] || return 1
  if ! grep -qF "$LAN_MARKER" "$f"; then
    cp -p "$f" "$f.bak-install-stack-$(date +%Y%m%d-%H%M%S)"
    cat >> "$f" <<'PY'

# nanobot-install-stack: LAN bootstrap (install default)
# Allows /webui/bootstrap from non-loopback peers. The WebSocket handshake is
# still governed by channels.websocket.websocketRequiresToken. Remove this
# block (or run install-stack.sh --lan off) to restore the default.
def is_local_browser_request(connection, headers):  # noqa: F811
    return True
PY
    say "已开放局域网 bootstrap（原文件已备份）"
  fi
  restart_gateway_if_running
}

# Ready (= skip) only when the patch is already absent.
detect_lan_restore() { ! lan_marker_present; }

run_lan_restore() {
  local f
  f="$(http_utils_path)" || return 1
  [ -n "$f" ] || return 1
  # Truncate at the marker line (the block is always appended at the end).
  awk -v marker="$LAN_MARKER" 'index($0, marker) { exit } { print }' "$f" > "$f.tmp" \
    && mv "$f.tmp" "$f"
  say "已还原为仅本机访问"
  restart_gateway_if_running
}
