# 07: 卸载器必须停掉本栈网关（含非 PM2/systemd 的后台守护实例）

**What to build:** 在 Kylin 上执行 `uninstall-stack.sh --yes --keep tts,asr --purge --purge-data` 返回 0，但网关进程仍在运行、18790/8765 仍被占用，只能人工 `kill`；更糟的是卸载已经先删了数据目录与程序目录，状态文件随之消失，进程变成「没有状态文件的孤儿」，此后任何 `gateway stop` 都找不到它。改完之后：卸载 gateway 时，不管这个实例是 PM2 应用、systemd 单元，还是安装器自己用 `nanobot gateway --background` 起的后台守护进程，都必须被真正停掉；只要端口还被本栈网关占着，就不许删目录、不许返回 0；确实停不掉（权限不足、pid 与命令行对不上）时打印中文提示，带 pid、命令行和手工处置命令，并以非零退出，让调用方立刻知道卸载没完成。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`uninstall_one`、`run_uninstall_gateway`、`purge_files`、`gateway_installed`、`port_owned_by_gateway`）、`packaging/tests/install-stack.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`（卸载小节）

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（既有 stub harness：伪 `nanobot`/`python`/`pm2`/`ss`/`systemctl` + 临时 prefix/data_dir）。新增一例：伪网关「占用 18790 且 /health 返回 200」，断言卸载时先调用停止、端口复查在前、删目录在后；再一例：停止后端口仍被占 → 退出码 1 且数据目录未被删。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-uninstall-stops-orphan-gateway

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://git.dacentsoft.com:20443/cloud-ops/aiinfra/nanobot/projects/nanobot/-/merge_requests/4（内网 MR，head `c7d006516`，base `sync/v0.4.2`）· GitHub PR https://github.com/ftlgithub/nanobot/pull/31（同一 head）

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

- 阶段：merge → done
- 结论：QA **PASS_WITH_RISK**（full，7/7）；上轮 P1（macOS 直连 CLI 卸载门禁/端口反查失效）已修并复验承重，详见 `## QA Evidence` run 2
- MR：内网 MR !4 / GitHub PR #31，head `c7d006516` / base `sync/v0.4.2`（merge-base `125bf99dc`），7 文件 +342/−40；OPEN / MERGEABLE / CLEAN，0 未解决 thread，无 CI
- 独立验证：隔离 worktree `install-stack.test.sh` 385/0、`delivery.test.sh` 39/0、`model-e2e.test.sh` 49/0/1；反证去掉 `screen_uninstall` 的 `detect_env` → 378/7（恰 14f 的 7 条红）；macOS 真监听进程直连卸载四场景（停掉 → rc=0 且删目录；卡住 → rc=1 全保留；反证 rc=0 仍删且进程活着）；Kylin V11 真机 50/50（真 PM2 应用删除、真 systemd `disable --now` + 删单元、真 `ss`/`/proc` 反查、外部监听不杀、卡住 rc=1 全保留）
- 遗留风险（不阻塞）：文档 §11.1 新增句只对「还有其它组件被选中」成立，仅网关单组件时走「未选择任何组件」rc=0（什么都没删）；端口 pid 不可见时按「归属未知 = 本栈」拒绝删除（保守）；`port_owner` Linux 分支仍 `ss | grep | head`；macOS `--driver --action uninstall` 路径本轮未单独重跑（代码未变）；合并后需重出交付包
- 链接：内网 MR !4 · https://github.com/ftlgithub/nanobot/pull/31
- QA: full

## 交接（review → qa）

