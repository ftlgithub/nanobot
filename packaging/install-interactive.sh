#!/bin/bash
# nanobot 离线安装 — 一键交互脚本。
# 在主包解压目录里运行（与 install.sh 同目录），收集安装参数后调 install.sh，
# 并生成最小 config.json。目标机全程不需要联网。
#
# 非交互用法（给 agent/脚本调用）：
#   NANOBOT_PREFIX=~/nb NANOBOT_DATA_DIR=~/nb-data \
#   NANOBOT_GW_PORT=18790 NANOBOT_WS_PORT=8765 \
#   NANOBOT_START_GW=no NANOBOT_WRITE_RC=no \
#   ./install-interactive.sh --yes
set -euo pipefail

[ -n "${BASH_SOURCE:-}" ] || { echo "install-interactive: 请用 bash 运行此脚本" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() { echo "install-interactive: $*" >&2; exit 1; }

# ---- 前置：必须在主包解压目录里 ----
for f in install.sh requirements.txt wheelhouse python; do
  [ -e "$SCRIPT_DIR/$f" ] || die "找不到 ${f}：请在主包（nanobot-offline-*）解压目录里运行此脚本"
done
[ -x "$SCRIPT_DIR/install.sh" ] || die "install.sh 不可执行"

YES=0
[ "${1:-}" = "--yes" ] || [ "${1:-}" = "-y" ] || true
if [ "${1:-}" = "--yes" ] || [ "${1:-}" = "-y" ]; then YES=1; fi

# 非 TTY 且没 --yes：无法交互，直接退出
if [ "$YES" -eq 0 ] && [ ! -t 0 ]; then
  die "标准输入不是终端，请用 --yes 非交互模式（配合 NANOBOT_* 环境变量）"
fi

ask() { # $1=提示 $2=默认值 [$3=环境变量名] -> 回显答案
  local prompt="$1" default="$2" envname="${3:-}" ans=""
  if [ -n "$envname" ] && [ -n "${!envname:-}" ]; then
    echo "$prompt [${!envname}（环境变量）]"
    return 0
  fi
  if [ "$YES" -eq 1 ]; then
    printf -v "$envname" '%s' "$default" 2>/dev/null || true
    echo "$prompt [$default]"
    return 0
  fi
  read -r -p "$prompt [$default]: " ans || ans=""
  ans="${ans/#\~/$HOME}"
  if [ -n "$envname" ]; then
    printf -v "$envname" '%s' "${ans:-$default}"
  else
    REPLY_ANS="${ans:-$default}"
  fi
}

get_var() { # $1=变量名 -> echo 值（环境变量优先）
  local v="$1"
  if [ -n "${!v:-}" ]; then echo "${!v}"; else echo ""; fi
}

port_in_use() { # $1=port -> 0占用 / 1空闲 / 2未知（无检查工具）
  local port="$1"
  if ! command -v lsof >/dev/null 2>&1; then return 2; fi
  if lsof -nP -iTCP:"$port" -sTCP:Listen >/dev/null 2>&1; then return 0; else return 1; fi
}

ask_port() { # $1=提示 $2=默认 $3=环境变量名 -> echo 端口（诊断走 stderr）
  local prompt="$1" default="$2" envname="$3" port="" tries=0
  while true; do
    tries=$((tries + 1))
    [ "$tries" -le 10 ] || die "端口确认超过 10 次，退出"
    if [ -n "${!envname:-}" ]; then
      port="${!envname}"
      echo "$prompt [${port}（环境变量）]" >&2
    elif [ "$YES" -eq 1 ]; then
      port="$default"
      echo "$prompt [$port]" >&2
    else
      read -r -p "$prompt [$default]: " port || port=""
      port="${port:-$default}"
    fi
    if ! [[ "$port" =~ ^[0-9]+$ ]] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
      echo "端口必须是 1-65535 的数字，请重输" >&2
      printf -v "$envname" '%s' ""
      continue
    fi
    set +e; port_in_use "$port"; rc=$?; set -e
    if [ "$rc" -eq 0 ]; then
      echo "端口 $port 已被占用，换一个" >&2
      printf -v "$envname" '%s' ""
      continue
    fi
    if [ "$rc" -eq 2 ]; then
      echo "（本机无 lsof，无法检查端口 $port 是否占用，请自行确认）" >&2
    fi
    echo "$port"
    return 0
  done
}

ask_yesno() { # $1=提示 $2=默认(y/n) $3=环境变量名 -> echo y/n
  local prompt="$1" default="$2" envname="$3" ans=""
  if [ -n "${!envname:-}" ]; then
    echo "$prompt [${!envname}（环境变量）]"
    echo "${!envname}"
    return 0
  fi
  if [ "$YES" -eq 1 ]; then
    echo "$prompt [$default]"
    echo "$default"
    return 0
  fi
  read -r -p "$prompt [$default]: " ans || ans=""
  ans="${ans:-$default}"
  case "$ans" in y|Y|yes|YES) echo "y";; *) echo "n";; esac
}

