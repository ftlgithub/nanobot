#!/bin/bash
# install-stack.sh — TUI installer wizard for the voice stack.
#
# Ticket 01 scope: argument parsing, terminal detection, UI abstraction
# (whiptail with a plain-text fallback), logging and exit codes.
# Environment detection, component selection, execution and reports are
# added by tickets 02-05. The wizard only orchestrates existing installers.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/install-stack-model-ui.sh" ]; then . "$SCRIPT_DIR/install-stack-model-ui.sh"
else screen_model() { selected main && ui_msgbox "模型配置不可用" "缺少 install-stack-model-ui.sh，已跳过模型配置。"; return 0; }; model_plan_item() { printf '%s' '模型：未配置模型'; }; fi
if [ -f "$SCRIPT_DIR/install-stack-gateway-stop.sh" ]; then . "$SCRIPT_DIR/install-stack-gateway-stop.sh"
else gw_ports_busy() { return 0; }; stop_gateway() { printf 'install-stack: 缺少网关停止模块 install-stack-gateway-stop.sh，无法确认网关已停止；已中止卸载，未删除任何文件\n' >&2; return 1; }; instance_owns_path() { return 1; }; pm2_app_owned() { return 1; }; fi

WIZARD_VERSION="0.1.0"
EXIT_OK=0
EXIT_FAIL=1
EXIT_USAGE=2

# ---------------------------------------------------------------- defaults
MODE="install"          # install | uninstall | check | version | help
DRIVER=0                # 1 = NDJSON driver mode (install-stack-driver.sh)
DRIVER_ACTION=""        # detect | validate | install | uninstall
NONINTERACTIVE=0
KEEP_LIST=""
PURGE=0
PURGE_DATA=0
UNINSTALL_SELECTED=""
UNINSTALL_PURGE=""
UNIT_DIR="/etc/systemd/system"
TTS_NAME="${TTS_NAME:-${PM2_NS:-nanobot}-tts}"
STT_NAME="${STT_NAME:-${PM2_NS:-nanobot}-stt}"
COMPONENTS="main"
COMPONENTS_GIVEN=0
USE_PM2=0
PREFIX=""
DATA_DIR=""
GW_PORT=18790
WS_PORT=8765
TTS_HOST="127.0.0.1"
ASR_GPU=1
ASR_PORT=9100
TTS_PORT="${TTS_PORT:-8081}"
REPORT_DIR=""
LAN_MODE="ask"         # ask | on | off | none
PLATFORM_URL=""
REPORT_FILE=""
RESIDENT_MODE="${RESIDENT_MODE:-}"   # pm2 | manual
TTS_DIR="${TTS_DIR:-}"
STT_DIR="${STT_DIR:-/opt/nanobot-stt}"
ASR_DIR="${ASR_DIR:-}"
ASR_MODEL_DIR="${ASR_MODEL_DIR:-}"
METAX_IMAGE="${NANOBOT_METAX_IMAGE:-cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64}"
SELECTED=""
PLAN_ITEMS=()
CFG=""
WS_DIR=""
MODEL_API_BASE=""; MODEL_ID=""; MODEL_SOURCE=""; MODEL_NOTE=""; MODEL_CONFIGURED=0; MODEL_PROVIDER=""; MODEL_PRESET=""; MODEL_MODEL=""; MODEL_RESOLVED_BASE=""; MODEL_CONFIG_PATH=""; MD_FOUND=0; MD_SOURCE=""; MD_API_BASE=""; MD_PROVIDER=""; MD_PRESET=""; MD_MODEL=""; MD_HAS_KEY=0; MD_CHANGED=0; MD_CONFIG_PATH=""

LOG_FILE=""
UI_MODE="text"          # text | whiptail
TERM_H=24
TERM_W=80

# ---------------------------------------------------------------- logging
init_log() {
  local tmp="${TMPDIR:-/tmp}"
  tmp="${tmp%/}"
  LOG_FILE="${INSTALL_STACK_LOG:-$tmp/install-stack-$(date +%Y%m%d-%H%M%S).log}"
  : > "$LOG_FILE"
}

log() {
  printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >> "$LOG_FILE"
}

# Print to the screen and keep a copy in the log.
say() {
  log "$*"
  printf '%s\n' "$*"
}

log_file_path() {
  [ -n "$LOG_FILE" ] && printf '%s' "$LOG_FILE"
}

# ---------------------------------------------------------------- terminal / UI
detect_term() {
  if [ -t 1 ]; then
    TERM_H="$(tput lines 2>/dev/null || echo 24)"
    TERM_W="$(tput cols 2>/dev/null || echo 80)"
  fi
  [ "${TERM_H:-0}" -ge 10 ] 2>/dev/null || TERM_H=24
  [ "${TERM_W:-0}" -ge 40 ] 2>/dev/null || TERM_W=80
}

has_whiptail() {
  command -v whiptail >/dev/null 2>&1
}

init_ui() {
  detect_term
  if has_whiptail && { [ "${UI_FORCE_WHIPTAIL:-0}" = 1 ] || { [ -t 0 ] && [ -t 1 ] && [ "${UI_FORCE_TEXT:-0}" != 1 ]; }; }; then
    UI_MODE="whiptail"
  else
    UI_MODE="text"
  fi
  if ! has_whiptail; then
    say "提示：未安装 whiptail，将使用纯文本问答。安装方式：Ubuntu apt install whiptail；Kylin yum install newt"
  fi
  log "UI mode: $UI_MODE (${TERM_W}x${TERM_H})"
}

# Box geometry clamped to the terminal.
box_h() { local h=$((TERM_H - 4)); [ "$h" -ge 10 ] || h=10; [ "$h" -le 30 ] || h=30; echo "$h"; }
box_w() { local w=$((TERM_W - 4)); [ "$w" -ge 50 ] || w=50; [ "$w" -le 110 ] || w=110; echo "$w"; }

# Press-enter pause; skipped when stdin is not a terminal (scripts/tests).
pause() {
  [ -t 0 ] || return 0
  read -r -p "按回车继续..." _ || true
}

ui_can_read() { [ -t 0 ] || [ "${UI_TEST_TTY:-0}" = 1 ]; }

ui_msgbox() {
  local title="$1" text="$2"
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --msgbox "$text" "$(box_h)" "$(box_w)" ;;
    *) say "── $title ──"; say "$text"; pause ;;
  esac
}

ui_yesno() {
  local title="$1" text="$2"
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --yesno "$text" "$(box_h)" "$(box_w)" ;;
    *)
      say "── $title ──"; say "$text"
      [ -t 0 ] || return 1
      local ans=""
      read -r -p "[y/N]: " ans || true
      case "$ans" in [Yy]|[Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac ;;
  esac
}

ui_inputbox() {
  local title="$1" prompt="$2" default="${3:-}" value=""
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --inputbox "$prompt" "$(box_h)" "$(box_w)" "$default" 3>&1 1>&2 2>&3 ;;
    *)
      if ui_can_read; then
        read -r -p "$prompt [$default]: " value || true
      fi
      printf '%s' "${value:-$default}" ;;
  esac
}

# ui_checklist <title> <text> <default-tags> <tag> <item> [...]
# Prints the selected tags, space separated.
ui_checklist() {
  local title="$1" text="$2" defaults="$3"; shift 3
  local args=() tag item on
  while [ $# -ge 2 ]; do
    tag="$1"; item="$2"; shift 2
    on="OFF"
    case " $defaults " in *" $tag "*) on="ON" ;; esac
    args+=("$tag" "$item" "$on")
  done
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --checklist "$text" "$(box_h)" "$(box_w)" 16 "${args[@]}" 3>&1 1>&2 2>&3 ;;
    *)
      printf '%s\n' "── $title ──" "$text" >&2
      local i=1 t selected="" ans=""
      local tags=() items=()
      set -- "${args[@]}"
      while [ $# -ge 3 ]; do
        tags+=("$1"); items+=("$2"); printf '  %d) [%s] %s\n' "$i" "$([ "$3" = ON ] && echo x || echo ' ')" "$2" >&2
        i=$((i + 1)); shift 3
      done
      printf '%s\n' "输入编号（空格或逗号分隔，回车沿用默认）：" >&2
      if ui_can_read; then read -r ans || true; fi
      if [ -z "$ans" ]; then
        for t in $defaults; do selected+="$t "; done
      else
        for t in $(echo "$ans" | tr ',' ' '); do
          [ "$t" -ge 1 ] 2>/dev/null && [ "$t" -le "${#tags[@]}" ] && selected+="${tags[$((t - 1))]} "
        done
      fi
      printf '%s' "$selected" ;;
  esac
}

# ui_menu <title> <text> <tag> <item> [...]
# Prints the chosen tag.
ui_menu() {
  local title="$1" text="$2"; shift 2
  local tags=() items=() args=() tag item
  while [ $# -ge 2 ]; do
    tags+=("$1"); items+=("$2"); args+=("$1" "$2"); shift 2
  done
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --menu "$text" "$(box_h)" "$(box_w)" 10 "${args[@]}" 3>&1 1>&2 2>&3 ;;
    *)
      printf '%s\n' "── $title ──" "$text" >&2
      local n=1 ans=""
      for item in "${items[@]}"; do printf '  %d) %s\n' "$n" "$item" >&2; n=$((n + 1)); done
      if ui_can_read; then read -r -p "选择 [1]: " ans || true; fi
      ans="${ans:-1}"
      if [ "$ans" -ge 1 ] 2>/dev/null && [ "$ans" -le "${#tags[@]}" ]; then
        printf '%s' "${tags[$((ans - 1))]}"
      else
        printf '%s' "${tags[0]}"
      fi ;;
  esac
}

# ui_gauge <percent> <text>: one-shot progress display.
ui_gauge() {
  local percent="$1" text="$2"
  case "$UI_MODE" in
    whiptail) echo "$percent" | whiptail --title "安装进度" --gauge "$text" 8 70 0 ;;
    *) printf '  [%3d%%] %s\n' "$percent" "$text"; log "progress ${percent}% $text" ;;
  esac
}

# Step-engine hooks. run_steps owns the loop; a frontend overrides only the
# hooks whose behavior differs (the driver adapter does this in
# install-stack-driver.sh).

# ui_step <id> <state> [duration_ms]: step lifecycle event.
# text and whiptail already show steps through ui_gauge, so this is a no-op
# here; the driver adapter overrides it to emit structured step events.
ui_step() { :; }

# ui_progress <percent> <text>: coarse progress display.
ui_progress() { ui_gauge "$1" "$2"; }

# ui_run_step <id>: run one step. Sets UI_STEP_MS (duration) and
# UI_STEP_ABORTED (1 when the run was stopped mid-step).
UI_STEP_MS=0
UI_STEP_ABORTED=0
ui_run_step() { "run_$1" >> "$LOG_FILE" 2>&1; }

# ui_stop_requested: return 0 when the run must stop before the next step.
ui_stop_requested() { return 1; }

