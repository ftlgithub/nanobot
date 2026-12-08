#!/usr/bin/env bash
# =============================================================================
# nanobot-offline-ctl — 离线安装实例的管理脚本
# 对应 nanobotctl.sh（conda + 源码开发环境），本脚本管 install.sh /
# install-interactive.sh 装出来的独立实例：自带 Python，无 conda 依赖。
# 用法见末尾 help；全部参数均可用环境变量覆盖，便于 agent 调用。
# =============================================================================
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]}"
while [ -L "$SCRIPT_PATH" ]; do
    SCRIPT_LINK="$(readlink "$SCRIPT_PATH")"
    case "$SCRIPT_LINK" in
        /*) SCRIPT_PATH="$SCRIPT_LINK" ;;
        *) SCRIPT_PATH="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)/$SCRIPT_LINK" ;;
    esac
done
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"

has_prefix() {
    local prefix="$1"
    [ -x "$prefix/python/bin/nanobot" ] && { [ -x "$prefix/python/bin/python" ] || [ -x "$prefix/python/bin/python3" ]; }
}

find_prefix() {
    if [ -n "${NANOBOT_PREFIX:-}" ]; then
        echo "$NANOBOT_PREFIX"
        return 0
    fi
    if has_prefix "$SCRIPT_DIR"; then
        echo "$SCRIPT_DIR"
        return 0
    fi
    local nb resolved link bindir parent candidate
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
        bindir="$(cd "$(dirname "$resolved")" && pwd)"
        if [ "$(basename "$resolved")" = "nanobot" ] && [ "$(basename "$bindir")" = "bin" ]; then
            parent="$(dirname "$bindir")"
            if [ "$(basename "$parent")" = "python" ]; then
                candidate="$(dirname "$parent")"
            else
                candidate="$parent"
            fi
            if has_prefix "$candidate"; then
                echo "$candidate"
                return 0
            fi
        fi
    fi
    for candidate in "$HOME/nanobot-offline" "$HOME/dct-ai" /opt/nanobot-offline /opt/dct-ai; do
        if has_prefix "$candidate"; then
            echo "$candidate"
            return 0
        fi
    done
    echo "$HOME/nanobot-offline"
}

find_data_dir() {
    local prefix="$1" candidate
    if [ -n "${NANOBOT_DATA_DIR:-}" ]; then
        echo "$NANOBOT_DATA_DIR"
        return 0
    fi
    for candidate in "$prefix/data" "$HOME/nanobot-fresh" "$HOME/.nanobot"; do
        if [ -f "$candidate/config.json" ] || [ -d "$candidate/workspace" ]; then
            echo "$candidate"
            return 0
        fi
    done
    echo "$HOME/nanobot-fresh"
}

PREFIX="$(find_prefix)"
DATA_DIR="$(find_data_dir "$PREFIX")"
NANOBOT_BIN="$PREFIX/bin/nanobot"
if [ -x "$PREFIX/python/bin/python" ]; then
    PYBIN="$PREFIX/python/bin/python"
elif [ -x "$PREFIX/python/bin/python3" ]; then
    PYBIN="$PREFIX/python/bin/python3"
else
    PYBIN="$PREFIX/python/bin/python"
fi
CFG="$DATA_DIR/config.json"
WS_DIR="$DATA_DIR/workspace"

# ── 颜色 ──────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# ── 工具函数 ──────────────────────────────────────────────────────────────────

info()  { echo -e "${CYAN}${BOLD}ℹ${NC} $*"; }
ok()    { echo -e "${GREEN}${BOLD}✔${NC} $*"; }
warn()  { echo -e "${YELLOW}${BOLD}⚠${NC} $*" >&2; }
err()   { echo -e "${RED}${BOLD}✘${NC} $*" >&2; }
header(){ echo -e "\n${BOLD}━━━ $* ━━━${NC}"; }

# 从数据目录 config.json 读端口；读不到则用环境变量覆盖值，再退到默认值
cfg_port() { # $1=gw|ws $2=环境变量名 $3=默认值 -> echo 端口
  local which="$1" envname="$2" default="$3"
  if [ -n "${!envname:-}" ]; then echo "${!envname}"; return 0; fi
  local port=""
  if [ -x "$PYBIN" ] && [ -f "$CFG" ]; then
    if [ "$which" = "gw" ]; then
      port=$("$PYBIN" -c "import json;print(json.load(open('$CFG')).get('gateway',{}).get('port',''))" 2>/dev/null || true)
    else
      port=$("$PYBIN" -c "import json;print(json.load(open('$CFG')).get('channels',{}).get('websocket',{}).get('port',''))" 2>/dev/null || true)
    fi
  fi
  echo "${port:-$default}"
}

GW_PORT="$(cfg_port gw NANOBOT_GW_PORT 18790)"
WS_PORT="$(cfg_port ws NANOBOT_WS_PORT 8765)"
cfg_ws_host() {
    local host=""
    if [ -x "$PYBIN" ] && [ -f "$CFG" ]; then
        host=$("$PYBIN" -c "import json;print(json.load(open('$CFG')).get('channels',{}).get('websocket',{}).get('host',''))" 2>/dev/null || true)
    fi
    echo "${NANOBOT_WS_HOST:-${host:-127.0.0.1}}"
}
WS_HOST="$(cfg_ws_host)"
GATEWAY_URL="http://127.0.0.1:${GW_PORT}"

# 网关子命令包装（自动带入 --workspace / --config，保证选中的是本实例）
gateway_cmd() {
    "$NANOBOT_BIN" gateway "$@" --workspace "$WS_DIR" --config "$CFG"
}

# 检查离线安装是否完整
check_prefix() {
    if [[ ! -x "$NANOBOT_BIN" ]]; then
        err "找不到可执行的 nanobot: ${NANOBOT_BIN}"
        info "先运行主包里的 install.sh 或 install-interactive.sh"
        info "或设置 NANOBOT_PREFIX 指向安装目录（当前: ${PREFIX}）"
        exit 1
    fi
    if [[ ! -x "$PYBIN" ]]; then
        err "找不到自带 Python: ${PYBIN}（安装不完整）"
        exit 1
    fi
}

# 检查数据目录与配置
check_data() {
    if [[ ! -f "$CFG" ]]; then
        err "配置文件不存在: ${CFG}"
        info "设置 NANOBOT_DATA_DIR 指向数据目录（当前: ${DATA_DIR}）"
        exit 1
    fi
}

port_listening() { # $1=port -> 0监听中 / 1未监听
    local port="$1"
    if command -v lsof &>/dev/null; then
        lsof -nP -iTCP:"$port" -sTCP:Listen &>/dev/null
    elif command -v ss &>/dev/null; then
        ss -tln 2>/dev/null | grep -q ":${port} "
    elif command -v netstat &>/dev/null; then
        netstat -an 2>/dev/null | grep -q "\.${port} "
    else
        return 1
    fi
}

# 就绪判断：优先用网关自己的 /health（status 文本在启动过渡期可能为空，不可靠）
is_ready() { # 0就绪 / 1未就绪
    if command -v curl &>/dev/null; then
        curl -sf "http://127.0.0.1:${GW_PORT}/health" &>/dev/null
    else
        gateway_cmd status 2>&1 | grep -q "Running: yes"
    fi
}

is_running() { # 0运行中 / 1未运行（status 文本 + 端口双保险）
    gateway_cmd status 2>&1 | grep -q "Running: yes" && return 0
    port_listening "$GW_PORT"
}

# ── 子命令 ────────────────────────────────────────────────────────────────────

cmd_start() {
    header "启动离线实例 Gateway"
    check_data

    local status_output
    status_output=$(gateway_cmd status 2>&1 || true)
    if echo "$status_output" | grep -q "Running: yes"; then
        warn "Gateway 已在运行中"
        echo "$status_output"
        echo ""
        info "如需重启请执行: ${0##*/} restart"
        exit 0
    fi

    info "程序目录: ${PREFIX}"
    info "数据目录: ${DATA_DIR}"
    info "启动 Gateway (端口 ${GW_PORT})..."

    "$NANOBOT_BIN" gateway --background \
        --port "$GW_PORT" \
        --workspace "$WS_DIR" \
        --config "$CFG"

    sleep 2

    local i=0
    while [ "$i" -lt 15 ]; do
        if is_ready; then
            ok "Gateway 启动成功"
            cmd_urls
            return 0
        fi
        i=$((i + 1))
        sleep 2
    done
    err "Gateway 启动失败（30 秒内未就绪），当前状态："
    gateway_cmd status 2>&1 || true
    info "日志: ${0##*/} logs"
    exit 1
}