echo "=== nanobot 离线安装（交互式）==="
echo ""

ask "安装目录" "$HOME/nanobot-offline" "NANOBOT_PREFIX" >/dev/null
PREFIX="$(get_var NANOBOT_PREFIX)"
[ -z "$PREFIX" ] && PREFIX="$HOME/nanobot-offline"
PREFIX="${PREFIX/#\~/$HOME}"
echo "安装目录: $PREFIX"

ask "数据目录（config.json + workspace）" "$HOME/nanobot-fresh" "NANOBOT_DATA_DIR" >/dev/null
DATA_DIR="$(get_var NANOBOT_DATA_DIR)"
[ -z "$DATA_DIR" ] && DATA_DIR="$HOME/nanobot-fresh"
DATA_DIR="${DATA_DIR/#\~/$HOME}"
echo "数据目录: $DATA_DIR"

GW_PORT="$(ask_port "网关端口" "18790" "NANOBOT_GW_PORT" | tail -1)"
echo "网关端口: $GW_PORT"
WS_PORT="$(ask_port "WebSocket 端口" "8765" "NANOBOT_WS_PORT" | tail -1)"
echo "WebSocket 端口: $WS_PORT"

if [ -d "$PREFIX" ] && [ -n "$(ls -A "$PREFIX" 2>/dev/null)" ]; then
  echo "注意：安装目录 $PREFIX 已存在且非空，install.sh 会复用/覆盖其中文件"
  ans="$(ask_yesno "继续安装吗" "y" "NANOBOT_CONTINUE" | tail -1)"
  [ "$ans" = "y" ] || die "已取消"
fi

CFG="$DATA_DIR/config.json"
WS_DIR="$DATA_DIR/workspace"

echo ""
echo "==> 步骤 1/3：安装程序到 $PREFIX"
bash "$SCRIPT_DIR/install.sh" "$PREFIX"

echo ""
echo "==> 步骤 2/3：写配置 $CFG"
mkdir -p "$WS_DIR"
if [ -f "$CFG" ]; then
  ans="$(ask_yesno "$CFG 已存在，覆盖吗（原文件会备份为 .bak）" "n" "NANOBOT_OVERWRITE_CFG" | tail -1)"
  if [ "$ans" = "y" ]; then
    cp "$CFG" "$CFG.bak-$(date +%s)"
    echo "已备份原配置"
  else
    echo "保留现有 ${CFG}（端口以该文件为准，本次输入的端口仅作记录）"
  fi
fi
if [ ! -f "$CFG" ]; then
  cat > "$CFG" <<EOF
{
  "gateway": {"host": "127.0.0.1", "port": $GW_PORT},
  "channels": {"websocket": {"enabled": true, "host": "127.0.0.1", "port": $WS_PORT}}
}
EOF
  echo "已生成最小配置（网关 $GW_PORT / WS ${WS_PORT}，均为本机绑定）"
fi
"$PREFIX/python/bin/python" -c "import json;json.load(open('$CFG'));print('config.json JSON 合法')"

echo ""
echo "==> 步骤 3/3：收尾"
echo "加 PATH（当前终端有效）："
echo "  export PATH=\"$PREFIX/bin:\$PATH\""
ans="$(ask_yesno "写入 shell 启动文件（~/.zshrc 或 ~/.bashrc，幂等追加）吗" "n" "NANOBOT_WRITE_RC" | tail -1)"
if [ "$ans" = "y" ]; then
  case "${SHELL:-}" in
    *zsh*) RCF="$HOME/.zshrc";;
    *bash*) RCF="$HOME/.bashrc";;
    *) RCF="$HOME/.profile";;
  esac
  line="export PATH=\"$PREFIX/bin:\$PATH\"  # nanobot offline"
  grep -qF "$PREFIX/bin" "$RCF" 2>/dev/null || echo "$line" >> "$RCF"
  echo "已写入 ${RCF}（新开终端生效）"
fi

ans="$(ask_yesno "现在以后台模式启动网关吗" "n" "NANOBOT_START_GW" | tail -1)"
if [ "$ans" = "y" ]; then
  PATH="$PREFIX/bin:$PATH" "$PREFIX/bin/nanobot" gateway --background \
    --port "$GW_PORT" --workspace "$WS_DIR" --config "$CFG"
  echo "网关已启动：健康检查 http://127.0.0.1:$GW_PORT/health"
else
  echo "稍后手动启动："
  echo "  export PATH=\"$PREFIX/bin:\$PATH\""
  echo "  nanobot gateway --foreground --port $GW_PORT --workspace $WS_DIR --config $CFG"
  echo "首次建议前台启动看日志，确认无误后再切 --background 常驻"
fi

echo ""
echo "完成。下一步：在浏览器打开 WebUI 配模型（Settings → Models），再按需装 extras/语音包。"
