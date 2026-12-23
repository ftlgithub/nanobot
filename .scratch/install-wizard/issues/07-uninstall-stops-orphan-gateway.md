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

**MR:** https://git.dacentsoft.com:20443/cloud-ops/aiinfra/nanobot/projects/nanobot/-/merge_requests/4（内网 MR，head `826bc4713`，base `sync/v0.4.2`）· GitHub PR https://github.com/ftlgithub/nanobot/pull/31（同一 head）

- [x] 复现场景可测：用 stub 的 `$PREFIX/bin/nanobot` 假装网关在跑（`FAKE_HEALTH_ALWAYS=1` + `ss` 输出显示 `nanobot-gateway` 占 18790），`--uninstall --yes --purge --purge-data` 断言：先停进程、再复查端口、最后才删 `DATA_DIR`/`PREFIX`。
- [x] 停止链覆盖三种常驻方式：PM2 应用（`pm2 delete`，沿用现有归属校验）→ systemd 单元（`systemctl disable --now` + 删 unit）→ 兜底 `"$PREFIX/bin/nanobot" gateway stop --workspace "$WS_DIR" --config "$DATA_DIR/config.json"`。`$PREFIX/nbctl.sh` 存在时可以复用，但**不得是唯一手段**（当前 bug 就是它不存在时整段跳过）。
- [x] 状态文件已丢（本次现场）时仍能停：用 `port_owner`/`port_pid` 从 18790 反查 pid，校验命令行含 `nanobot` 与 `gateway` 且 `--config`/`--workspace` 指向本实例（或 `pid_uses_data_dir`）后才发 SIGTERM；不匹配则只提示不杀。
- [x] 删除门禁：`purge_files` 只在 18790 与 8765 都不再被本栈网关占用后才执行；仍被占用时跳过删除并置失败。
- [x] 失败可见：停不掉时输出中文提示，含 pid、命令行原文与下一步（`kill <pid>`／`pm2 delete <name>`／`systemctl stop <unit>`），整个卸载退出码非 0；`rm -rf "$PREFIX"` 失败（如 `Directory not empty`）也算失败，不得静默 rc=0。
- [x] 保持既有边界：仍不执行 `pm2 save/resurrect/kill/startup` 等全局命令，仍不删不属于本栈的 PM2 应用与同名外部应用（现有 344 条断言中相关场景全绿）。
- [x] `bash packaging/tests/install-stack.test.sh` 全绿，新增断言随票提交；`packaging/docs/INSTALL-STACK.zh-CN.md` 卸载小节写清「卸载会先停网关并确认端口释放，失败则非零退出」。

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
- 阶段（dev 收口 2026-12-23）：`in-progress` → `in-review`，6 条验收全过，等 review / QA
- MR：https://git.dacentsoft.com:20443/cloud-ops/aiinfra/nanobot/projects/nanobot/-/merge_requests/4（内网 MR）；分支 `feat/07-uninstall-stops-orphan-gateway` `d32e06393` 已 push 到 gitlab **且** GitHub origin（`git ls-remote` 两个 remote 同为 `d32e06393`）；GitHub PR 已补开：https://github.com/ftlgithub/nanobot/pull/31（base `sync/v0.4.2`）——`gh` 在本舱可用，只要 `export GH_CONFIG_DIR="$HOME/.config/gh"`（「gh 未登录」是旧口径），review / merge 两侧入口都在
- 改动面（7 文件 +253/−35）：`packaging/install-stack.sh`（gateway 卸载改调停止链、`purge_files` 前加端口门禁）、**新增** `packaging/install-stack-gateway-stop.sh`（106 行，sourced 停止链）、`packaging/tests/install-stack.test.sh`（+107，5 个新用例）、`packaging/docs/INSTALL-STACK.zh-CN.md`、`packaging/build-delivery.sh` + `packaging/docs/交付说明.md` + `packaging/tests/model-e2e.test.sh`（新模块进交付与 e2e 装配各 2–5 行）
- **模块外落点：已接受。** 停止链移入 `install-stack-gateway-stop.sh` 是 `install-model-config` spec「超限时移入共享模块或独立文件」的既定做法（`install-stack.sh` 已 1999/2000 行），另三处是装配（交付清单 / e2e 清单 / 文档），职责仍全在 `packaging/`，未新增职责、未改验收标准；不采用「提高行数上限」。review 时请一并看这 4 个文件的边界
- 附带修（本票范围内、必须修）：`port_in_use` / `port_pid` / `pid_uses_data_dir` 在 `pipefail` 下的 `lsof|grep -q` SIGPIPE 误报（实测 15 次里 1 次把占用端口报成空闲）——不修则「端口仍被占就不许删」这道新门禁本身会说谎
- 测试：`install-stack.test.sh` 368/0（连续 4 轮，基线 344 + 新增 24）、`delivery.test.sh` 39/0、`model-e2e.test.sh` 49/0/1
- 遗留风险：① 端口 pid 不可见时按「归属未知 = 本栈」拒绝删除（保守，宁可失败也不误删）；② 状态文件存在但 CLI 停不掉时按票面语义直接失败、不猜 pid；③ Kylin 真机复验留 QA；④ 安装器仍未把 `nbctl.sh` 装进 prefix（票面 Out of Scope）
- Review: review-butler 首评 2026-12-23 **REQUEST_CHANGES（建议）** → changes-requested（内网 MR !4 head `d32e06393`；正文 note `12459`，inline note `12457` @ `install-stack-gateway-stop.sh:54`、`12458` @ `install-stack.sh:13`）
- QA: full（建议；返工复评后再进 QA）