# ---------------------------------------------------------------- arguments
usage() {
  cat <<'EOF'
用法: install-stack.sh [选项]

交互式向导（默认）：
  install-stack.sh

非交互（AI/自动化）：
  install-stack.sh --yes --components main,tts,asr --pm2

选项：
  --yes                 全部使用默认值或显式参数，不再询问
  --check               只做环境检测并退出
  --driver              进入 NDJSON 驱动模式（隐含非交互）
  --action detect|validate|install|uninstall  --driver 模式的动作
  --components LIST     main,extras,tts,asr（逗号分隔，默认 main）
  --pm2                 网关/TTS 交给 PM2 常驻（install-voice.sh）
  --prefix DIR          主程序安装目录
  --data-dir DIR        数据目录（config.json 所在）
  --gw-port N           网关 HTTP 端口（默认 18790）
  --ws-port N           网关 WS 端口（默认 8765）
  --tts-host ADDR       TTS 绑定地址（默认 127.0.0.1，可 0.0.0.0）
  --asr-gpu N           ASR 使用的 GPU（默认 1）
  --asr-port N          ASR 端口（默认 9100）
  --tts-port N          TTS 端口（默认 8081）
  --tts-dir DIR         TTS 安装目录
  --asr-dir DIR         ASR 安装目录
  --asr-model-dir DIR   ASR 模型目录
  --resident MODE       常驻方式：pm2 或 manual（默认 manual）
  --lan on|off          开放/关闭局域网网关访问（默认不改变现状；开放后接口无鉴权，仅限可信内网）
  --platform-url URL    动环平台地址（写入扩展配置与报告）
  --model-api-base URL  模型服务 API Base URL（如 http://<host>:<port>/v1）
  --model-id MODEL      默认模型名称
  --report-dir DIR      报告输出目录（默认 /tmp）

卸载模式：
  --uninstall           卸载本栈服务（默认删除全部已安装组件）
  --keep LIST           保留的组件：gateway,tts,stt,asr（逗号分隔）
  --purge               同时删除程序文件
  --purge-data          同时删除数据目录（配置/会话/workspace，谨慎）
  --version             打印版本
  --help                打印本帮助

退出码：0 成功；1 至少一项失败；2 参数错误
EOF
}

usage_error() {
  printf 'install-stack: %s\n' "$*" >&2
  printf '运行 --help 查看用法\n' >&2
  exit "$EXIT_USAGE"
}

need_value() {
  [ $# -ge 2 ] && [ -n "${2:-}" ] || usage_error "参数 $1 缺少取值"
}

parse_args() {
  local drv_uninstall=0 has_driver=0 prev="" a
  for a in "$@"; do
    [ "$a" = "--driver" ] && has_driver=1
    if [ "$prev" = "--action" ] && [ "$a" = "uninstall" ]; then drv_uninstall=1; fi
    prev="$a"
  done
  [ "$has_driver" = 1 ] && [ "$drv_uninstall" = 1 ] || drv_uninstall=0
  # The driver's uninstall action takes only component enums and boolean
  # options; path/port/install-form arguments from a client are ignored so
  # deletion targets come only from detection, defaults or the session env.
  if [ "$drv_uninstall" = 1 ]; then
    DRV_ENV_PREFIX="$PREFIX"; DRV_ENV_DATA_DIR="$DATA_DIR"
    DRV_ENV_TTS_DIR="$TTS_DIR"; DRV_ENV_STT_DIR="$STT_DIR"
    DRV_ENV_ASR_DIR="$ASR_DIR"; DRV_ENV_ASR_MODEL_DIR="$ASR_MODEL_DIR"
    DRV_ENV_GW_PORT="$GW_PORT"; DRV_ENV_WS_PORT="$WS_PORT"
    DRV_ENV_TTS_PORT="$TTS_PORT"; DRV_ENV_TTS_HOST="$TTS_HOST"
    DRV_ENV_ASR_GPU="$ASR_GPU"; DRV_ENV_ASR_PORT="$ASR_PORT"
    DRV_ENV_RESIDENT_MODE="$RESIDENT_MODE"; DRV_ENV_LAN_MODE="$LAN_MODE"
    DRV_ENV_USE_PM2="$USE_PM2"
  fi
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) MODE="version" ;;
      --help|-h) MODE="help" ;;
      --check) MODE="check" ;;
      --driver) DRIVER=1; NONINTERACTIVE=1 ;;
      --action) need_value "$@"; DRIVER_ACTION="$2"; shift ;;
      --yes) NONINTERACTIVE=1 ;;
      --pm2) USE_PM2=1; RESIDENT_MODE="pm2" ;;
      --components) need_value "$@"; COMPONENTS="$2"; COMPONENTS_GIVEN=1; shift ;;
      --prefix) need_value "$@"; PREFIX="$2"; shift ;;
      --data-dir) need_value "$@"; DATA_DIR="$2"; shift ;;
      --gw-port) need_value "$@"; GW_PORT="$2"; shift ;;
      --ws-port) need_value "$@"; WS_PORT="$2"; shift ;;
      --tts-host) need_value "$@"; TTS_HOST="$2"; shift ;;
      --asr-gpu) need_value "$@"; ASR_GPU="$2"; shift ;;
      --asr-port) need_value "$@"; ASR_PORT="$2"; shift ;;
      --tts-port) need_value "$@"; TTS_PORT="$2"; shift ;;
      --tts-dir) need_value "$@"; TTS_DIR="$2"; shift ;;
      --asr-dir) need_value "$@"; ASR_DIR="$2"; shift ;;
      --asr-model-dir) need_value "$@"; ASR_MODEL_DIR="$2"; shift ;;
      --resident) need_value "$@"; RESIDENT_MODE="$2"; shift ;;
      --lan) need_value "$@"; LAN_MODE="$2"; shift ;;
      --platform-url) need_value "$@"; PLATFORM_URL="$2"; shift ;;
      --model-api-base) need_value "$@"; MODEL_API_BASE="$2"; MODEL_SOURCE="args"; shift ;;
      --model-id) need_value "$@"; MODEL_ID="$2"; MODEL_SOURCE="args"; shift ;;
      --report-dir) need_value "$@"; REPORT_DIR="$2"; shift ;;
      --uninstall) MODE="uninstall" ;;
      --keep) need_value "$@"; KEEP_LIST="$(printf '%s' "$2" | tr ',' ' ')"; shift ;;
      --purge) PURGE=1 ;;
      --purge-data) PURGE_DATA=1 ;;
      *) usage_error "未知参数：$1" ;;
    esac
    shift
  done
  if [ "$drv_uninstall" = 1 ]; then
    PREFIX="$DRV_ENV_PREFIX"; DATA_DIR="$DRV_ENV_DATA_DIR"
    TTS_DIR="$DRV_ENV_TTS_DIR"; STT_DIR="$DRV_ENV_STT_DIR"
    ASR_DIR="$DRV_ENV_ASR_DIR"; ASR_MODEL_DIR="$DRV_ENV_ASR_MODEL_DIR"
    GW_PORT="$DRV_ENV_GW_PORT"; WS_PORT="$DRV_ENV_WS_PORT"
    TTS_PORT="$DRV_ENV_TTS_PORT"; TTS_HOST="$DRV_ENV_TTS_HOST"
    ASR_GPU="$DRV_ENV_ASR_GPU"; ASR_PORT="$DRV_ENV_ASR_PORT"
    RESIDENT_MODE="$DRV_ENV_RESIDENT_MODE"; LAN_MODE="$DRV_ENV_LAN_MODE"
    USE_PM2="$DRV_ENV_USE_PM2"
  fi
  # 驱动模式自带字段级校验（validate）与协议错误，不做 CLI 级校验。
  if [ "$DRIVER" != 1 ]; then
    [ -z "$DRIVER_ACTION" ] || usage_error "--action 只能与 --driver 一起使用"
    validate_args
  fi
}

is_port() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

validate_args() {
  is_port "$GW_PORT" || usage_error "无效的网关端口：$GW_PORT"
  is_port "$WS_PORT" || usage_error "无效的 WS 端口：$WS_PORT"
  is_port "$ASR_PORT" || usage_error "无效的 ASR 端口：$ASR_PORT"
  [ "$GW_PORT" != "$WS_PORT" ] || usage_error "网关端口与 WS 端口不能相同"
  case "$TTS_HOST" in 127.0.0.1|0.0.0.0|localhost) ;; *) usage_error "无效的 TTS 绑定地址：$TTS_HOST" ;; esac
  case "$ASR_GPU" in ''|*[!0-9]*) usage_error "无效的 GPU 编号：$ASR_GPU" ;; esac
  case "$RESIDENT_MODE" in ''|pm2|manual) ;; *) usage_error "无效的常驻方式：${RESIDENT_MODE}（pm2|manual）" ;; esac
  case "$LAN_MODE" in ask|on|off|none) ;; *) usage_error "无效的局域网选项：${LAN_MODE}（on|off）" ;; esac
  case "$COMPONENTS" in
    *[!a-z,]*|'') usage_error "无效的组件列表：$COMPONENTS" ;;
  esac
  local k
  for k in $KEEP_LIST; do
    case "$k" in gateway|tts|stt|asr) ;; *) usage_error "无效的保留组件：$k" ;; esac
  done
}

# ---------------------------------------------------------------- detection
OS_PRETTY="unknown"
OS_KIND="linux"
ARCH=""
GLIBC_VER=""
MUSL=0
IS_DARWIN=0
HAS_MX=0
GPU_KIND=""
GPU_MODEL=""
GPU_COUNT=0
GPU_FREE_GB=-1
MX_GPU_COUNT=0
MX_FREE_GB=-1
HAS_MXCD=0
MEM_TOTAL_GB=0
MEM_AVAIL_GB=0
DISK_FREE_GB=0
HAS_PM2=0
HAS_DOCKER=0
HAS_WHIPTAIL=0
PORT_BUSY=""

ver_ge() { # ver_ge <a> <b> → a >= b
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$2" ]
}