cmd_stop() {
    header "停止离线实例 Gateway"
    check_data
    if gateway_cmd stop 2>/dev/null; then
        ok "Gateway 已停止"
    else
        warn "Gateway 未在运行"
    fi
}

cmd_restart() {
    header "重启离线实例 Gateway"
    check_data
    if gateway_cmd restart --port "$GW_PORT" 2>/dev/null; then
        ok "Gateway 重启成功"
        cmd_urls
        return
    fi

    warn "restart 未成功，回退为 stop + start..."
    cmd_stop || true
    cmd_start
}

cmd_logs() {
    local follow="--no-follow"
    local tail_lines=50

    for arg in "$@"; do
        case "$arg" in
            -f|--follow|follow) follow="--follow" ;;
            -n|--tail) ;;
            *) tail_lines="$arg" ;;
        esac
    done
    check_data

    gateway_cmd logs "$follow" --tail "$tail_lines"
}

cmd_status() {
    header "离线实例状态概览"
    check_data

    echo -e "${BOLD}● 实例${NC}"
    info "  程序: ${PREFIX}"
    info "  数据: ${DATA_DIR}"
    info "  网关端口: ${GW_PORT} / WS 端口: ${WS_PORT}"
    echo ""

    echo -e "${BOLD}● Gateway${NC}"
    if is_running; then
        ok "Gateway 正在运行"
        gateway_cmd status 2>&1 || true
    else
        warn "Gateway 未运行"
    fi
    echo ""

    echo -e "${BOLD}● 运行环境${NC}"
    info "  $("$PYBIN" --version 2>/dev/null || echo "Python 不可用")"
    info "  $("$NANOBOT_BIN" --version 2>/dev/null | head -1 || echo "nanobot 不可用")"
    echo ""

    cmd_urls
    echo ""

    echo -e "${BOLD}● 端口${NC}"
    if port_listening "$GW_PORT"; then
        ok "网关端口 ${GW_PORT} 监听中"
    else
        warn "网关端口 ${GW_PORT} 未监听"
    fi
    if port_listening "$WS_PORT"; then
        ok "WS 端口 ${WS_PORT} 监听中"
    else
        warn "WS 端口 ${WS_PORT} 未监听"
    fi
    echo ""
}

