#!/bin/bash
# start-installer-webui.sh - thin launcher for the installer WebUI.
#
# Checks Python 3, generates the one-time launch token and starts the
# stdlib-only server. Runs from either the source tree (packaging/webui/)
# or the flat delivery root (./webui/server). See ADR-0002 for the trust
# boundary: plain HTTP, one-time token, trusted network only.
set -euo pipefail

_here="${BASH_SOURCE[0]}"
case "$_here" in
  */*) _dir="${_here%/*}" ;;
  *) _dir="." ;;
esac
SCRIPT_DIR="$(cd -- "$_dir" && pwd)"

# The flat delivery root keeps the runtime under ./webui/; the source tree
# keeps it next to this launcher.
SERVER_DIR="$SCRIPT_DIR"
if [ -f "$SCRIPT_DIR/webui/server/__main__.py" ]; then
  SERVER_DIR="$SCRIPT_DIR/webui"
elif [ ! -f "$SCRIPT_DIR/server/__main__.py" ]; then
  printf 'installer-webui: 缺少服务端：%s/server/__main__.py\n' "$SCRIPT_DIR" >&2
  exit 2
fi

PORT=8090
BIND=0.0.0.0
KEEP_ALIVE=0

usage() {
  cat <<'EOF'
用法: start-installer-webui.sh [选项]

启动安装向导 WebUI（默认绑定 0.0.0.0:8090，仅限可信内网）。

选项:
  --port N       监听端口（默认 8090；0 表示随机空闲端口）
  --bind ADDR    绑定地址（默认 0.0.0.0）
  --keep-alive   会话不因空闲而过期
  --help         打印本帮助
EOF
}

die() {
  printf 'installer-webui: %s\n' "$*" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --port)
      [ $# -ge 2 ] || die "--port 缺少取值"
      PORT="$2"
      shift 2
      ;;
    --bind)
      [ $# -ge 2 ] || die "--bind 缺少取值"
      BIND="$2"
      shift 2
      ;;
    --keep-alive)
      KEEP_ALIVE=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      die "未知参数：$1（--help 查看用法）"
      ;;
  esac
done

case "$PORT" in
  ''|*[!0-9]*) die "--port 需要 0-65535 的数字：$PORT" ;;
esac
[ "$PORT" -le 65535 ] || die "--port 需要 0-65535 的数字：$PORT"

if ! command -v python3 >/dev/null 2>&1; then
  printf 'installer-webui: 未找到 python3。\n请先安装 Python 3（标准库即可）：\n  Ubuntu / Kylin: sudo apt install python3    # 或 sudo yum install python3\n  macOS:          brew install python3\n' >&2
  exit 1
fi

TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
export INSTALLER_WEBUI_TOKEN="$TOKEN"

cd "$SERVER_DIR"
if [ "$KEEP_ALIVE" = 1 ]; then
  exec python3 -m server --port "$PORT" --bind "$BIND" --keep-alive
fi
exec python3 -m server --port "$PORT" --bind "$BIND"