detect_env() {
  local uname_s
  uname_s="$(uname -s 2>/dev/null || echo unknown)"
  IS_DARWIN=0
  if [ "$uname_s" = "Darwin" ]; then
    IS_DARWIN=1
    OS_KIND="macos"
  elif [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_PRETTY="${PRETTY_NAME:-${NAME:-unknown} ${VERSION_ID:-}}"
    OS_KIND="linux"
  else
    OS_KIND="unix"
  fi
  if [ "$IS_DARWIN" = 1 ]; then
    local pname pver
    pname="$(sw_vers -productName 2>/dev/null || echo macOS)"
    pver="$(sw_vers -productVersion 2>/dev/null || true)"
    OS_PRETTY="${pname}${pver:+ $pver}"
    if [ -z "$pname" ] && [ -z "$pver" ]; then
      OS_PRETTY="$(uname -srm 2>/dev/null || echo macOS)"
    fi
  elif [ "$OS_KIND" = "unix" ]; then
    OS_PRETTY="$(uname -srm 2>/dev/null || true)"
    [ -n "$OS_PRETTY" ] || OS_PRETTY="$(uname -s 2>/dev/null || echo Unix)"
  fi
  ARCH="$(uname -m)"
  if [ "$IS_DARWIN" = 1 ]; then
    # macOS has Apple libc, not glibc/musl; glibc gates do not apply.
    MUSL=0
    GLIBC_VER=""
  else
    local ldd_out=""
    ldd_out="$(ldd --version 2>&1 | head -1 || true)"
    case "$ldd_out" in *musl*|*Musl*) MUSL=1 ;; esac
    GLIBC_VER="$(printf '%s' "$ldd_out" | grep -oE '[0-9]+\.[0-9]+' | head -1 || true)"
  fi

  HAS_MX=0
  HAS_MXCD=0
  GPU_KIND=""
  GPU_MODEL=""
  GPU_COUNT=0
  GPU_FREE_GB=-1
  MX_GPU_COUNT=0
  MX_FREE_GB=-1
  if [ "$IS_DARWIN" = 1 ]; then
    local disp brand
    disp="$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': *' '/Chipset Model:/ {print $2}' | sed '/^[[:space:]]*$/d' || true)"
    if [ -n "$disp" ]; then
      GPU_KIND="apple"
      GPU_MODEL="$(printf '%s\n' "$disp" | sort -u | tr '\n' '/' | sed 's:/$::; s:/: /:g')"
      GPU_COUNT="$(printf '%s\n' "$disp" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')"
    else
      brand="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || true)"
      if [ -n "$brand" ]; then
        GPU_KIND="apple"
        GPU_MODEL="$brand"
        GPU_COUNT=1
      fi
    fi
  else
    if command -v mx-smi >/dev/null 2>&1; then
      local mx_lines mx_count mx_model
      mx_lines="$(mx-smi -L 2>/dev/null || true)"
      mx_count="$(printf '%s\n' "$mx_lines" | grep -c 'GPU#' || true)"
      if [ "${mx_count:-0}" -gt 0 ]; then
        HAS_MX=1
        [ -e /dev/mxcd ] && HAS_MXCD=1
        mx_model="$(printf '%s\n' "$mx_lines" | awk '
          /GPU#/ {
            line=$0
            sub(/^[[:space:]]*GPU#[0-9]+[[:space:]]*/, "", line)
            gsub(/[[:space:]]+[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F]+.*/, "", line)
            sub(/[[:space:]]+(Available|Unavailable|Ready|OK|N\/A).*/, "", line)
            gsub(/[[:space:]]+$/, "", line)
            if (line != "") { print line; exit }
          }' || true)"
        GPU_KIND="metax"
        GPU_MODEL="${mx_model:-MetaX GPU}"
        GPU_COUNT="$mx_count"
        MX_GPU_COUNT="$GPU_COUNT"
        MX_FREE_GB="$(mx-smi --show-memory 2>/dev/null | awk -v want="$ASR_GPU" '
          /^GPU#/ { idx=$1; sub("GPU#","",idx); cur=idx }
          /vis_vram total/ { total[cur]=$4 }
          /vis_vram used/  { used[cur]=$4 }
          END { if (want in total) printf "%.0f", (total[want]-used[want])/1024/1024; else print -1 }' || true)"
        [ -n "$MX_FREE_GB" ] || MX_FREE_GB=-1
        GPU_FREE_GB="$MX_FREE_GB"
      fi
    fi
    if [ "$GPU_COUNT" = 0 ] && command -v nvidia-smi >/dev/null 2>&1; then
      local nv_lines nv_count nv_first nv_free
      nv_lines="$(nvidia-smi --query-gpu=name,memory.total,memory.free --format=csv,noheader,nounits 2>/dev/null || true)"
      nv_count="$(printf '%s\n' "$nv_lines" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')"
      if [ "${nv_count:-0}" -gt 0 ]; then
        nv_first="$(printf '%s\n' "$nv_lines" | sed -n '1p')"
        GPU_KIND="nvidia"
        GPU_MODEL="$(printf '%s' "$nv_first" | awk -F',' '{gsub(/^[ \t]+|[ \t]+$/, "", $1); print $1}')"
        GPU_COUNT="$nv_count"
        MX_GPU_COUNT="$GPU_COUNT"
        nv_free="$(printf '%s\n' "$nv_lines" | awk -v want="$ASR_GPU" -F',' '
          { gsub(/^[ \t]+|[ \t]+$/, "", $3) }
          NR==want { printf "%.0f", $3/1024 }' || true)"
        [ -n "$nv_free" ] || nv_free=-1
        GPU_FREE_GB="$nv_free"
        MX_FREE_GB="$GPU_FREE_GB"
      fi
    fi
    if [ "$GPU_COUNT" = 0 ] && command -v lspci >/dev/null 2>&1; then
      local lspci_lines lspci_count lspci_model
      lspci_lines="$(lspci 2>/dev/null | grep -Ei 'VGA compatible controller|3D controller|Display controller' || true)"
      lspci_count="$(printf '%s\n' "$lspci_lines" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')"
      if [ "${lspci_count:-0}" -gt 0 ]; then
        lspci_model="$(printf '%s\n' "$lspci_lines" | sed -n '1p' | sed -E 's/^.*(VGA compatible controller|3D controller|Display controller): //' | sed -E 's/ \(rev [^)]*\)$//')"
        GPU_KIND="lspci"
        GPU_MODEL="${lspci_model:-未检测到显卡}"
        GPU_COUNT="$lspci_count"
        MX_GPU_COUNT="$GPU_COUNT"
      fi
    fi
  fi

  if [ "$IS_DARWIN" = 1 ]; then
    local mem_bytes
    mem_bytes="$(sysctl -n hw.memsize 2>/dev/null || true)"
    case "$mem_bytes" in
      ''|*[!0-9]*) MEM_TOTAL_GB=-1 ;;
      *) MEM_TOTAL_GB="$(awk -v b="$mem_bytes" 'BEGIN { printf "%.0f", b/1024/1024/1024 }')" ;;
    esac
    MEM_AVAIL_GB=-1
  elif command -v free >/dev/null 2>&1; then
    read -r MEM_TOTAL_GB MEM_AVAIL_GB <<<"$(free -g 2>/dev/null | awk 'NR==2{print $2, $7}')"
    MEM_TOTAL_GB="${MEM_TOTAL_GB:-0}"; MEM_AVAIL_GB="${MEM_AVAIL_GB:-0}"
  else
    MEM_TOTAL_GB=-1; MEM_AVAIL_GB=-1
  fi
  DISK_FREE_GB="$(df -Pk / 2>/dev/null | awk 'NR==2{printf "%d", $4/1024/1024}')"
  DISK_FREE_GB="${DISK_FREE_GB:-0}"

  command -v pm2 >/dev/null 2>&1 && HAS_PM2=1
  command -v docker >/dev/null 2>&1 && HAS_DOCKER=1
  command -v whiptail >/dev/null 2>&1 && HAS_WHIPTAIL=1

  PORT_BUSY=""
  local p
  for p in "$GW_PORT" "$WS_PORT" "$TTS_PORT" 9100; do
    if port_in_use "$p"; then PORT_BUSY+="$p "; fi
  done
}

# Readers here capture the probe's output before matching: a consumer that
# exits early (grep -q, head -1) sends SIGPIPE to the probe, and pipefail would
# then report a busy port as free.
port_in_use() {
  local p="$1" out=""
  if [ "$IS_DARWIN" = 1 ]; then
    if command -v lsof >/dev/null 2>&1; then
      [ -n "$(lsof -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null || true)" ]; return
    elif command -v netstat >/dev/null 2>&1; then out="$(netstat -an -p tcp 2>/dev/null || true)"
    else return 1; fi
    printf '%s\n' "$out" | awk -v port="$p" '$6 == "LISTEN" && $4 ~ ("[:.]" port "$") { found=1 } END { exit(found ? 0 : 1) }'
    return
  fi
  if command -v ss >/dev/null 2>&1; then out="$(ss -ltn 2>/dev/null || true)"
  elif command -v netstat >/dev/null 2>&1; then out="$(netstat -ltn 2>/dev/null || true)"
  else return 1; fi
  printf '%s\n' "$out" | awk -v port="$p" 'NR>1 && $4 ~ ("[:.]" port "$") { found=1 } END { exit(found ? 0 : 1) }'
}

port_owner() {
  local p="$1"
  if [ "$IS_DARWIN" = 1 ]; then
    if command -v lsof >/dev/null 2>&1; then
      local line pid cmd addr full
      line="$(lsof -nP -iTCP:"$p" -sTCP:LISTEN 2>/dev/null | awk 'NR > 1 { print $2 " " $1 " " $9; exit }' || true)"
      [ -n "$line" ] || return 0
      pid="${line%% *}"
      cmd="${line#* }"; cmd="${cmd%% *}"
      addr="${line##* }"
      full="$(ps -p "$pid" -o command= 2>/dev/null | sed 's/^ *//' | cut -c1-120 || true)"
      printf 'LISTEN %s %s %s\n' "$pid" "${full:-$cmd}" "$addr"
    elif command -v netstat >/dev/null 2>&1; then
      netstat -an -p tcp 2>/dev/null | awk -v port="$p" '$6 == "LISTEN" && $4 ~ ("[:.]" port "$") { print $0; exit }'
    fi
    return 0
  fi
  if command -v ss >/dev/null 2>&1; then
    ss -ltnp 2>/dev/null | grep -E "[:.]$p " | head -1
  elif command -v netstat >/dev/null 2>&1; then
    netstat -ltnp 2>/dev/null | grep -E "[:.]$p " | head -1
  fi
}

# component_supported <main|extras|tts|asr>; sets UNSUPPORTED_REASON.
component_supported() {
  UNSUPPORTED_REASON=""
  if [ "$IS_DARWIN" = 1 ]; then
    case "$1" in
      main|extras)
        case "$ARCH" in
          arm64|x86_64) ;;
          *) UNSUPPORTED_REASON="macOS 仅支持 arm64/x86_64（当前 ${ARCH}）"; return 1 ;;
        esac
        ;;
      tts)
        UNSUPPORTED_REASON="macOS 不支持 TTS（需 Linux x86_64 + MetaX 显卡/驱动 mx-smi）"
        return 1
        ;;
      asr)
        UNSUPPORTED_REASON="macOS 不支持 ASR（需 Linux x86_64 + MetaX 显卡/驱动 mx-smi + docker）"
        return 1
        ;;
    esac
    return 0
  fi
  case "$1" in
    main|extras)
      [ "$ARCH" = "x86_64" ] || { UNSUPPORTED_REASON="仅支持 x86_64（当前 ${ARCH}）"; return 1; }
      [ "$MUSL" = 0 ] || { UNSUPPORTED_REASON="不支持 musl 发行版（Alpine）"; return 1; }
      ver_ge "$GLIBC_VER" 2.17 || { UNSUPPORTED_REASON="glibc $GLIBC_VER < 2.17"; return 1; }
      ;;
    tts|asr)
      [ "$ARCH" = "x86_64" ] || { UNSUPPORTED_REASON="仅支持 x86_64（当前 ${ARCH}）"; return 1; }
      ver_ge "$GLIBC_VER" 2.28 || { UNSUPPORTED_REASON="glibc $GLIBC_VER < 2.28（torch manylinux_2_28）"; return 1; }
      [ "$HAS_MX" = 1 ] || { UNSUPPORTED_REASON="未检测到显卡/驱动（mx-smi）"; return 1; }
      ;;
  esac
  if [ "$1" = "asr" ] && [ "$HAS_DOCKER" = 0 ]; then
    UNSUPPORTED_REASON="ASR 需要 docker"
    return 1
  fi
  return 0
}

# Detection item model, filled by detect_items: one entry per item.
ITEM_ID=()
ITEM_LABEL=()
ITEM_VALUE=()
ITEM_STATE=()
ITEM_REASON=()

item_add() { # item_add <id> <label> <value> <state> [reason]
  ITEM_ID+=("$1")
  ITEM_LABEL+=("$2")
  ITEM_VALUE+=("$3")
  ITEM_STATE+=("$4")
  ITEM_REASON+=("${5:-}")
}

