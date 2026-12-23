# 07: 卸载器必须停掉本栈网关（含非 PM2/systemd 的后台守护实例）

**What to build:** 在 Kylin 上执行 `uninstall-stack.sh --yes --keep tts,asr --purge --purge-data` 返回 0，但网关进程仍在运行、18790/8765 仍被占用，只能人工 `kill`；更糟的是卸载已经先删了数据目录与程序目录，状态文件随之消失，进程变成「没有状态文件的孤儿」，此后任何 `gateway stop` 都找不到它。改完之后：卸载 gateway 时，不管这个实例是 PM2 应用、systemd 单元，还是安装器自己用 `nanobot gateway --background` 起的后台守护进程，都必须被真正停掉；只要端口还被本栈网关占着，就不许删目录、不许返回 0；确实停不掉（权限不足、pid 与命令行对不上）时打印中文提示，带 pid、命令行和手工处置命令，并以非零退出，让调用方立刻知道卸载没完成。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`uninstall_one`、`run_uninstall_gateway`、`purge_files`、`gateway_installed`、`port_owned_by_gateway`）、`packaging/tests/install-stack.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`（卸载小节）

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（既有 stub harness：伪 `nanobot`/`python`/`pm2`/`ss`/`systemctl` + 临时 prefix/data_dir）。新增一例：伪网关「占用 18790 且 /health 返回 200」，断言卸载时先调用停止、端口复查在前、删目录在后；再一例：停止后端口仍被占 → 退出码 1 且数据目录未被删。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-uninstall-stops-orphan-gateway

> ✅
**Status:** review-approved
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

- run 1 · head 826bc4713 · 2026-12-23 14:40
- **结论：** FAIL（P1；Linux/Kylin 侧 7 条全过，macOS 直连 CLI 卸载路径上门禁失效并复现原事故）
- **范围：** full（`qa-tier.sh suggest` = T1 + 交接 `- QA: full`，只升不降取 full；预算 3600s，elapsed ≈1700s，未超）
- 改动面核对：7 文件 +301/−35 与 Review Digest 一致（`install-stack-gateway-stop.sh` 新增 110、`install-stack.sh` +27/−26、测试 +145/−5、装配 3 处 + 2 份文档）

### 验收矩阵

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 先停进程 → 再复查端口 → 最后删 `DATA_DIR`/`PREFIX`（stub 网关可测） | ✅ Linux/Kylin | 自写探针 S1 顺序 7<8<12<13、K1；`install-stack.test.sh` 378/0 |
| 2 | 停止链覆盖 PM2 → systemd → `nanobot gateway stop`，nbctl.sh 不得是唯一手段 | ✅ | K1（prefix 无 nbctl.sh 仍停掉）、K4（真实 systemctl `disable --now` + 删单元）；PM2 腿只在既有 344+ 断言里（本机与 Kylin 均无 pm2） |
| 3 | 状态文件已丢时按端口反查 pid 并校验后才 SIGTERM，对不上只提示 | ✅ Linux ❌ macOS | K2/S2（真实 `ss -ltnp` 反查 + `/proc` 命令行校验，反查后进程消失）、S3/S4（外部进程、另一个 nanobot 实例都不发信号）；macOS 见下缺陷 |
| 4 | `purge_files` 只在 18790/8765 都不再被本栈网关占用后才执行，否则跳过删除并失败 | ✅ Linux ❌ macOS | S5/K5（端口仍占 → 目录原样、rc=1）；macOS 复现见缺陷 |
| 5 | 停不掉时中文提示含 pid/命令行/下一步且整单非零；`rm -rf` 未删掉也算失败 | ✅ Linux ❌ macOS（网关腿） | S2b/K5（pid+原始命令行+`kill`/`pm2 delete`/`systemctl stop`，rc=1，无「卸载完成」）、S6（`Directory not empty` → rc=1「删除失败」） |
| 6 | 既有边界：无 `pm2 save/resurrect/kill/startup`，不删外部/同名 PM2 | ✅ | S9（pm2 调用日志零全局命令、零 `pm2 delete`）+ 既有断言全绿 |
| 7 | `install-stack.test.sh` 全绿、新增断言随票提交、卸载小节文档到位 | ✅ | head 378/0、真实合并树 378/0、`delivery.test.sh` 40/0；文档三条新段落 + 交付说明新模块 |

### 缺陷