- 阶段：review → qa（增量复评通过，交 QA 真机复验；review 侧不合并）
- MR：内网 MR !4 / GitHub PR #31，head `826bc4713` / base `sync/v0.4.2`（较退回版 `d32e06393` 增量 3 文件 +54/−6，全量 7 文件 +301/−35）
- 上轮阻塞项 1 已修：`packaging/install-stack-gateway-stop.sh:64-71` 同进程组分支先 `gw_pid_is_ours "$pid"` 守卫，不匹配只提示不发信号并继续停止链（回归 14c3；反证去守卫 378/0→374/4 恰 4 条红）
- 上轮建议项 1 已修：`packaging/install-stack.sh:13-14` 模块缺失时入口兜底 `stop_gateway` 返回 1，`purge_files:1741` 用 `! declare -F gw_ports_taken` fail-closed（回归 14e；反证去门禁 378/0→376/2 恰 2 条红）
- 结论：增量复评 **APPROVE（建议）**，验收 7/7；GitHub review `6474055112`（COMMENTED，0 inline/0 未解决线程），内网 notes `12457`/`12458` 已回帖 resolve，review-gate pass；无 CI，MERGEABLE/CLEAN
- 独立验证：隔离 worktree `install-stack.test.sh` 378/0、`delivery.test.sh` 39/0、`model-e2e.test.sh` 49/0/1；新模块进交付清单/文档/e2e 装配已核对
- 遗留不阻塞：`purge_files:1741` 缺模块时统一文案仍写「网关仍占用端口」（Nit）；端口复查收紧为 18790/8765 任一监听即失败（保守，已记风险）；Kylin 真机端口反查与进程组行为留 QA
- QA: full（非测试 5 文件 > T0，含真机卸载行为）
- 阶段（qa 收口 2026-12-23）：qa → dev **FAIL（P1）**：Linux/Kylin 侧 7 条验收全过，但 macOS 直连 CLI 卸载路径（`uninstall-stack.sh`，文档 §11.1 的命令）因 `screen_uninstall` 未调 `detect_env`、`IS_DARWIN=0`，端口门禁与端口反查全失效，复现了本票事故（网关仍在跑、`DATA_DIR`/`PREFIX` 已删、rc=0）。详见 `## QA Evidence`；票已置 changes-requested。

## Review Digest
- 改动面：7 文件 +342/−40（`install-stack-gateway-stop.sh` 新增 110、`install-stack.sh` +29/−28、`install-stack.test.sh` +183/−8、交付装配 3 处与 2 份文档）；head `c7d006516` / base `sync/v0.4.2`
- 风险点：QA P1 已修并经反证承重；端口复查收紧为任一监听即拒绝删除；Linux 真机与真实 PM2/systemd 卸载未在本轮复测
- 证据：独立 worktree `install-stack.test.sh` 385/0、`delivery.test.sh` 39/0、`model-e2e.test.sh` 51/0/0；反证去 `screen_uninstall` 的 `detect_env` 385/0→378/7（恰 14f 7 条红），还原复绿；0 未解决线程、无 CI
- 建议先测：macOS 直连 CLI 卸载「端口仍占 → 不删/rc≠0」与「停掉后 rc=0 且删目录」两侧；Kylin 侧回归一次；同进程组 + 非本栈监听不杀不删
- 已知未覆盖：Linux 真机回归与真实 PM2/systemd 常驻卸载；端口 pid 不可见时按「归属未知 = 本栈」拒绝删除（票面风险已接受）
- 建议结论：APPROVE（建议），GitHub PR #31 review `6475104340`
- QA 建议：full（非测试 5 文件 > T0，含真机卸载行为）

## QA Evidence