cmd_urls() {
    echo -e "${BOLD}● 访问地址${NC}"
    echo -e "  ${CYAN}WebUI:${NC}      http://${WS_HOST}:${WS_PORT}"
    echo -e "  ${CYAN}API:${NC}        http://localhost:${GW_PORT}/v1/chat/completions"
    echo -e "  ${CYAN}健康检查:${NC}   http://localhost:${GW_PORT}/health"
    echo -e "  ${CYAN}扩展对接:${NC}   ws://${WS_HOST}:${WS_PORT}（gatewayHost 填 ${WS_HOST}:${WS_PORT}）"
}

cmd_health() {
    header "健康检查"
    if command -v curl &>/dev/null; then
        if curl -sf "${GATEWAY_URL}/health" &>/dev/null; then
            ok "Gateway 响应正常 (${GATEWAY_URL})"
            curl -s "${GATEWAY_URL}/health" | "$PYBIN" -m json.tool 2>/dev/null || curl -s "${GATEWAY_URL}/health"
        else
            err "Gateway 无响应 (${GATEWAY_URL})"
            info "请先启动: ${0##*/} start"
        fi
    else
        warn "未安装 curl，无法执行健康检查"
    fi
}

cmd_doctor() {
    header "环境诊断"
    check_data

    echo -e "${BOLD}● 程序目录${NC}"
    if [[ -x "$NANOBOT_BIN" ]]; then
        ok "nanobot: ${NANOBOT_BIN}"
    else
        err "nanobot 不可执行: ${NANOBOT_BIN}"
    fi
    if "$PYBIN" -c "import nanobot; print(nanobot.__file__)" &>/dev/null; then
        ok "nanobot 可导入"
        info "路径: $("$PYBIN" -c "import nanobot; print(nanobot.__file__)")"
    else
        err "nanobot 导入失败（安装不完整，考虑重跑 install.sh）"
    fi
    echo ""

    echo -e "${BOLD}● 配置${NC}"
    if "$PYBIN" -c "import json;json.load(open('$CFG'))" &>/dev/null; then
        ok "配置文件合法: ${CFG}"
    else
        err "配置文件缺失或 JSON 非法: ${CFG}"
    fi
    if [[ -d "$WS_DIR" ]]; then
        ok "workspace: ${WS_DIR}"
    else
        err "workspace 不存在: ${WS_DIR}"
    fi
    echo ""

    echo -e "${BOLD}● Gateway${NC}"
    if is_running; then
        ok "Gateway 运行中"
    else
        warn "Gateway 未运行"
    fi
    echo ""
}