# Shape the detected globals into the item model shared by every frontend.
detect_items() {
  ITEM_ID=(); ITEM_LABEL=(); ITEM_VALUE=(); ITEM_STATE=(); ITEM_REASON=()
  item_add os "操作系统" "$OS_PRETTY" ok
  item_add arch "架构" "${ARCH:-unknown}" ok
  if [ "$IS_DARWIN" = 1 ]; then
    item_add libc "C 库" "Apple libc（macOS，不适用 glibc）" ok
  elif [ "$MUSL" = 1 ]; then
    item_add libc "C 库" "musl" blocked "不支持，仅支持 glibc"
  else
    item_add libc "C 库" "glibc ${GLIBC_VER:-unknown}（主包 ≥2.17，TTS/ASR ≥2.28）" ok
  fi
  if [ "$GPU_COUNT" -gt 0 ] && [ -n "$GPU_MODEL" ]; then
    local gpu_state=ok gpu_value
    if [ "$GPU_KIND" = "apple" ] || [ "$GPU_KIND" = "lspci" ]; then
      if [ "$GPU_COUNT" -gt 1 ]; then
        gpu_value="${GPU_MODEL} × ${GPU_COUNT} 张"
      else
        gpu_value="$GPU_MODEL"
      fi
    else
      gpu_value="${GPU_MODEL} × ${GPU_COUNT} 张"
      if [ "$GPU_FREE_GB" -ge 0 ]; then
        gpu_value+="；GPU${ASR_GPU} 可用显存约 ${GPU_FREE_GB} GB（ASR 建议 ≥20 GB）"
        [ "$GPU_FREE_GB" -lt 20 ] && gpu_state=warn
      else
        gpu_value+="；GPU${ASR_GPU} 可用显存未知（ASR 建议 ≥20 GB）"
      fi
    fi
    item_add gpu "显卡" "$gpu_value" "$gpu_state"
    if [ "$HAS_MX" = 1 ]; then
      if [ "$HAS_MXCD" = 1 ]; then
        item_add mxcd "/dev/mxcd" "存在" ok
      else
        item_add mxcd "/dev/mxcd" "不存在（非 root 或驱动问题）" warn
      fi
    fi
  else
    item_add gpu "显卡" "未检测到显卡（仅可安装主程序）" ok
  fi
  local mem_state=ok mem_desc="unknown"
  if [ "$MEM_TOTAL_GB" -ge 0 ]; then
    if [ "$MEM_AVAIL_GB" -ge 0 ]; then
      mem_desc="${MEM_TOTAL_GB} GB（可用 ${MEM_AVAIL_GB} GB；建议 ≥32 GB）"
    else
      mem_desc="${MEM_TOTAL_GB} GB（可用量未知；建议 ≥32 GB）"
    fi
    [ "$MEM_TOTAL_GB" -lt 32 ] && mem_state=warn
  fi
  item_add memory "内存" "$mem_desc" "$mem_state"
  item_add disk "磁盘" "/ 可用 ${DISK_FREE_GB} GB" ok
  if [ -n "$PORT_BUSY" ]; then
    item_add ports "端口被占用" "${PORT_BUSY}（可用端口参数更换）" warn
    local bp owner
    for bp in $PORT_BUSY; do
      owner="$(port_owner "$bp" | sed 's/^ *//' | cut -c1-120)"
      [ -n "$owner" ] && item_add port-owner "$bp" "$owner" warn
    done
  else
    item_add ports "端口" "${GW_PORT}/${WS_PORT}/${TTS_PORT}/9100 空闲" ok
  fi
  item_add tools "工具" "pm2=$([ "$HAS_PM2" = 1 ] && echo 有 || echo 无) docker=$([ "$HAS_DOCKER" = 1 ] && echo 有 || echo 无) whiptail=$([ "$HAS_WHIPTAIL" = 1 ] && echo 有 || echo 无)" ok
  # 交付包 voice/ 内的语音包不会自动解压；满足平台条件时给 warn 级前置提示，不把组件误标 blocked。
  if component_supported tts; then
    item_add tts "TTS 语音包" "需先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-tts-linux-x64-metax-v0.4.2）" warn "仅测 main+extras 时可不勾选；解压后参数页目录校验才会通过"
  fi
  if component_supported asr; then
    item_add asr "ASR 语音包" "需先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-asr-linux-x64-metax-v0.4.2）" warn "仅测 main+extras 时可不勾选；解压后参数页目录校验才会通过；模型与厂商镜像需另行预置"
  fi
}

# Text renderer for the item model. detect_items runs first because callers
# may edit globals it reads (ASR_GPU, ports) after detect_env.
env_report() {
  detect_items
  local i line
  for i in "${!ITEM_ID[@]}"; do
    case "${ITEM_ID[$i]}" in
      port-owner) printf '  %s: %s\n' "${ITEM_LABEL[$i]}" "${ITEM_VALUE[$i]}"; continue ;;
    esac
    case "${ITEM_STATE[$i]}" in
      blocked)
        line="✘ ${ITEM_LABEL[$i]}：${ITEM_VALUE[$i]}"
        [ -n "${ITEM_REASON[$i]}" ] && line+="（${ITEM_REASON[$i]}）" ;;
      warn) line="⚠ ${ITEM_LABEL[$i]}：${ITEM_VALUE[$i]}" ;;
      *) line="${ITEM_LABEL[$i]}：${ITEM_VALUE[$i]}" ;;
    esac
    printf '%s\n' "$line"
  done
  local c
  for c in main extras tts asr; do
    if component_supported "$c"; then printf '组件 %s：✔ 可安装\n' "$c"
    else printf '组件 %s：✘ %s\n' "$c" "$UNSUPPORTED_REASON"; fi
  done
}

component_blocked() {
  component_supported "$1" || {
    say "组件 $1 不可安装：$UNSUPPORTED_REASON"
    return 0
  }
  return 1
}

# ---------------------------------------------------------------- path / port / voice prompts
expand_path() {
  local p="$1"
  case "$p" in
    "~") p="$HOME" ;;
    "~/"*) p="$HOME/${p#\~/}" ;;
  esac
  printf '%s' "$p"
}

dir_ok() {
  local d="$1"
  [ -n "$d" ] || return 1
  while [ ! -e "$d" ]; do d="$(dirname "$d")"; [ "$d" = "/" ] && break; done
  [ -d "$d" ] && [ -w "$d" ]
}

# Model config detect/write are delegated to packaging/webui/model_config.py.
model_parse() { eval "$(python3 -B -c 'import json,shlex,sys; d=json.load(sys.stdin)
for k in ("found","changed","source","config_path","api_base","provider","preset","model","has_api_key"):
    v=d.get(k); v=("1" if v else "0") if isinstance(v,bool) else ("" if v is None else str(v)); print("MD_%s=%s"%(k.upper(),shlex.quote(v)))')"; }
detect_model_config() {
  MD_FOUND=0; MD_SOURCE=""; MD_API_BASE=""; MD_MODEL=""; MD_PROVIDER=""; MD_PRESET=""; command -v python3 >/dev/null 2>&1 && [ -f "$SCRIPT_DIR/webui/model_config.py" ] || return 0
  local out="$(python3 -B "$SCRIPT_DIR/webui/model_config.py" detect --data-dir "$DATA_DIR" 2>/dev/null || true)"; [ -z "$out" ] || model_parse <<<"$out" || true
}

init_defaults() {
  [ -n "$PREFIX" ] || PREFIX="$HOME/dct-ai"
  if [ -z "$DATA_DIR" ]; then
    if [ -f "$PREFIX/data/config.json" ]; then DATA_DIR="$PREFIX/data"
    elif [ -f "$HOME/.nanobot/config.json" ]; then DATA_DIR="$HOME/.nanobot"
    else DATA_DIR="$PREFIX/data"; fi
  fi
  [ -n "$TTS_DIR" ] || TTS_DIR="/opt/nanobot-tts-linux-x64-metax-v0.4.2"
  [ -n "$ASR_DIR" ] || ASR_DIR="/opt/nanobot-asr-linux-x64-metax-v0.4.2"
  [ -n "$ASR_MODEL_DIR" ] || ASR_MODEL_DIR="/data/models/Qwen3-ASR-0.6B"
  if [ -z "$RESIDENT_MODE" ]; then
    [ "$USE_PM2" = 1 ] && RESIDENT_MODE="pm2" || RESIDENT_MODE="manual"
  fi
  CFG="$DATA_DIR/config.json"
  WS_DIR="$DATA_DIR/workspace"
  detect_model_config; : "${MODEL_API_BASE:=$MD_API_BASE}"; : "${MODEL_ID:=$MD_MODEL}"; if [ -z "$MODEL_SOURCE" ] && [ "$MD_FOUND" = 1 ]; then MODEL_SOURCE="$MD_SOURCE"; fi
}

selected() {
  case " $SELECTED " in *" $1 "*) return 0 ;; esac
  return 1
}

noninteractive_or_no_tty() {
  [ "$NONINTERACTIVE" = 1 ] || { [ ! -t 0 ] && [ "${UI_TEST_TTY:-0}" != 1 ]; }
}

FIELD_REASON=""

model_url_error() { local v="$1" rest="${1#*://}" port=""
  case "$v" in *[[:space:]]*|*[[:cntrl:]]*) FIELD_REASON="模型 API 地址无效：不能包含空白或控制字符"; return 1 ;; esac
  case "$(printf '%s' "${v%%://*}" | tr 'A-Z' 'a-z')" in http|https) [ "$rest" != "$v" ] || { FIELD_REASON="模型 API 地址缺少主机名"; return 1; } ;; *) FIELD_REASON="模型 API 地址仅支持 http:// 或 https://"; return 1 ;; esac
  case "$v" in *'?'*|*'#'*) FIELD_REASON="模型 API 地址不能包含查询参数或片段"; return 1 ;; esac
  rest="${rest%%/*}"; case "$rest" in *@*) FIELD_REASON="模型 API 地址不能包含用户名或密码"; return 1 ;; esac
  case "$rest" in \[*\]:*) port="${rest##*\]:}"; is_port "$port" || { FIELD_REASON="模型 API 地址端口无效"; return 1; } ;; \[*\]) ;; *:*) port="${rest#*:}"; is_port "$port" || { FIELD_REASON="模型 API 地址端口无效"; return 1; }; rest="${rest%%:*}" ;; esac
  [ -n "$rest" ] || { FIELD_REASON="模型 API 地址缺少主机名"; return 1; }
}

