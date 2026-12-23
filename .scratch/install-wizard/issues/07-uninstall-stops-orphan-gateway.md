# 07: 卸载器必须停掉本栈网关（含非 PM2/systemd 的后台守护实例）

**What to build:** 在 Kylin 上执行 `uninstall-stack.sh --yes --keep tts,asr --purge --purge-data` 返回 0，但网关进程仍在运行、18790/8765 仍被占用，只能人工 `kill`；更糟的是卸载已经先删了数据目录与程序目录，状态文件随之消失，进程变成「没有状态文件的孤儿」，此后任何 `gateway stop` 都找不到它。改完之后：卸载 gateway 时，不管这个实例是 PM2 应用、systemd 单元，还是安装器自己用 `nanobot gateway --background` 起的后台守护进程，都必须被真正停掉；只要端口还被本栈网关占着，就不许删目录、不许返回 0；确实停不掉（权限不足、pid 与命令行对不上）时打印中文提示，带 pid、命令行和手工处置命令，并以非零退出，让调用方立刻知道卸载没完成。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`uninstall_one`、`run_uninstall_gateway`、`purge_files`、`gateway_installed`、`port_owned_by_gateway`）、`packaging/tests/install-stack.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`（卸载小节）

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（既有 stub harness：伪 `nanobot`/`python`/`pm2`/`ss`/`systemctl` + 临时 prefix/data_dir）。新增一例：伪网关「占用 18790 且 /health 返回 200」，断言卸载时先调用停止、端口复查在前、删目录在后；再一例：停止后端口仍被占 → 退出码 1 且数据目录未被删。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-uninstall-stops-orphan-gateway

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 复现场景可测：用 stub 的 `$PREFIX/bin/nanobot` 假装网关在跑（`FAKE_HEALTH_ALWAYS=1` + `ss` 输出显示 `nanobot-gateway` 占 18790），`--uninstall --yes --purge --purge-data` 断言：先停进程、再复查端口、最后才删 `DATA_DIR`/`PREFIX`。
- [ ] 停止链覆盖三种常驻方式：PM2 应用（`pm2 delete`，沿用现有归属校验）→ systemd 单元（`systemctl disable --now` + 删 unit）→ 兜底 `"$PREFIX/bin/nanobot" gateway stop --workspace "$WS_DIR" --config "$DATA_DIR/config.json"`。`$PREFIX/nbctl.sh` 存在时可以复用，但**不得是唯一手段**（当前 bug 就是它不存在时整段跳过）。
- [ ] 状态文件已丢（本次现场）时仍能停：用 `port_owner`/`port_pid` 从 18790 反查 pid，校验命令行含 `nanobot` 与 `gateway` 且 `--config`/`--workspace` 指向本实例（或 `pid_uses_data_dir`）后才发 SIGTERM；不匹配则只提示不杀。
- [ ] 删除门禁：`purge_files` 只在 18790 与 8765 都不再被本栈网关占用后才执行；仍被占用时跳过删除并置失败。
- [ ] 失败可见：停不掉时输出中文提示，含 pid、命令行原文与下一步（`kill <pid>`／`pm2 delete <name>`／`systemctl stop <unit>`），整个卸载退出码非 0；`rm -rf "$PREFIX"` 失败（如 `Directory not empty`）也算失败，不得静默 rc=0。
- [ ] 保持既有边界：仍不执行 `pm2 save/resurrect/kill/startup` 等全局命令，仍不删不属于本栈的 PM2 应用与同名外部应用（现有 344 条断言中相关场景全绿）。
- [ ] `bash packaging/tests/install-stack.test.sh` 全绿，新增断言随票提交；`packaging/docs/INSTALL-STACK.zh-CN.md` 卸载小节写清「卸载会先停网关并确认端口释放，失败则非零退出」。

**Part of:** `.scratch/install-wizard/spec.md`

## 根因（已定位，见交接）

`install.sh` 只装 `python/`、wheel、workspace 模板和 `bin/` 软链，**不把 `nbctl.sh` 装进 `$PREFIX`**；`run_gateway` 在没有 `$PREFIX/nbctl.sh` 时退回 `"$PREFIX/bin/nanobot" gateway --background ...` 起网关。而 `uninstall_one gateway` 的停进程动作只有 `if [ -x "$PREFIX/nbctl.sh" ]` 这一条分支，不存在时**整段跳过**，后面 `|| true` 又把任何失败吞掉，于是"从没尝试停过"也表现成 rc=0。之后 `purge_files` 删掉 `$DATA_DIR/run/gateway.<suffix>.json`，进程彻底失去可发现性。

## Out of Scope

- 接管 PM2/systemd 之外的进程管理器（supervisor、runit 等）。
- 让 `install.sh` 顺手把 `nbctl.sh` 装进 prefix（另议；本票让卸载不依赖它）。
- Kylin 上那台已在事故中启动又被人工 kill 的旧进程（无需追补）。
- `packaging/install-voice.sh` 的 gateway 卸载路径重构：若顺手抽公共 `stop_gateway` 可以，但不作为验收项。

## 风险

- nanobot 的 stop 在 POSIX 上走 `os.killpg(os.getpgid(pid))`：若网关与卸载脚本同属一个进程组（有人在同一 shell 里 `nohup` 起过），停进程可能连带影响调用方。实现时要核对进程组，必要时只对目标 pid 发信号。
- 靠端口反查 pid 的兜底只能在「状态文件已丢」时启用，且必须先校验命令行与本实例字段，绝不能用 `pkill -f nanobot` 这类模糊匹配（同机可能有别的实例或别的产品进程）。
- 把 `purge_files` 移到端口复查之后，会改动 `--purge` 现有「prefix 含 data 目录」分支的执行顺序，既有场景 14 的断言要一并复核。

## 交接

- 阶段：spec → dev
- 现场证据：`/root/qa-evidence-20261223-111029/`、本地 `.orca/bots/qa-butler/evidence/kylin-delivery-02b904d3/`（`uninstall-main.log`、`gateway-pid-before.txt`、`ports-before.txt`、`data-before/run/gateway.968a0098eee16a85.json`）
- 事实：orphan pid `3409109`，命令 `python -m nanobot gateway --foreground --port 18790 --workspace /root/dct-ai/data/workspace --config /root/dct-ai/data/config.json`，状态文件 `identity 3409109:35627024`、`launch_mode: background`（即 `--background` 起的守护子进程），18790/8765 两个端口都归它
- 卸载日志顺序：`卸载：gateway` → `已删除 数据目录：/root/dct-ai/data` → `rm: 无法删除 '/root/dct-ai': Directory not empty` → `已删除 程序目录` → `卸载完成` / `UNINSTALL_RC=0`，全程没有一行停进程或 PM2/systemd 删除的输出
- 需要对方：先补「停止 → 复查端口 → 再删」的顺序与兜底停止链，再谈文档