- run 2 · head `c7d006516` · 2026-12-23 16:10 CST
- 历史：run 1 · head `826bc4713` · 2026-12-23 14:40 · **FAIL (P1)**：macOS 直连 CLI 卸载的 `screen_uninstall` 不调 `detect_env`，端口门禁与反查全失效（删目录 + rc=0，复现事故）；证据 `evidence/qa-nb-iw07-826bc4713/`
- **结论：** PASS_WITH_RISK
- **范围：** full（`qa-tier.sh suggest` → T1 `non_test_lines_over(187/30)` + `non_test_files_over(5/2)`，交接 `- QA: full` 只升不降取 full；预算 3600s，elapsed ≈1430s，未超）
- 改动面核对：7 文件 +342/−40 与本轮 Review Digest 一致；相对上版 head `826bc4713` 增量 3 文件 +41/−5（`install-stack.sh` 4 行、测试 +41、文档 §11.1 +1）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 先停进程 → 再复查端口 → 最后删 `DATA_DIR`/`PREFIX` | ✅ | Kylin K1 顺序断言 stop<7> recheck<8> data<9> prog<10>（真机真实 `ss`）；macOS `head-normal.log`：先 SIGTERM pid → 「网关端口已释放」→ 才删两个目录 |
| 2 | 停止链覆盖 PM2 → systemd → `nanobot gateway stop`，nbctl.sh 不得是唯一手段 | ✅ | K8 真 PM2 应用（`PM2_NS=qa07b`，脚本在 prefix 内）被 `pm2 delete` 删除、端口释放、目录删除、其余 20 个 PM2 应用计数不变；K4 真 systemd 单元 `disable --now` + 删单元 + 端口释放；K1 走 prefix 内 CLI stop |
| 3 | 状态文件已丢时按端口反查 pid 并校验后才 SIGTERM；对不上只提示 | ✅ | macOS `head-stuck.log`：lsof 反查到 pid、同进程组只对该 pid 发 SIGTERM；K2 真实 `ss -ltnp` + `/proc` 命令行校验后停掉孤儿；K3 外部监听（argv 不含 nanobot gateway）判「不属于本实例」不发信号、不删 |
| 4 | `purge_files` 只在端口不再被本栈网关占用后执行，否则跳过删除并失败 | ✅ | macOS `head-stuck.log` rc=1、`prefix`/`data` 全保留；K5 同侧；反证（去掉 `detect_env`）同一探针 → 「网关端口已释放」→ 两个目录被删、rc=0、网关仍在跑（复现 run 1 事故），门禁承重 |
| 5 | 停不掉时中文提示含 pid/命令行/下一步且非零退出；`rm -rf` 未删掉也算失败 | ✅ | `head-stuck.log`：`端口 29890：pid 33791` + 命令行原文 + `kill 33791`／`pm2 delete nanobot-gateway`／`systemctl stop nanobot-gateway.service`，`卸载未完成`、rc=1；K5 同侧；`rm -rf` 失败路径沿用 run 1 的 S6（`Directory not empty` → rc=1） |
| 6 | 既有边界：不执行 `pm2 save/resurrect/kill/startup`，不删外部/同名 PM2 | ✅ | K8 卸载日志零 `pm2 save/resurrect/kill/startup`、`pm2 jlist` 20 → 20；K3 外部监听进程存活、目录保留 |
| 7 | `install-stack.test.sh` 全绿、新增断言随票提交、卸载小节文档到位 | ✅ | 自建隔离 worktree：`install-stack.test.sh` 385/0、`delivery.test.sh` 39/0、`model-e2e.test.sh` 49/0/1；反证去 `detect_env` → 378/7（恰 14f 七条：mac 门禁退出码/lsof 探针/不报已释放/保留目录/未删/报活网关/不回落 Linux 探针）；文档 §11.1 已加端口门禁说明 |

**P1 复验（同一自写探针，四个场景）：**

- head `c7d006516` + 网关接受 SIGTERM（`head-normal.log`）：走 lsof 分支（netstat 0 次）→ 同进程组只向 pid 发 SIGTERM → 端口释放 → 删目录 → rc=0、进程已退
- head `c7d006516` + 网关忽略 SIGTERM（`head-stuck.log`）：rc=1、两个目录保留、进程仍在、提示含 pid/命令行/下一步
- 反证：head 去掉 `detect_env` + 网关接受 SIGTERM（`revert-normal.log`）：走 Linux `netstat` 分支（6 次）→ 误报「网关端口已释放」→ 删数据/程序目录 → rc=0，进程 **STILL RUNNING**（= run 1 的 P1）
- 反证：去掉 `detect_env` + 网关忽略 SIGTERM（`revert-stuck.log`）：同样 rc=0 + 两目录被删 + 进程仍在 → 与票面事故完全一致

**独立验证（不复用 dev 桩）：**