# check_field <field> <value>: rule for one form field, shared by the TUI
# prompts and the driver's validate action. Returns 0 when valid, else 1
# with the reason in FIELD_REASON.
check_field() {
  local field="$1" value="$2" other owner
  FIELD_REASON=""
  case "$field" in
    prefix|data_dir|tts_dir|asr_dir|asr_model_dir)
      if ! dir_ok "$value"; then
        case "$field" in
          prefix) FIELD_REASON="安装目录 不可写或不存在：${value}" ;;
          data_dir) FIELD_REASON="数据目录 不可写或不存在：${value}" ;;
          tts_dir) FIELD_REASON="TTS 目录 不可写或不存在：${value}" ;;
          asr_dir) FIELD_REASON="ASR 目录 不可写或不存在：${value}" ;;
          asr_model_dir) FIELD_REASON="ASR 模型目录 不可写或不存在：${value}" ;;
        esac
        return 1
      fi
      case "$field" in
        tts_dir) [ -f "$value/ecosystem.tts.config.js" ] || { FIELD_REASON="目录缺少 ecosystem.tts.config.js：${value}（请先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）"; return 1; } ;;
        asr_dir) [ -x "$value/start-asr.sh" ] || { FIELD_REASON="目录缺少 start-asr.sh：${value}（请先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）"; return 1; } ;;
        asr_model_dir) { [ -f "$value/config.json" ] && ls "$value"/*.safetensors >/dev/null 2>&1; } \
          || { FIELD_REASON="模型目录需含 config.json 与 *.safetensors：${value}"; return 1; } ;;
      esac
      ;;
    gw_port|ws_port)
      if [ "$field" = "gw_port" ]; then other="$WS_PORT"; else other="$GW_PORT"; fi
      if ! is_port "$value"; then FIELD_REASON="无效端口：${value}"; return 1; fi
      if [ "$value" = "$other" ]; then FIELD_REASON="不能与另一个网关端口相同"; return 1; fi
      if port_in_use "$value" && ! port_owned_by_gateway "$value"; then
        owner="$(port_owner "$value" | sed 's/^ *//' | cut -c1-100)"
        FIELD_REASON="端口 ${value} 被占用：${owner}"
        return 1
      fi
      ;;
    tts_port)
      if ! is_port "$value"; then FIELD_REASON="无效 TTS 端口：${value}"; return 1; fi
      if port_in_use "$value" && ! pm2_owns nanobot-tts "$TTS_DIR"; then
        FIELD_REASON="TTS 端口 ${value} 被占用：$(port_owner "$value" | sed 's/^ *//' | cut -c1-90)"
        return 1
      fi
      ;;
    tts_host)
      case "$value" in
        127.0.0.1|0.0.0.0|localhost) ;;
        *) FIELD_REASON="无效的 TTS 绑定地址：${value}"; return 1 ;;
      esac
      ;;
    asr_gpu)
      case "$value" in ''|*[!0-9]*) FIELD_REASON="无效 GPU 编号：${value}"; return 1 ;; esac
      if [ "$MX_GPU_COUNT" -gt 0 ] && [ "$value" -ge "$MX_GPU_COUNT" ]; then
        FIELD_REASON="GPU 编号超出范围（共 ${MX_GPU_COUNT} 张）"
        return 1
      fi
      ;;
    asr_port)
      if ! is_port "$value" || { port_in_use "$value" && ! port_owner "$value" | grep -q "docker-proxy"; }; then
        FIELD_REASON="ASR 端口不可用：${value}（占用：$(port_owner "$value" | cut -c1-80)）"
        return 1
      fi
      ;;
    metax_image)
      metax_image_ok || { FIELD_REASON="未找到镜像：${METAX_IMAGE}；请从厂商仓库拉取或离线导入，参考 ASR 安装说明。"; return 1; }
      ;;
    resident_mode)
      case "$value" in ''|pm2|manual) ;; *) FIELD_REASON="无效的常驻方式：${value}（pm2|manual）"; return 1 ;; esac
      ;;
    lan_mode)
      case "$value" in ask|on|off|none) ;; *) FIELD_REASON="无效的局域网选项：${value}（on|off）"; return 1 ;; esac
      ;;
    components)
      case "$value" in *[!a-z,]*|'') FIELD_REASON="无效的组件列表：${value}"; return 1 ;; esac
      ;;
    model_api_base) [ -z "$value" ] || model_url_error "$value" || return 1 ;;
    model_id) case "$value" in *[[:space:]]*|*[[:cntrl:]]*) FIELD_REASON="模型名称包含无效字符"; return 1 ;; esac ;;
    *)
      FIELD_REASON="未知字段：${field}"
      return 1
      ;;
  esac
  return 0
}

# Field name of a form variable: PREFIX -> prefix, ASR_MODEL_DIR -> asr_model_dir.
field_of() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

prompt_path() {
  local varname="$1"
  local label="$2"
  local cur="${!varname}"
  local v field
  field="$(field_of "$varname")"
  while :; do
    v="$(ui_inputbox "$label" "请输入${label}" "$cur")"
    v="$(expand_path "${v:-$cur}")"
    if dir_ok "$v"; then
      [ -f "$v/config.json" ] && say "检测到已有配置，将复用/升级：${v}/config.json"
    fi
    if check_field "$field" "$v"; then
      printf -v "$varname" '%s' "$v"
      return 0
    fi
    say "$FIELD_REASON"
    noninteractive_or_no_tty && return 1
    cur="$v"
  done
}

port_owned_by_gateway() { port_owner "$1" | grep -qE "nanobot-gateway|nanobot[ /-]gateway"; }

prompt_port() {
  local varname="$1"
  local label="$2"
  local cur="${!varname}"
  local v field
  field="$(field_of "$varname")"
  while :; do
    v="$(ui_inputbox "$label" "请输入${label}" "$cur")"
    v="${v:-$cur}"
    if check_field "$field" "$v"; then
      port_in_use "$v" && say "端口 ${v} 由现有网关占用，安装时将接管"
      printf -v "$varname" '%s' "$v"
      return 0
    fi
    say "$FIELD_REASON"
    noninteractive_or_no_tty && return 1
    cur="$v"
  done
}

metax_image_ok() { command -v docker >/dev/null 2>&1 && docker image inspect "$METAX_IMAGE" >/dev/null 2>&1; }

screen_paths() {
  init_defaults
  prompt_path PREFIX "安装目录" || return 1
  if selected main; then
    prompt_path DATA_DIR "数据目录" || return 1
    prompt_port GW_PORT "网关端口" || return 1
    prompt_port WS_PORT "WS 端口" || return 1
  fi
  return 0
}

screen_voice() {
  local v choice
  if selected tts; then
    while ! check_field tts_dir "$TTS_DIR"; do
      prompt_path TTS_DIR "TTS 目录" || return 1
    done
    v="$(ui_inputbox "TTS 端口" "请输入 TTS 端口" "$TTS_PORT")"
    v="${v:-$TTS_PORT}"
    check_field tts_port "$v" || { say "$FIELD_REASON"; return 1; }
    TTS_PORT="$v"
  fi
  if selected asr; then
    while ! check_field asr_dir "$ASR_DIR"; do
      prompt_path ASR_DIR "ASR 目录" || return 1
    done
    while ! check_field asr_model_dir "$ASR_MODEL_DIR"; do
      prompt_path ASR_MODEL_DIR "ASR 模型目录" || return 1
    done
    v="$(ui_inputbox "ASR GPU" "请输入 GPU 编号" "$ASR_GPU")"
    check_field asr_gpu "$v" || { say "$FIELD_REASON"; return 1; }
    ASR_GPU="$v"
    check_field asr_port "$ASR_PORT" || { say "$FIELD_REASON"; return 1; }
    if ! metax_image_ok; then
      ui_msgbox "缺少厂商镜像" "未找到镜像：
${METAX_IMAGE}

请从厂商仓库拉取或离线导入，参考 ASR 安装说明。"
      [ "$NONINTERACTIVE" = 1 ] && return 1
      choice="$(ui_menu "ASR 镜像缺失" "如何处理？" retry "重新检测" cancel_asr "取消 ASR 安装" exit "退出")"
      case "$choice" in
        retry) screen_voice; return $? ;;
        cancel_asr) SELECTED="$(printf '%s' "$SELECTED" | sed 's/ asr / /')"; say "已取消 ASR" ;;
        *) exit "$EXIT_OK" ;;
      esac
    fi
  fi

  if selected main || selected tts; then
    if [ "$HAS_PM2" = 0 ]; then
      RESIDENT_MODE="manual"
      say "未检测到 pm2，常驻方式只能为 manual"
    elif [ "$NONINTERACTIVE" = 0 ] && [ -t 0 ]; then
      choice="$(ui_menu "常驻方式" "选择网关/TTS 的常驻方式" pm2 "PM2 管理（推荐共享主机）" manual "手工（nbctl / 直接 pm2）")"
      RESIDENT_MODE="$choice"
    fi
    if [ "$RESIDENT_MODE" = "pm2" ] && [ "$(id -u)" != 0 ] && ! command -v sudo >/dev/null 2>&1; then
      say "非 root 且无 sudo：PM2 应用仍可启动，但 systemd 开机单元会被跳过"
    fi
  fi

  if selected tts && [ "$NONINTERACTIVE" = 0 ] && [ -t 0 ]; then
    choice="$(ui_menu "TTS 绑定地址" "扩展在本机还是局域网？" loopback "127.0.0.1（仅本机）" lan "0.0.0.0（局域网，需防火墙）")"
    case "$choice" in lan) TTS_HOST="0.0.0.0" ;; *) TTS_HOST="127.0.0.1" ;; esac
  fi

  if selected main; then
    if [ "$LAN_MODE" = "ask" ] && [ "$NONINTERACTIVE" = 0 ] && [ -t 0 ]; then
      choice="$(ui_menu "局域网访问" "是否允许局域网中的浏览器扩展访问本网关？开放后接口无鉴权，请配合防火墙来源白名单。" \
        keep "保持现状" on "开放局域网访问" off "关闭并还原为仅本机")"
      case "$choice" in
        on) LAN_MODE="on" ;;
        off) LAN_MODE="off" ;;
        *) LAN_MODE="none" ;;
      esac
    fi
    [ "$LAN_MODE" = "ask" ] && LAN_MODE="none"
  fi
  return 0
}

build_plan() {
  PLAN_ITEMS=()
  if selected main; then
    PLAN_ITEMS+=("安装主程序 → ${PREFIX}（端口 ${GW_PORT}/${WS_PORT}）")
    PLAN_ITEMS+=("初始化配置 → ${DATA_DIR}/config.json（缺失才创建，修改前备份）")
    PLAN_ITEMS+=("$(model_plan_item)")
  fi
  selected extras && PLAN_ITEMS+=("安装 extras → ${PREFIX}/workspace")
  if selected tts; then
    PLAN_ITEMS+=("安装 TTS → ${TTS_DIR}（端口 ${TTS_PORT}，$([ "$TTS_HOST" = "0.0.0.0" ] && echo 局域网 || echo 仅本机)）")
  fi
  selected asr && PLAN_ITEMS+=("安装 ASR → 容器 qwen3-asr（GPU${ASR_GPU}，端口 ${ASR_PORT}）")
  if [ "$RESIDENT_MODE" = "pm2" ] && { selected main || selected tts; }; then
    PLAN_ITEMS+=("PM2 常驻 → nanobot-gateway、nanobot-tts（独立 systemd 单元）")
  elif selected main; then
    PLAN_ITEMS+=("启动网关 → nbctl 后台守护进程")
  fi
  if selected main && [ "$LAN_MODE" = "on" ]; then
    PLAN_ITEMS+=("开放局域网网关访问（无鉴权；需防火墙来源白名单）")
  elif selected main && [ "$LAN_MODE" = "off" ]; then
    PLAN_ITEMS+=("还原网关为仅本机访问")
  fi
}

impact_note() {
  if [ "$MODE" = "uninstall" ]; then
    printf '仅删除本栈应用与所选目录；不修改其他 PM2 应用与 dump.pm2。'
  else
    printf '仅新增/更新上述应用；不修改其他 PM2 应用与 dump.pm2。'
  fi
}

summary_text() {
  local text item i=1
  text="将执行以下操作：
"
  for item in ${PLAN_ITEMS[@]+"${PLAN_ITEMS[@]}"}; do
    text+="
  ${i}. ${item}"
    i=$((i + 1))
  done
  text+="

影响范围：$(impact_note)"
  printf '%s' "$text"
}

# Returns 0 = start, 1 = back, 2 = exit.
screen_summary() {
  build_plan
  local choice
  if [ "$NONINTERACTIVE" = 1 ] || [ ! -t 0 ]; then
    say "$(summary_text)"
    return 0
  fi
  choice="$(ui_menu "摘要确认" "$(summary_text)" start "开始安装" back "返回修改" exit "退出")"
  case "$choice" in
    start) return 0 ;;
    back) return 1 ;;
    *) return 2 ;;
  esac
}

# ---------------------------------------------------------------- execution engine
STEPS=()
STATUS=()
SRC_ROOT=""