## 交接（review → dev）

- 阶段：review → dev（返工；不合并、不进 QA）
- 阻塞项 1：`packaging/install-stack-gateway-stop.sh:53-57` 同进程组分支用 `port_pid "$GW_PORT"` 反查 pid 后未做 `gw_pid_is_ours` 归属校验就 `gw_terminate "$pid"`，违反验收 3「校验命令行含 nanobot/gateway 且指向本实例后才发 SIGTERM；不匹配只提示不杀」。反证：14c2 换成 `other-daemon-unrelated` 仍 62/0 全绿且无关进程被杀、卸载删目录返回 0。修法：同组分支加 `gw_pid_is_ours "$pid"` 守卫，不匹配只提示不发信号并继续停止链。
- 建议修 1：`packaging/install-stack.sh:13` + `purge_files:1740`，停止链模块缺失时 `gw_ports_busy` 未定义，`if gw_ports_busy` 把 127 当 false → 端口仍被占却删目录（末尾虽 rc=1，数据已没）；删模块探针 41/21。修法：入口 fail-closed 或 `purge_files` 先检查 `declare -F gw_ports_busy`。
- 其余 6/7 验收通过；独立 worktree 实跑 `install-stack.test.sh` 368/0、`delivery.test.sh` 39/0，0 未解决线程（评审前）、`can_be_merged`、无 CI；交付模块随包装配与文档已核对。
- QA: full（非测试 5 文件 176 行 > T0，含真机卸载行为）
- 阶段（dev 返工收口 2026-12-23）：`in-progress` → `in-review`；阻塞项 1 与建议项 1 均已修（worktree head `826bc4713`，gitlab / origin 两 remote 同步，MR !4 与 PR #31 自动更新）。阻塞项 1：同进程组分支先 `gw_pid_is_ours` 守卫，不匹配只提示不发信号并继续停止链（新回归 14c3）；建议项 1：停止链模块缺失时入口兜底 + `purge_files` 用 `declare -F` 门禁 fail-closed，不删目录并 rc≠0（新回归 14e）。测试 `install-stack.test.sh` 378/0 连续 3 轮、`delivery.test.sh` 39/0；GitHub PR #31 threads 0、OPEN/MERGEABLE/CLEAN
- 返工风险（已记入票面）：端口复查收紧为「18790/8765 上任一监听即视为未完成」，比票面「本栈网关占用」更严（保守，符合本次返工要求）；同机其它服务占这两个端口时卸载会失败且不删目录；Kylin 真机行为仍留 QA。内网 review notes `12457`/`12458`/`12459` 待 review 增量复评核对

## Review Digest
- 改动面：7 文件 +253/−35（`install-stack-gateway-stop.sh` 新增 106、`install-stack.sh` +52/−35、`install-stack.test.sh` +107、交付装配 3 处与 2 份文档）；MR !4 head `d32e06393` / base `sync/v0.4.2`（merge-base `125bf99dc`）
- 风险点：同进程组 pid 反查缺少归属校验（Blocker）、停止链模块缺失时删除门禁 fail-open（Should-fix）、Kylin 真机端口反查与进程组行为未实测
- 证据：独立 worktree `install-stack.test.sh` 368/0、`delivery.test.sh` 39/0；反证同组无关进程 62/0 被误杀、删模块 41/21 仍删目录；评审前 0 未解决线程、无 CI
- 建议先测：同进程组 + 18790/8765 上放非本栈监听进程，核对不杀、不删、给中文提示；正常/孤儿/卡住网关三态与交付缺模块场景
- 已知未覆盖：Kylin 真机复验留 QA；端口 pid 不可见时按「归属未知 = 本栈」拒绝删除（票面风险已接受）
- 建议结论：REQUEST_CHANGES（建议），正文 `12459` + 2 inline；返工后需增量复评
- QA 建议：full（非测试 5 文件 176 行 > T0，含真机卸载行为）

## Worker Report

```
tests: install-stack.test.sh PASS=378 FAIL=0（连续 3 轮）；delivery.test.sh PASS=39 FAIL=0
tdd: 14c3：红——修复前同进程组无关进程被 SIGTERM、卸载 rc=0 且删目录；绿——加 gw_pid_is_ours 守卫后进程存活、目录保留、rc=1、输出「不属于本实例，未发送信号」。14e：红——用 symlink shim 移走 sourced 模块后 rc=1 但仍删 prefix/data；绿——入口兜底 + purge 门禁后目录保留、rc=1、输出「缺少网关停止模块」
design-delta: n/a（本票 Design 为 n/a）；返工未改验收契约，仅把端口复查收紧为 fail-closed（偏差已记入交接风险）
```