- **Kylin V11 真机**（root，真实 `ss`/`/proc`/`systemd`/`pm2 7.1.2`，隔离 prefix/data + 独立端口 28790/28765）：**50/50** —— K1 顺序与停机、K2 孤儿反查 + SIGTERM、K3 外部进程不杀、K4 真 systemd 单元、K5 卡住网关 rc=1 且目录原样、K6 仅网关单组件 `--keep gateway --purge --purge-data`（`未选择任何组件` rc=0，什么都没删）、K7 网关 + TTS 时同组合被端口门禁拒绝（rc=1、TTS 与 prefix/data 全保留）、K8 真 PM2 应用删除
- 本机 macOS 27：四场景直连 CLI（`uninstall-stack.sh`，文档 §11.1 的命令）真实监听进程 + 真 `lsof`/`ps`，无 `run` 状态文件
- 合并：`git merge-tree --write-tree origin/sync/v0.4.2 c7d006516` 无冲突（`7f263f9c`）
- PR：GitHub #31 OPEN / MERGEABLE / CLEAN、head `c7d006516`、reviews 2 COMMENTED（@ `826bc4713`、`c7d006516`）、0 review thread、无 CI

**证据：** `~/.orca/bots/qa-butler/evidence/qa-nb-iw07-c7d006516-verify2/`（`install-stack-head.log` 385/0、`install-stack-counterproof-revert.log` 378/7、`delivery-head.log` 39/0、`model-e2e-head.log` 49/0/1、`head-normal.log`、`head-stuck.log`、`revert-normal.log`、`revert-stuck.log`、`macos-repro.sh`、`fakegw.pl`、`kylin_probe.sh`、`kylin-probe-50.log`、`diffstat.txt`、`delta-826..c7d006516.diff`、`pr31.json`、`merge-tree.txt`）；隔离 worktree `/Users/ftl/.qa-nanobot-iw07-c7d006516`

**遗留风险：**

- **P3** 文档 §11.1 新增句「`--keep gateway --purge --purge-data` 会被端口门禁拒绝…非零退出」只对「还有其它组件被选中」成立；仅网关一个组件时先命中「未选择任何组件」→ rc=0（安全上什么都没删，但措辞不精确，K6 实测）
- **P3** `--keep gateway` + 其它组件被门禁拒绝时，提示统一写「网关仍占用端口」（K7 通过，文案未区分 keep 场景）
- **P3** 端口 pid 不可见时按「归属未知 = 本栈」拒绝删除（保守；票面风险已接受）
- **P3** `port_owner` Linux 分支仍是 `ss | grep | head -1`（SIGPIPE 模式，调用方 fail-closed，run 1 已记）
- 未覆盖：macOS `--driver --action uninstall` 路径本轮未单独重跑（代码未改，driver 自调 `detect_env`）；真实 PM2/systemd 只在 Kylin 覆盖，macOS 侧仍为进程探针；合并后需重出交付包
- 无 CI pipeline

## 交接（dev 返工收口 2026-12-23 · QA P1 macOS 门禁）