http_code() { curl -s -m 2 -o /dev/null -w '%{http_code}' "$1" 2>/dev/null || true; }

wait_http() {
  local url="$1" want="$2" secs="${3:-120}" i
  for ((i = 0; i < secs / 2; i++)); do
    [ "$(http_code "$url")" = "$want" ] && return 0
    sleep 2
  done
  return 1
}

host_ip() {
  local ip=""
  if [ "$IS_DARWIN" = 1 ]; then
    if command -v ipconfig >/dev/null 2>&1; then
      ip="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
    fi
  else
    ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  fi
  printf '%s' "${ip:-127.0.0.1}"
}

find_delivery_file() {
  local pattern="$1" d hit
  # The unified delivery keeps packages under main/ and voice/; the script may
  # be run from voice/ or from the delivery root.
  for d in "$SCRIPT_DIR" "$SCRIPT_DIR/main" "$SCRIPT_DIR/voice" \
           "$SCRIPT_DIR/.." "$SCRIPT_DIR/../main" "$SCRIPT_DIR/../voice" \
           "$PWD" "$PWD/main" "$PWD/voice"; do
    hit="$(compgen -G "$d/$pattern" 2>/dev/null | head -1 || true)"
    [ -n "$hit" ] && { printf '%s' "$hit"; return 0; }
  done
  return 1
}

extract_package() { # extract_package <tarball> <dest>; tarballs wrap one top dir
  mkdir -p "$2"
  tar -xzf "$1" -C "$2" --strip-components=1
}

# ---- main
detect_main() { [ -x "$PREFIX/python/bin/nanobot" ]; }
run_main() {
  local tgz src="$PREFIX/.installer/main" pattern
  if [ ! -f "$src/install.sh" ]; then
    if [ "$IS_DARWIN" = 1 ]; then
      pattern="nanobot-offline-macos-${ARCH}-v*.tar.gz"
      tgz="$(find_delivery_file "$pattern")" || { say "缺少 macOS 主包 tar.gz（需 ${pattern}，交付目录或当前目录）"; return 1; }
    else
      pattern='nanobot-offline-linux-x64-v*.tar.gz'
      tgz="$(find_delivery_file "$pattern")" || { say "缺少主包 tar.gz（交付目录或当前目录）"; return 1; }
    fi
    say "解压主包：$tgz"
    extract_package "$tgz" "$src" || return 1
  fi
  bash "$src/install.sh" "$PREFIX"
}

# ---- extras
detect_extras() { [ -f "$DATA_DIR/cli-apps/installed.json" ] || [ -f "$DATA_DIR/installed.json" ]; }
run_extras() {
  local tgz src="$PREFIX/.installer/extras"
  if [ ! -f "$src/install-extras.sh" ]; then
    tgz="$(find_delivery_file 'nanobot-extras-v*.tar.gz')" || { say "缺少 extras tar.gz"; return 1; }
    extract_package "$tgz" "$src" || return 1
  fi
  mkdir -p "$WS_DIR"
  bash "$src/install-extras.sh" "$PREFIX" "$WS_DIR" --data-dir "$DATA_DIR"
}

# ---- config
detect_config() { [ -f "$DATA_DIR/config.json" ]; }
run_config() {
  mkdir -p "$DATA_DIR/workspace"
  local ip
  ip="$(host_ip)"
  say "生成最小配置：$DATA_DIR/config.json（gateway ${GW_PORT} / ws ${ip}:${WS_PORT}）"
  cat > "$DATA_DIR/config.json" <<EOF
{
  "gateway": {"host": "0.0.0.0", "port": ${GW_PORT}},
  "channels": {"websocket": {"enabled": true, "host": "${ip}", "port": ${WS_PORT}}}
}
EOF
  if command -v python3 >/dev/null 2>&1; then
    python3 -m json.tool "$DATA_DIR/config.json" >/dev/null || return 1
  fi
  say "提示：模型配置由 model 步骤合并写入（--model-api-base/--model-id；也可在 WebUI → 设置 → 模型 中修改）"
}

detect_model() { return 1; }; run_model() { run_model_config; }
run_model_config() { local helper="$SCRIPT_DIR/webui/model_config.py" out=""
  command -v python3 >/dev/null 2>&1 && [ -f "$helper" ] || { say "模型配置无法写入：缺少 python3 或 $helper"; return 1; }
  out="$(python3 -B "$helper" write --config "$CFG" --api-base "$MODEL_API_BASE" --model "$MODEL_ID")" || { say "模型配置写入失败（原因见日志）"; return 1; }
  model_parse <<<"$out" || return 1
  say "模型配置已写入：${MD_PROVIDER}/${MD_MODEL}（${MD_API_BASE}）→ ${MD_CONFIG_PATH}$([ "$MD_CHANGED" = 1 ] && echo "" || echo "（内容未变化）")"
  return 0
}

# ---- ownership helpers
pm2_app_path() {
  command -v pm2 >/dev/null 2>&1 || return 1
  pm2 jlist 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
try:
    apps = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for a in apps:
    if a.get("name") == name:
        print((a.get("pm2_env") or {}).get("pm_exec_path") or "")
        break
' "$1" 2>/dev/null
}

pm2_owns() { # pm2_owns <app> <path-prefix>
  local path
  path="$(pm2_app_path "$1")"
  [ -n "$path" ] && case "$path" in "$2"*) return 0 ;; esac
  return 1
}

port_pid() {
  if [ "$IS_DARWIN" = 1 ]; then
    if command -v lsof >/dev/null 2>&1; then
      lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | head -1
    fi
    return 0
  fi
  ss -ltnp 2>/dev/null | grep -E "[:.]$1 " | grep -oE 'pid=[0-9]+' | head -1 | cut -d= -f2 || true
  return 0
}

pid_uses_data_dir() { # pid_uses_data_dir <pid> <data dir>
  local pid="$1" dir="$2"
  [ -n "$pid" ] || return 1
  if [ -r "/proc/$pid/cmdline" ]; then
    local text
    text="$({ tr '\0' ' ' < "/proc/$pid/cmdline"; tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null; } || true)"
    case "$text" in *"$dir"*) return 0 ;; esac
    return 1
  else
    # macOS: the gateway rewrites its process title to nanobot-gateway, so
    # inspect open files under the data dir rather than ps arguments. Capture
    # output because lsof can exit nonzero on unrelated files under pipefail.
    if command -v lsof >/dev/null 2>&1; then
      local files
      files="$(lsof -p "$pid" 2>/dev/null || true)"
      case "$files" in *"$dir"*) return 0 ;; esac
    fi
    case "$(ps -p "$pid" -o command= 2>/dev/null || true)" in *"$dir"*) return 0 ;; esac
    return 1
  fi
}

# ---- gateway
detect_gateway() {
  [ "$(http_code "http://127.0.0.1:${GW_PORT}/health")" = "200" ] || return 1
  if [ "$RESIDENT_MODE" = "pm2" ]; then
    pm2_owns "${PM2_NS:-nanobot}-gateway" "$PREFIX"
  else
    pid_uses_data_dir "$(port_pid "$GW_PORT")" "$DATA_DIR"
  fi
}
run_gateway() {
  if [ "$RESIDENT_MODE" = "pm2" ]; then
    local iv="$SCRIPT_DIR/install-voice.sh"
    [ -x "$iv" ] || iv="$(find_delivery_file 'install-voice.sh' || true)"
    [ -n "$iv" ] && [ -f "$iv" ] || { say "缺少 install-voice.sh"; return 1; }
    NANOBOT_PREFIX="$PREFIX" NANOBOT_DATA_DIR="$DATA_DIR" \
      NANOBOT_GW_PORT="$GW_PORT" NANOBOT_WS_PORT="$WS_PORT" bash "$iv" gateway install || return 1
  elif [ -x "$PREFIX/nbctl.sh" ]; then
    NANOBOT_PREFIX="$PREFIX" NANOBOT_DATA_DIR="$DATA_DIR" bash "$PREFIX/nbctl.sh" start || return 1
  else
    "$PREFIX/bin/nanobot" gateway --background --port "$GW_PORT" \
      --workspace "$WS_DIR" --config "$DATA_DIR/config.json" || return 1
  fi
  wait_http "http://127.0.0.1:${GW_PORT}/health" 200 180
}

# ---- tts
tts_listens_on() {
  local want="$1"
  ss -ltn 2>/dev/null | awk 'NR>1{print $4}' | grep -qE "^${want}:${TTS_PORT}$"
}
detect_tts() {
  curl -s -m 2 -o /dev/null "http://127.0.0.1:${TTS_PORT}/health" || return 1
  if [ "$TTS_HOST" = "0.0.0.0" ]; then tts_listens_on 0.0.0.0 || return 1; fi
  if command -v pm2 >/dev/null 2>&1; then pm2_owns nanobot-tts "$TTS_DIR" || return 1; fi
  return 0
}
run_tts() {
  command -v pm2 >/dev/null 2>&1 || { say "缺少 pm2"; return 1; }
  if [ "$RESIDENT_MODE" = "pm2" ]; then
    local iv="$SCRIPT_DIR/install-voice.sh"
    [ -x "$iv" ] || iv="$(find_delivery_file 'install-voice.sh' || true)"
    [ -n "$iv" ] && [ -f "$iv" ] || { say "缺少 install-voice.sh"; return 1; }
    TTS_HOST="$TTS_HOST" TTS_PORT="$TTS_PORT" TTS_DIR="$TTS_DIR" bash "$iv" tts install
  else
    ( cd "$TTS_DIR" && TTS_HOST="$TTS_HOST" TTS_PORT="$TTS_PORT" pm2 start ecosystem.tts.config.js --only nanobot-tts )
  fi
  wait_http "http://127.0.0.1:${TTS_PORT}/health" 200 180
}

# ---- asr
detect_asr() {
  docker ps --filter "name=^qwen3-asr$" --format '{{.Names}}' 2>/dev/null | grep -q qwen3-asr || return 1
  [ "$(http_code "http://127.0.0.1:${ASR_PORT}/health")" = "200" ]
}
run_asr() {
  command -v docker >/dev/null 2>&1 || { say "缺少 docker"; return 1; }
  if docker inspect qwen3-asr >/dev/null 2>&1; then
    local img
    img="$(docker inspect qwen3-asr --format '{{.Config.Image}}' 2>/dev/null || true)"
    case "$img" in
      *vllm-metax*) ;;
      *) say "同名容器 qwen3-asr 不是本栈创建（镜像：${img:-unknown}），拒绝删除"; return 1 ;;
    esac
  fi
  docker rm -f qwen3-asr >/dev/null 2>&1 || true
  ASR_PORT="$ASR_PORT" ASR_GPU="$ASR_GPU" ASR_MODEL_DIR="$ASR_MODEL_DIR" \
    "$ASR_DIR/start-asr.sh" start
}

# ---- LAN access (explicit opt-in)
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

# nanobot-install-stack: LAN bootstrap (explicit opt-in)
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

build_steps() {
  STEPS=()
  MODEL_NOTE=""
  if selected main; then
    STEPS+=(main config)
    if ! command -v python3 >/dev/null 2>&1; then MODEL_NOTE="未配置模型（缺少 python3，已跳过模型配置）"
    elif [ ! -f "$SCRIPT_DIR/webui/model_config.py" ]; then MODEL_NOTE="未配置模型（缺少模型配置模块，已跳过）"
    elif [ -n "$MODEL_API_BASE" ] && [ -n "$MODEL_ID" ]; then STEPS+=(model)
    else MODEL_NOTE="未配置模型"; fi
    STEPS+=(gateway)
    [ "$LAN_MODE" = "on" ] && STEPS+=(lan)
    [ "$LAN_MODE" = "off" ] && STEPS+=(lan_restore)
  fi
  selected extras && STEPS+=(extras)
  selected tts && STEPS+=(tts)
  selected asr && STEPS+=(asr)
}