cmd_help() {
    echo -e "${BOLD}nanobot-offline-ctl — 离线实例管理脚本${NC}（对应 nanobotctl.sh 的 conda 开发环境版）"
    echo ""
    echo -e "用法: ${0##*/} ${CYAN}<command>${NC} [选项]"
    echo ""
    echo -e "${BOLD}核心命令${NC}"
    echo -e "  ${CYAN}start${NC}          启动 Gateway（后台守护进程）"
    echo -e "  ${CYAN}stop${NC}           停止 Gateway"
    echo -e "  ${CYAN}restart${NC}        重启 Gateway"
    echo -e "  ${CYAN}status${NC}         查看实例状态与概要"
    echo -e "  ${CYAN}logs${NC}          查看 Gateway 日志"
    echo -e "  ${CYAN}logs -f${NC}        跟踪日志输出"
    echo ""
    echo -e "${BOLD}运维命令${NC}"
    echo -e "  ${CYAN}health${NC}         健康检查 — 探测 Gateway HTTP 是否正常"
    echo -e "  ${CYAN}doctor${NC}         环境诊断 — 检查程序/配置/workspace/端口"
    echo -e "  ${CYAN}urls${NC}           显示 WebUI、API 与扩展对接地址"
    echo ""
    echo -e "${BOLD}环境变量（覆盖默认实例）${NC}"
    echo -e "  ${YELLOW}NANOBOT_PREFIX${NC}   程序目录（默认自动探测当前脚本目录、PATH、~/nanobot-offline、~/dct-ai、/opt/*）"
    echo -e "  ${YELLOW}NANOBOT_DATA_DIR${NC} 数据目录（默认自动探测 <prefix>/data、~/nanobot-fresh、~/.nanobot）"
    echo -e "  ${YELLOW}NANOBOT_GW_PORT${NC}  网关端口（默认读 config.json，读不到用 18790）"
    echo -e "  ${YELLOW}NANOBOT_WS_PORT${NC}  WS 端口（默认读 config.json，读不到用 8765）"
    echo -e "  ${YELLOW}NANOBOT_WS_HOST${NC}  WS/WebUI 地址（默认读 config.json，读不到用 127.0.0.1）"
    echo ""
    echo -e "${BOLD}示例${NC}"
    echo -e "  ${0##*/} start              # 启动自动探测到的实例"
    echo -e "  ${0##*/} status             # 状态"
    echo -e "  ${0##*/} logs -f            # 跟踪日志"
    echo -e "  NANOBOT_PREFIX=/root/dct-ai NANOBOT_DATA_DIR=/root/dct-ai/data ${0##*/} status"
    echo ""
}

# ── 主入口 ────────────────────────────────────────────────────────────────────

main() {
    if [[ $# -eq 0 ]]; then
        cmd_help
        exit 0
    fi

    local cmd="$1"
    shift 2>/dev/null || true

    case "$cmd" in
        start|stop|restart|status|health|doctor|urls)
            check_prefix
            ;;
        logs)
            check_prefix
            ;;
        help|--help|-h)
            cmd_help
            exit 0
            ;;
        *)
            err "未知命令: ${cmd}"
            echo ""
            cmd_help
            exit 1
            ;;
    esac

    case "$cmd" in
        start)   cmd_start ;;
        stop)    cmd_stop ;;
        restart) cmd_restart ;;
        status)  cmd_status ;;
        logs)    cmd_logs "$@" ;;
        health)  cmd_health ;;
        doctor)  cmd_doctor ;;
        urls)    header "访问地址"; cmd_urls ;;
    esac
}

main "$@"