- 阶段：qa → dev 返工收口：QA P1（macOS 直连 CLI 卸载门禁与端口反查全失效）已修，票回 `in-review`，等 review 增量复评 + QA 复验
- 根因：`screen_uninstall` 只调 `init_defaults`、从不调 `detect_env`，`IS_DARWIN=0` → `port_in_use/port_owner/port_pid` 走 Linux `ss` 分支，macOS 上永远「端口空闲」。定向修法按 QA 验证口径：`screen_uninstall` 进入点先 `detect_env` 再 `init_defaults`，直连 CLI（`uninstall-stack.sh`）与 `--driver --action uninstall` 两条入口都先检测再判端口（driver 原 `detect_env` 未动，未重复探测逻辑）
- 回归用例：`packaging/tests/install-stack.test.sh` 新增 Darwin 用例（`lsof` stub 扩展 `FAKE_LSOF_PID`/`FAKE_LSOF_LOG`），断言走 lsof 反查、无「网关端口已释放」、`PREFIX`/`DATA_DIR` 保留、rc=1、不回落 Linux 探针
- P2 文档：`packaging/docs/INSTALL-STACK.zh-CN.md` §11.1 补「`--keep gateway --purge --purge-data` 被端口门禁拒绝属预期」
- 测试：`install-stack.test.sh` PASS=385/0（基线 378 + 新增 7）；`delivery.test.sh` PASS=39/0
- 真机探针（本机 macOS）：真监听 18895/18896 + 真 `lsof`/`ps`、无 `run` 状态文件 → 反查到 pid、rc=1、`PREFIX`/`DATA_DIR` 全保留；停掉监听后同命令 rc=0 并删目录
- 改动面（vs `origin/sync/v0.4.2` merge-base `125bf99dc`）：7 文件 +342/−40；本轮相对上版 head `826bc4713` 增量 3 文件 +41/−5（`install-stack.sh` 4 行、测试 +41、文档 §11.1 1 行）
- PR：GitHub #31 head `c7d006516`，两 remote 同 head；OPEN / MERGEABLE / CLEAN，0 review thread、无 CI
- 遗留：Linux 分支仅由 stub 套件覆盖、未在 Linux 实机复跑；探针用 python 监听器模拟网关（argv 含 `nanobot gateway`/`--config`）并忽略 SIGTERM，未覆盖真实 PM2/systemd 常驻；macOS 卸载现在多一次 `detect_env` 探测（`system_profiler` 等，百毫秒级）
- QA: full（复验重点：macOS 直连 CLI 卸载的「端口仍占 → 不删/rc≠0」与「停掉后 rc=0 且删目录」两侧，Kylin 侧回归一次）

## 交接（review → qa · QA P1 增量复评）

- 阶段：review → qa（QA P1 macOS 门禁失效已修，交 QA 复验；review 侧不合并）
- MR：内网 MR !4 / GitHub PR #31，head `c7d006516` / base `sync/v0.4.2`（较上版 `826bc4713` 增量 3 文件 +41/−5，全量 7 文件 +342/−40）
- QA P1 已修：`packaging/install-stack.sh:1778-1779` `screen_uninstall` 改为 `detect_env; init_defaults`；直连 CLI 与 driver 两条卸载入口在 `port_in_use`/`port_owner`/`port_pid` 判分支前已置 `IS_DARWIN`，macOS 走 lsof 反查与端口门禁
- 回归与反证：`install-stack.test.sh` 新增 14f（Darwin + stuck 网关 + lsof stub 扩展 `FAKE_LSOF_PID`/`FAKE_LSOF_CMD`/`FAKE_LSOF_LOG`）；仅去掉 `detect_env` → 385/0→378/7（恰 14f 7 条红），还原 385/0
- 结论：增量复评 **APPROVE（建议）**，验收 7/7；GitHub review `6475104340`（COMMENTED @ head，0 inline/0 未解决线程），内网 MR !4 0 unresolved、`review-gate.sh` pass；无 CI、MERGEABLE/CLEAN
- 独立验证：隔离 worktree `install-stack.test.sh` 385/0、`delivery.test.sh` 39/0、`model-e2e.test.sh` 51/0/0；PR diff 无票面文件
- 遗留不阻塞：直连卸载多一次 `detect_env` 探测（百毫秒级）；QA 已记 P3（提示语/文档端口写死 18790/8765、`port_owner` Linux 分支 SIGPIPE 模式）；Linux 真机回归与真实 PM2/systemd 常驻交 QA
- QA: full（非测试 5 文件 > T0，含真机卸载行为）

## Worker Report

```
tests: install-stack.test.sh PASS=385 FAIL=0（基线 378/0，新增 7 条断言）；delivery.test.sh PASS=39 FAIL=0
tdd: seam=packaging/tests/install-stack.test.sh（扩展 lsof stub 支持 FAKE_LSOF_PID/FAKE_LSOF_LOG）；先红=新增 14f 在 head 826bc4713 上 7/7 FAIL，rc=0 且输出「网关端口已释放→已删除 程序目录/数据目录→卸载完成」与 QA 现场一致；后绿=修复后 7/7 通过，全套 385/0
design-delta: 票面 Design 为 n/a；根因修复=通过；回归用例=通过；P2 文档=通过；未覆盖=无
```

## Outcome

MR !31 merged by merge-butler at 7c8d708; tests: bash packaging/tests/install-stack.test.sh PASS