**P1 · macOS 直连 CLI 卸载路径上门禁与反查全部失效（删除仍在运行的网关目录、rc=0）**
- 环境：macOS 27.0（文档「已实测平台」）· `bash packaging/uninstall-stack.sh --yes --purge --purge-data`（文档 §11.1 写的就是这条命令）
- 步骤：真实网关进程（argv0 = `python -m nanobot gateway --foreground --workspace <data>/workspace --config <data>/config.json`，占 28790/28765，`/health` 200）在跑；`<data>/run` 不存在（状态文件已丢，即本票现场）；执行上面这条卸载命令
- 预期：`AC#4` 端口仍被占 → 不删 `DATA_DIR`/`PREFIX`、rc≠0；`AC#3` 从端口反查并校验后 SIGTERM
- 实际：打印「网关端口已释放」→ 删数据目录 → 删程序目录 → 「卸载完成」，rc=0，网关进程仍活着（`STILL RUNNING`），状态文件随之消失 → 与本票要修的事故完全一致
- 根因：`screen_uninstall()` 只调 `init_defaults`，**从不调 `detect_env`**，`IS_DARWIN` 保持 0（`install-stack.sh:409`）；`port_in_use/port_owner/port_pid` 因此走 Linux `ss`/`netstat` 分支，在 macOS 上永远「端口空闲」。WebUI 驱动路径（`--driver --action uninstall`）调了 `detect_env` 所以正常，只有直连 CLI/TUI 路径中招；dev 的用例桩了 `ss` 与 `uname`，看不到这个分支
- 验证修复口径：仅把 `detect_env` 加进 `screen_uninstall`（`/tmp/cp07fix`）后同一复现脚本 → 网关被停（同进程组只对 pid 发 SIGTERM）、端口释放、rc=0
- 证据：`evidence/qa-nb-iw07-826bc4713/repro-macos-head.log`（STILL RUNNING + DELETED×2 + rc=0 + netstat 被调用 6 次）、`repro-macos-fix-detect_env.log`、`probe-darwin-32.log`（32/47，15 红全由此）、`probe-linux-47.log`（47/47）

### 独立验证（不复用 dev 桩）

- 自写探针（真实监听进程 + 真实 lsof/ps；Linux 分支用「把本机真实监听渲染成 `ss -ltnp` 格式」的 ss 桩）：macOS 上 Linux 逻辑 **47/47**；本机 macOS 真实路径 **32/47**（15 红全为上述缺陷）
- **Kylin V11 真机**（root，真实 `ss`/`/proc`/`systemd`，隔离 prefix/data + 独立端口）：**31/31** —— K1 顺序与停机、K2 孤儿反查+SIGTERM、K3 外部进程不杀、K4 真 systemd 单元 `disable --now`+删单元+端口释放、K5 卡住网关 rc=1 且目录原样
- 反证：去掉 `gw_stop_listener` 的 `gw_pid_is_ours` 守卫 → 另一个 nanobot 实例被 SIGTERM 且目录被删（4 红）；去掉 `purge_files` 端口门禁 → `--keep gateway` 时 TTS 目录被删（3 红）。守卫与门禁均承重
- 反证未能复现：`port_in_use/port_pid` 旧 `grep|head` 的 SIGPIPE 误报，本机 macOS lsof 与 Kylin ss 各 300 次均 0 次误报（改动方向正确，但「1/15」这个数字未能独立复现）
- 合并与套件：`git merge-tree origin/sync/v0.4.2 826bc4713` 无冲突；真实合并 `b9bbd8dad` 上 `install-stack.test.sh` 378/0、`delivery.test.sh` 40/0、`model-e2e.test.sh` 49/0/1（首跑 31/18 为既有 flaky，第二次即绿；head 单独跑亦 49/0/1）
- PR：GitHub #31 OPEN/MERGEABLE/CLEAN、head `826bc4713`、7 文件、0 未解决 thread、review COMMENTED、无 CI

### 遗留风险

- **P2**：`--keep gateway --purge --purge-data` 现在必然 rc=1（AC#4 使然），但文档 §11.1 没写这个组合会被拒；升级/迁移场景里可能被当成 bug
- **P3**：文档与提示把端口写死成 18790/8765，而向导支持 `--gw-port/--ws-port`（本轮探针用 28790/28765，提示语仍写 18790/8765）
- **P3**：`port_owner` 的 Linux 分支仍是 `ss | grep | head -1`（本票修的是 `port_in_use`/`port_pid`/`pid_uses_data_dir`）；调用方 fail-closed，暂无实际影响，但属同一 SIGPIPE 模式
- **P3**：`delivery.test.sh` 未断言交付清单含 `install-stack-gateway-stop.sh`（兜底只有 `build-delivery.sh --check` 的 required_files 与卸载时的 fail-closed）；合并后需重出交付包，否则测试人员手里还是旧卸载逻辑
- 未覆盖：真实 PM2 常驻的卸载（本机与 Kylin 均无 pm2，只有桩断言）；`--driver` WebUI 卸载路径的 macOS 分支未单独跑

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