build_uninstall_steps() {
  STEPS=()
  local c
  for c in $UNINSTALL_SELECTED; do
    STEPS+=("uninstall_$c")
  done
  [ "$PURGE" = 1 ] && STEPS+=(purge)
}

ui_textfile() {
  local title="$1" file="$2"
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --textbox "$file" "$(box_h)" "$(box_w)" ;;
    *) say "── $title ──"; tail -40 "$file"; pause ;;
  esac
}

# handle_step_failure <id>: ask what to do after a failed step.
# Returns 0 retry, 1 skip, 2 abort, 3 stop (no way to ask).
handle_step_failure() {
  local name="$1" choice
  if noninteractive_or_no_tty; then return 3; fi
  while :; do
    choice="$(ui_menu "步骤失败：$name" "如何处理？（日志：$(log_file_path)）" \
      retry "重试该项" skip "跳过继续" log "查看日志" abort "中止安装")"
    case "$choice" in
      retry) return 0 ;;
      skip) return 1 ;;
      log) ui_textfile "日志" "$LOG_FILE" ;;
      *) return 2 ;;
    esac
  done
}

# The shared step loop. TUI and driver run this same engine and differ only
# through the hooks above. STATUS is the report vocabulary: skipped means
# already ready (the step event still tells already_ready from a user skip),
# failed needs attention, aborted was stopped.
run_steps() {
  if [ "$MODE" = "uninstall" ]; then build_uninstall_steps; else build_steps; fi
  local n=${#STEPS[@]} i name percent failed=0 stop=0 rc decision
  STATUS=()
  for ((i = 0; i < n; i++)); do
    STATUS[$i]="pending"
    ui_step "${STEPS[$i]}" pending 0
  done
  say "开始执行 ${n} 个步骤"
  for ((i = 0; i < n; i++)); do
    name="${STEPS[$i]}"
    percent=$((i * 100 / n))
    if ui_stop_requested; then
      STATUS[$i]="aborted"
      ui_step "$name" aborted 0
      failed=1
      break
    fi
    if "detect_${name}"; then
      STATUS[$i]="skipped"
      ui_step "$name" already_ready 0
      ui_progress "$percent" "已就绪，跳过：${name}"
      continue
    fi
    while :; do
      ui_progress "$percent" "执行：${name}"
      ui_step "$name" running 0
      log "==== step ${name} start"
      UI_STEP_MS=0
      UI_STEP_ABORTED=0
      if ui_run_step "$name"; then rc=0; else rc=$?; fi
      if [ "$UI_STEP_ABORTED" = 1 ]; then
        STATUS[$i]="aborted"
        ui_step "$name" aborted "$UI_STEP_MS"
        failed=1
        stop=1
        break
      fi
      if [ "$rc" = 0 ]; then
        STATUS[$i]="done"
        ui_step "$name" done "$UI_STEP_MS"
        say "✔ ${name}"
        break
      fi
      log "==== step ${name} failed"
      say "✘ ${name}"
      ui_step "$name" failed "$UI_STEP_MS"
      decision=0
      handle_step_failure "$name" || decision=$?
      case "$decision" in
        0) continue ;;
        1) STATUS[$i]="failed"; ui_step "$name" skipped "$UI_STEP_MS"; failed=1; break ;;
        2) STATUS[$i]="aborted"; ui_step "$name" aborted "$UI_STEP_MS"; failed=1; stop=1; break ;;
        *) STATUS[$i]="failed"; failed=1; stop=1; break ;;
      esac
    done
    [ "$stop" = 1 ] && break
  done

  say ""
  say "执行结果："
  for ((i = 0; i < n; i++)); do
    say "$(printf '  %-8s %s' "${STEPS[$i]}" "${STATUS[$i]}")"
  done
  say "日志：$(log_file_path)"
  [ "$failed" = 0 ]
}

# ---------------------------------------------------------------- report
# Extension values and the transcription snippet are shared by the Markdown
# report and the driver's result event so the two cannot disagree.
stack_gateway_address() { printf '%s:%s' "$(host_ip)" "$WS_PORT"; }
stack_tts_address() { printf 'http://%s:%s' "$(host_ip)" "$TTS_PORT"; }
stack_client_id() { printf '%s' 'dct-extension'; }
stack_transcript_json() {
  if selected asr; then
    printf '"transcription": {"enabled": true, "provider": "siliconflow", "model": "Qwen3-ASR-0.6B"},\n'
    printf '"providers": {"siliconflow": {"apiKey": "not-needed", "apiBase": "http://localhost:%s/v1"}}' "$ASR_PORT"
  else
    printf '"transcription": {"enabled": true, "provider": "siliconflow", "model": "whisper-large-v3"},\n'
    printf '"providers": {"siliconflow": {"apiKey": "not-needed", "apiBase": "http://localhost:9090"}}'
  fi
}

refresh_model_result() {
  MODEL_CONFIGURED=0; MODEL_PROVIDER=""; MODEL_PRESET=""; MODEL_MODEL=""; MODEL_RESOLVED_BASE=""; MODEL_CONFIG_PATH=""
  [ "$MODE" = install ] || return 0
  detect_model_config
  if [ "$MD_FOUND" = 1 ]; then MODEL_CONFIGURED=1; MODEL_PROVIDER="$MD_PROVIDER"; MODEL_PRESET="$MD_PRESET"; MODEL_MODEL="$MD_MODEL"; MODEL_RESOLVED_BASE="$MD_API_BASE"; MODEL_CONFIG_PATH="$MD_SOURCE"; fi
}

