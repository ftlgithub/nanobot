#!/bin/bash
# Gateway shutdown and this-instance path ownership for the uninstaller,
# sourced by install-stack.sh.
#
# The gateway may be a PM2 app, a systemd unit, or the daemon started by
# `nanobot gateway --background` — whose run state an earlier purge may already
# have deleted. Every form gets an attempt; only both gateway ports being free
# afterwards counts as stopped, and nothing is deleted before that.

gw_pid_alive() { local s; s="$(ps -p "${1:-0}" -o stat= 2>/dev/null | tr -d ' ')"; [ -n "$s" ] && case "$s" in Z*) return 1 ;; esac; [ -n "$s" ]; }
gw_cmdline() { [ -n "${1:-}" ] && ps -p "$1" -o command= 2>/dev/null | sed 's/^ *//'; }

# A component belongs to this instance only when it sits under this instance's
# prefix. A host-wide default directory or another instance's prefix is not
# ours; uninstall keeps it so a temporary instance cannot delete a shared TTS.
instance_owns_path() { # <dir-or-app-path>
  local root="${PREFIX%/}" p="${1%/}"
  [ -n "$root" ] && [ -n "$p" ] || return 1
  case "$p/" in "$root"/*) return 0 ;; esac
  return 1
}

pm2_app_owned() { instance_owns_path "$(pm2_app_path "${1:-}")"; }

gw_pid_is_ours() { # this instance's gateway: names plus its own config/workspace
  local cmd
  gw_pid_alive "${1:-}" || return 1
  cmd="$(gw_cmdline "$1")"
  case "$cmd" in *nanobot*) ;; *) return 1 ;; esac
  case "$cmd" in *gateway*) ;; *) return 1 ;; esac
  pid_uses_data_dir "$1" "$DATA_DIR" && return 0
  case "$cmd" in *"--config ${CFG}"*|*"--workspace ${WS_DIR}"*) return 0 ;; esac
  return 1
}

gw_port_busy() { # 0 while this stack's gateway holds the port; unreadable ownership counts as ours
  local pid
  port_in_use "$1" || return 1
  pid="$(port_pid "$1")"
  [ -n "$pid" ] && { gw_pid_is_ours "$pid"; return $?; }
  [ -n "$(port_owner "$1")" ] || return 0
  port_owned_by_gateway "$1"
}
gw_ports_busy() { gw_port_busy "$GW_PORT" || gw_port_busy "$WS_PORT"; }
gw_ports_taken() { port_in_use "$GW_PORT" || port_in_use "$WS_PORT"; }

gw_terminate() { # signal only this pid: the CLI's group signal would hit our own group
  local i
  kill -TERM "${1:?}" 2>/dev/null || return 1
  for ((i = 0; i < 15; i++)); do gw_pid_alive "$1" || return 0; sleep 0.2; done
  return 1
}

gw_stop_listener() { # state file gone: stop the verified listener, never a name match
  local p pid seen=" "
  for p in "$GW_PORT" "$WS_PORT"; do
    port_in_use "$p" || continue
    pid="$(port_pid "$p")"
    [ -n "$pid" ] || continue
    case "$seen" in *" $pid "*) continue ;; esac
    seen+="$pid "
    if gw_pid_is_ours "$pid"; then
      say "状态文件缺失，按端口 ${p} 反查 pid ${pid}：$(gw_cmdline "$pid")"
      gw_terminate "$pid" || true
    else
      say "端口 ${p} 的 pid ${pid} 不属于本实例，未发送信号：$(gw_cmdline "$pid")"
    fi
  done
}

gw_stop_attempts() {
  local name="${PM2_NS:-nanobot}-gateway" pid
  if pm2_app_exists "$name"; then remove_pm2_app "$name" "$PREFIX" || return 1; fi
  [ -f "$UNIT_DIR/$name.service" ] && say "停止网关：systemctl disable --now $name.service"
  remove_unit "$name"
  pid="$(port_pid "$GW_PORT")"
  if [ -n "$pid" ] && [ "$(ps -p "$pid" -o pgid= 2>/dev/null | tr -d ' ')" = "$(ps -p $$ -o pgid= 2>/dev/null | tr -d ' ')" ]; then
    if gw_pid_is_ours "$pid"; then
      say "停止网关：与卸载脚本同进程组，只向 pid ${pid} 发 SIGTERM"
      gw_terminate "$pid" || true
      return 0
    fi
    say "端口 ${GW_PORT} 的 pid ${pid} 不属于本实例，未发送信号：$(gw_cmdline "$pid")"
  fi
  if [ -x "$PREFIX/bin/nanobot" ]; then
    say "停止网关：$PREFIX/bin/nanobot gateway stop"
    "$PREFIX/bin/nanobot" gateway stop --workspace "$WS_DIR" --config "$CFG" >/dev/null 2>&1 || true
  elif [ -x "$PREFIX/nbctl.sh" ]; then
    say "停止网关：nbctl.sh stop"
    NANOBOT_PREFIX="$PREFIX" NANOBOT_DATA_DIR="$DATA_DIR" bash "$PREFIX/nbctl.sh" stop >/dev/null 2>&1 || true
  fi
  [ -n "$(ls "$DATA_DIR"/run/gateway*.json 2>/dev/null)" ] || gw_stop_listener
  return 0
}

gw_stop_failure() {
  local p pid shown=" "
  say "无法停止本栈网关（端口 ${GW_PORT}/${WS_PORT} 仍被占用），已跳过删除，卸载未完成。"
  for p in "$GW_PORT" "$WS_PORT"; do
    port_in_use "$p" || continue
    pid="$(port_pid "$p")"
    [ -n "$pid" ] || { say "  端口 ${p}：占用进程不可见，请用 ss -ltnp 查看"; continue; }
    case "$shown" in *" $pid "*) continue ;; esac
    shown+="$pid "
    say "  端口 ${p}：pid ${pid}"
    say "    命令行：$(gw_cmdline "$pid")"
    say "    手工停止：kill ${pid}（不生效时 kill -9 ${pid}）"
  done
  say "  由 PM2 常驻：pm2 delete ${PM2_NS:-nanobot}-gateway"
  say "  由 systemd 常驻：systemctl stop ${PM2_NS:-nanobot}-gateway.service"
  say "  停止网关后重新运行卸载。"
}

stop_gateway() {
  local i
  gw_stop_attempts || return 1
  for ((i = 0; i < 8; i++)); do
    gw_ports_taken || { say "网关端口已释放（${GW_PORT}/${WS_PORT}）"; return 0; }
    sleep 0.5
  done
  gw_stop_failure
  return 1
}