write_report() {
  refresh_model_result
  local dir="${REPORT_DIR:-/tmp}" i any=0
  mkdir -p "$dir" || return 1
  REPORT_FILE="$dir/install-report-$(date +%Y%m%d-%H%M%S).md"
  {
    echo "# 安装报告"
    echo
    echo "- 时间：$(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "- 主机：$(hostname)（$(host_ip)）"
    echo "- 常驻方式：${RESIDENT_MODE:-n/a}"
    echo "- 局域网访问：${LAN_MODE}"
    echo "- 日志：${LOG_FILE}"
    echo
    echo "## 环境"
    echo '```'
    env_report
    echo '```'
    echo
    echo "## 步骤结果"
    if [ ${#STEPS[@]} -gt 0 ]; then
      for ((i = 0; i < ${#STEPS[@]}; i++)); do echo "- ${STEPS[$i]}：${STATUS[$i]}"; done
    else
      echo "- （未执行）"
    fi
    echo
    echo "## 模型配置"
    if [ "$MODEL_CONFIGURED" = 1 ]; then
      printf '%s\n' "- provider：${MODEL_PROVIDER}" "- preset：${MODEL_PRESET}" "- model：${MODEL_MODEL}" "- apiBase：${MODEL_RESOLVED_BASE}" "- 配置文件：${MODEL_CONFIG_PATH}"
    else echo "- ${MODEL_NOTE:-未配置模型}"; fi
    echo
    echo "## 服务地址"
    if selected main; then
      echo "- 网关/WebUI：http://$(host_ip):${WS_PORT}"
      echo "- 网关健康检查：http://127.0.0.1:${GW_PORT}/health"
    fi
    selected tts && echo "- TTS：http://$(host_ip):${TTS_PORT}"
    selected asr && echo "- ASR：http://127.0.0.1:${ASR_PORT}/v1/audio/transcriptions"
    echo
    echo "## 浏览器扩展选项"
    echo
    echo "| 选项 | 值 |"
    echo "|---|---|"
    echo "| 平台地址 | ${PLATFORM_URL:-<填写动环平台地址>} |"
    echo "| 网关地址 | $(stack_gateway_address) |"
    echo "| 语音合成地址 | $(stack_tts_address) |"
    echo "| 客户端标识 | $(stack_client_id) |"
    echo
    echo "## 网关转写配置片段"
    echo
    echo '```json'
    stack_transcript_json
    echo
    echo '```'
    echo
    echo "## 失败项"
    if [ ${#STEPS[@]} -gt 0 ]; then
      for ((i = 0; i < ${#STEPS[@]}; i++)); do
        if [ "${STATUS[$i]}" = "failed" ] || [ "${STATUS[$i]}" = "aborted" ]; then echo "- ${STEPS[$i]}（见日志）"; any=1; fi
      done
    fi
    [ "$any" = 0 ] && echo "- 无"
  } > "$REPORT_FILE"
  say "报告：${REPORT_FILE}"
}

# ---------------------------------------------------------------- uninstall
pm2_app_exists() { command -v pm2 >/dev/null 2>&1 && pm2 describe "$1" >/dev/null 2>&1; }
has_unit() { [ -f "$UNIT_DIR/$1.service" ]; }

gateway_installed() {
  pm2_app_exists "${PM2_NS:-nanobot}-gateway" || has_unit "${PM2_NS:-nanobot}-gateway" \
    || [ -x "$PREFIX/python/bin/nanobot" ] || [ "$(http_code "http://127.0.0.1:${GW_PORT}/health")" = "200" ] || gw_ports_busy
}
tts_installed() { pm2_app_exists "$TTS_NAME" || has_unit "$TTS_NAME" || [ -d "$TTS_DIR" ]; }
stt_installed() { pm2_app_exists "$STT_NAME" || has_unit "$STT_NAME" || [ -d "$STT_DIR" ]; }
asr_installed() { { command -v docker >/dev/null 2>&1 && docker inspect qwen3-asr >/dev/null 2>&1; } || [ -d "$ASR_DIR" ]; }

remove_pm2_app() {
  local name="$1" path
  pm2_app_exists "$name" || return 0
  path="$(pm2_app_path "$name")"
  if ! instance_owns_path "$path"; then
    say "PM2 应用 $name 不属于本栈（${path:-unknown}），保留"
    return 1
  fi
  pm2 delete "$name" >/dev/null
  say "已删除 PM2 应用 $name"
}

remove_unit() {
  local n="$1"
  local unit="$UNIT_DIR/$n.service"
  [ -f "$unit" ] || return 0
  if [ "$(id -u)" = 0 ]; then
    systemctl disable --now "$n.service" >/dev/null 2>&1 || true
    rm -f "$unit"; systemctl daemon-reload
  else
    sudo systemctl disable --now "$n.service" >/dev/null 2>&1 || true
    sudo rm -f "$unit"; sudo systemctl daemon-reload
  fi
  say "已移除 systemd 单元 $n.service"
}

remove_dir() {
  local d="$1" label="${2:-}" raw="$1"
  [ -n "$d" ] || { say "拒绝删除空路径"; return 1; }
  # Normalize trailing slashes and "." so "/etc/" and "/etc/." hit the guard.
  while [ "$d" != "/" ] && { [ "${d%/}" != "$d" ] || [ "${d%/.}" != "$d" ]; }; do
    d="${d%/}"; [ -n "$d" ] || d="/"
    [ "$d" = "/" ] && break
    d="${d%/.}"; [ -n "$d" ] || d="/"
  done
  case "$d" in
    /|/etc|/usr|/var|/opt|/root|/home|/tmp|"${HOME%/}")
      say "拒绝删除 ${raw}"; return 1 ;;
  esac
  [ -d "$d" ] || return 0
  if ! rm -rf -- "$raw" || [ -e "$raw" ]; then say "删除失败：${raw}（请检查权限或占用后重试）"; return 1; fi
  say "已删除 ${label}：${raw}"
}

remove_asr() {
  command -v docker >/dev/null 2>&1 || return 0
  docker inspect qwen3-asr >/dev/null 2>&1 || return 0
  local img
  img="$(docker inspect qwen3-asr --format '{{.Config.Image}}' 2>/dev/null || true)"
  case "$img" in
    *vllm-metax*) docker rm -f qwen3-asr >/dev/null; say "已删除 ASR 容器 qwen3-asr" ;;
    *) say "容器 qwen3-asr 不属于本栈（${img:-unknown}），保留"; return 1 ;;
  esac
}

uninstall_one() {
  case "$1" in
    gateway) stop_gateway || return 1 ;;
    tts) if instance_owns_path "$TTS_DIR" || pm2_app_owned "$TTS_NAME"; then remove_pm2_app "$TTS_NAME" || true; remove_unit "$TTS_NAME"; else say "TTS 不属于本栈（${TTS_DIR}），保留"; fi ;;
    stt) if instance_owns_path "$STT_DIR" || pm2_app_owned "$STT_NAME"; then remove_pm2_app "$STT_NAME" || true; remove_unit "$STT_NAME"; else say "STT 不属于本栈（${STT_DIR}），保留"; fi ;;
    asr) remove_asr ;;
  esac
}

purge_files() {
  local c rc=0
  if ! declare -F gw_ports_taken >/dev/null || gw_ports_taken; then say "网关仍占用端口 ${GW_PORT}/${WS_PORT}，跳过删除（所有目录保持原样）"; return 1; fi
  for c in $UNINSTALL_PURGE; do
    case "$c" in
      gateway)
        case "$DATA_DIR/" in
          "$PREFIX"/*)
            if [ "$PURGE_DATA" = 1 ]; then
              remove_dir "$DATA_DIR" "数据目录" || rc=1
              remove_dir "$PREFIX" "程序目录" || rc=1
            else
              say "数据目录位于安装目录内（${DATA_DIR}），未选择删除数据，保留 ${PREFIX}"
            fi ;;
          *) remove_dir "$PREFIX" "程序目录" || rc=1 ;;
        esac ;;
      tts) if instance_owns_path "$TTS_DIR"; then remove_dir "$TTS_DIR" "TTS 目录" || rc=1; else say "TTS 目录 ${TTS_DIR} 不属于本栈，保留"; fi ;;
      stt) if instance_owns_path "$STT_DIR"; then remove_dir "$STT_DIR" "STT 目录" || rc=1; else say "STT 目录 ${STT_DIR} 不属于本栈，保留"; fi ;;
      asr) remove_dir "$ASR_DIR" "ASR 目录" || rc=1 ;;
    esac
  done
  if [ "$PURGE_DATA" = 1 ]; then
    case "$DATA_DIR" in "$PREFIX"/*) ;; *) remove_dir "$DATA_DIR" "数据目录" || rc=1 ;; esac
  fi
  return "$rc"
}

detect_uninstall_gateway() { ! gateway_installed; }
detect_uninstall_tts() { ! tts_installed; }
detect_uninstall_stt() { ! stt_installed; }
detect_uninstall_asr() { ! asr_installed; }
detect_purge() { return 1; }

run_uninstall_gateway() { uninstall_one gateway; }
run_uninstall_tts() { uninstall_one tts; }
run_uninstall_stt() { uninstall_one stt; }
run_uninstall_asr() { uninstall_one asr; }
run_purge() { purge_files; }

screen_uninstall() { # detect first: port_* and pid probes branch on IS_DARWIN, so an undetected OS reads a macOS port as free and deletes.
  detect_env; init_defaults
  local installed="" c args=() labels="" failed=0
  for c in gateway tts stt asr; do "${c}_installed" && installed+="$c "; done
  if [ -z "$installed" ]; then
    ui_msgbox "卸载" "未检测到本栈已安装的组件。
安装目录：${PREFIX}
数据目录：${DATA_DIR}"
    return 0
  fi

  if [ "$NONINTERACTIVE" = 1 ] || [ ! -t 0 ]; then
    for c in $installed; do
      case " $KEEP_LIST " in *" $c "*) ;; *) UNINSTALL_SELECTED+="$c " ;; esac
    done
  else
    local item
    for c in $installed; do
      case "$c" in
        gateway) item="网关（PM2/守护进程）" ;;
        tts) item="TTS（PM2）" ;;
        stt) item="STT（PM2）" ;;
        asr) item="ASR（docker 容器）" ;;
      esac
      args+=("$c" "$item")
    done
    UNINSTALL_SELECTED="$(ui_checklist "卸载组件" "默认全部勾选；取消勾选表示保留。" "$installed" "${args[@]}")"
  fi
  [ -n "$(printf '%s' "$UNINSTALL_SELECTED" | tr -d ' ')" ] || { say "未选择任何组件"; return 0; }
  UNINSTALL_PURGE="$UNINSTALL_SELECTED"
  labels="$UNINSTALL_SELECTED"

  if [ "$NONINTERACTIVE" = 0 ] && [ -t 0 ]; then
    if ui_yesno "删除程序文件？" "是否同时删除所选组件的程序目录（主程序/TTS/STT/ASR）？数据目录会保留。"; then PURGE=1; else PURGE=0; fi
    if [ "$PURGE" = 1 ] && ui_yesno "删除数据？" "是否同时删除数据目录（配置、会话、workspace）？此操作不可恢复。"; then PURGE_DATA=1; fi
  fi

  local summary="将删除组件：${labels}
程序文件：$([ "$PURGE" = 1 ] && echo 删除 || echo 保留)
数据目录：$([ "$PURGE_DATA" = 1 ] && echo 删除 || echo 保留)（${DATA_DIR}）

不会改动其他 PM2 应用。"
  if [ "$NONINTERACTIVE" = 0 ] && [ -t 0 ]; then
    local choice
    choice="$(ui_menu "卸载确认" "$summary" run "执行卸载" back "返回修改" exit "退出")"
    case "$choice" in
      run) ;;
      back) return 1 ;;
      *) return 0 ;;
    esac
  else
    say "$summary"
  fi

  for c in $UNINSTALL_SELECTED; do
    say "卸载：$c"
    uninstall_one "$c" || failed=1
  done
  if [ "$PURGE" = 1 ]; then purge_files || failed=1; fi
  if [ "$failed" = 1 ]; then say "卸载未完成（存在失败项，见上）"; else say "卸载完成"; fi
  return "$failed"
}

# ---------------------------------------------------------------- screens
screen_welcome() {
  ui_msgbox "耘智管家语音栈安装向导" \
"本向导将协助安装：主程序、TTS、ASR。
不会影响主机上已有的其他 PM2 应用。

文档顺序：总览 → 安装 → 配置"
}

screen_detect() {
  local choice
  if [ "$NONINTERACTIVE" = 1 ]; then
    detect_env
    say "$(env_report)"
    return 0
  fi
  while :; do
    detect_env
    choice="$(ui_menu "环境检测" "$(env_report)" \
      continue "继续" redetect "重新检测" exit "退出")"
    case "$choice" in
      continue) return 0 ;;
      redetect) continue ;;
      *) exit "$EXIT_OK" ;;
    esac
  done
}

screen_select() {
  local defaults="main" tts sel
  component_supported tts && defaults+=",tts"
  component_supported asr && defaults+=",asr"

  if noninteractive_or_no_tty; then
    sel="$(printf '%s' "$COMPONENTS" | tr ',' ' ')"
  else
    sel="$(ui_checklist "组件选择" "空格勾选，方向键移动；不可用的组件会被忽略并说明原因。" \
      "$defaults" main "耘智管家主程序" extras "extras（内部 skill / CLI / MCP）" \
      tts "TTS 语音合成" asr "ASR 语音识别")"
  fi

  SELECTED=""
  local c
  for c in $sel; do
    case "$c" in
      main|extras|tts|asr)
        if component_blocked "$c"; then
          if noninteractive_or_no_tty; then
            say "非交互模式请求了不可安装的组件：$c"
            return "$EXIT_FAIL"
          fi
          continue
        fi
        SELECTED+="$c "
        ;;
      *) say "忽略未知组件：$c" ;;
    esac
  done
  [ -n "$SELECTED" ] || { say "没有选择任何可安装的组件"; return "$EXIT_FAIL"; }
  say "已选择：$SELECTED"
  return 0
}

screen_check() {
  detect_env
  local report rc=0
  report="$(env_report)"
  printf '%s\n' "$report"
  local c
  for c in $(printf '%s' "$COMPONENTS" | tr ',' ' '); do
    component_supported "$c" || { printf '✘ 组件 %s：%s\n' "$c" "$UNSUPPORTED_REASON"; rc=1; }
  done
  return "$rc"
}

# Prepare a non-interactive install: detect, then the same selection and form
# checks the TUI screens run. Shared by --yes and the driver's install action.
prepare_install() {
  detect_env
  screen_select || return $?
  screen_paths || return 1
  screen_voice || return 1
  if selected main; then check_field model_api_base "$MODEL_API_BASE" || { say "$FIELD_REASON"; return 1; }
    check_field model_id "$MODEL_ID" || { say "$FIELD_REASON"; return 1; }; fi
}

screen_install() {
  if noninteractive_or_no_tty; then
    prepare_install || return $?
    build_plan
    say "$(summary_text)"
    say "日志：$(log_file_path)"
    local rc=0
    run_steps || rc=1
    write_report || true
    say "RESULT: components=${SELECTED} steps=${#STEPS[@]} failed=${rc} report=${REPORT_FILE}"
    return "$rc"
  fi
  screen_welcome
  screen_detect
  screen_select || return $?
  local rc
  while :; do
    screen_paths || return 1
    screen_voice || return 1
    screen_model || return 1
    screen_summary
    rc=$?
    case "$rc" in
      0) break ;;
      1) continue ;;
      *) exit "$EXIT_OK" ;;
    esac
  done
  rc=0
  run_steps || rc=1
  write_report || true
  ui_msgbox "安装结果" "$([ "$rc" = 0 ] && echo 全部步骤成功 || echo 存在失败步骤，请查看日志)
报告：${REPORT_FILE}
日志：$(log_file_path)"
  return "$rc"
}

# ---------------------------------------------------------------- main
main() {
  parse_args "$@"
  case "$MODE" in
    version) printf 'install-stack %s\n' "$WIZARD_VERSION"; exit "$EXIT_OK" ;;
    help) usage; exit "$EXIT_OK" ;;
  esac

  if [ "$DRIVER" = 1 ]; then
    local driver_file="$SCRIPT_DIR/install-stack-driver.sh"
    if [ ! -f "$driver_file" ]; then
      printf 'install-stack: 缺少驱动文件：%s（--driver 需与 install-stack.sh 同级部署）\n' "$driver_file" >&2
      exit "$EXIT_FAIL"
    fi
    # shellcheck disable=SC1090
    . "$driver_file"
    local driver_rc=0
    driver_main || driver_rc=$?
    exit "$driver_rc"
  fi

  init_log
  log "install-stack $WIZARD_VERSION argv=$*"
  init_ui

  local rc=0
  case "$MODE" in
    check) screen_check || rc=$? ;;
    install) screen_install || rc=$? ;;
    uninstall) screen_uninstall || rc=$? ;;
    *) usage_error "未知模式：$MODE" ;;
  esac
  log "exit rc=$rc log=$(log_file_path)"
  exit "$rc"
}

main "$@"
