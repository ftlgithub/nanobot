# 08: WebUI 卸载六屏与卸载任务

**What to build:** 在同一个 WebUI 里加卸载模式：顶栏胶囊切换（切换前确认重置未提交表单），六屏为检测本栈组件、组件清单（默认全选，取消即保留）、删除选项（程序文件默认否；数据目录默认否且需二次确认并显示路径）、摘要（列出 PM2 应用 / systemd 单元 / 容器 / 目录，注明不动其他 PM2）、执行、结果（已删除 / 保留 / 失败）。卸载复用安装的任务锁、事件、日志、刷新恢复和结果下载，只是 `mode=uninstall`；页面形态对照 `uninstall.html` 原型。

**Blocked by:** 04, 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-webui-uninstall

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/10

- [x] 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步。
- [x] 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰。
- [x] 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径。
- [x] 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用。
- [x] 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败。
- [x] 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径。
- [x] HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装流程（06、07）。
- 卸载非本栈应用。

**风险**

- 数据目录删除不可恢复；默认关闭与二次确认不能被前端状态绕过，后端必须以服务端状态为准。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，7/7）→ ready-to-merge
- head：`04061fa34`（PR #10 merge commit，parents `7a7fd5e7d` + `5933e3470`；base `sync/v0.4.2` 5933e3470；9 文件 +1878/−56，非测试 6 文件 +1012/−53；交接 `QA: full`）
- 复核：delta 仅解冲突合并——`app.js` +31（合入 ticket 10 已验 result 屏 `schedulePoll()`/`clearError`/`pollOnce`/`downloadReport`）与 `test_state.mjs` +275（incoming harness + 两侧用例），`state.js`/`styles.css`/server/其余测试零改动；`loadState` 同时保留 result `schedulePoll()` 与 detect `needsDetect()`；`updateProgressView()` 内 `const uninstall` 仍在（app.js:1014）
- 独立复测：隔离 worktree `node --test test_state.mjs` 38/38；`unittest` 41/41（py3.9.6 / py3.11；py3.12 1 次既有 flaky 见 QA Evidence）；真实服务+自有桩 HTTP 黑盒 84/84；真实 `install-stack.sh` 驱动集成 27/28（唯一红=兄弟前缀旧 P3）；Chrome headless UI 探针 42/42；ticket 10 结果屏退出探针 20/20（默认无 keep-alive 5 轮、keep-alive 结果屏、陈旧错误横幅、refresh 到 result 后退出转关）
- 反证：删 `loadState` result 分支 `schedulePoll()` → 1 红（refresh-result 转关）；删 `updateProgressView()` 内 `const uninstall` → 7/38 `not ok`；停用 `loadState` detect 分支 → 0 红（既有 P3 覆盖缺口，由 UI 探针覆盖）
- 硬校验：PR #10 `OPEN / MERGEABLE / CLEAN`，head `04061fa34` 与 `git ls-remote` / REST 一致；review threads 1 resolved / 0 未解决；comments 2 / reviews 3 COMMENTED / checks 0；与当前 `origin/sync/v0.4.2 faec9f826` `merge-tree` 无冲突
- 遗留风险：P2 数据删除/程序文件删除强制联动（未改，沿用上轮）；P3 外部 PM2 兄弟前缀归属（04 既有）/文案视觉小差/py3.12 既有 `commands.log` 读空 flaky；未真机 Kylin/root 实测（归 09）
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/10 / 证据 `~/.orca/bots/qa-butler/evidence/qa-iw08-04061fa34/`

## Review Digest
- 改动面：app.js/state.js/styles.css + server http/state/task + tests（9 文件；非测试 6 文件 +1012/−53）
- 返工 delta（7a7fd5e7d→04061fa34 merge）：app.js +31（合入 ticket 10 已评审 result 轮询/clearError/pollOnce/downloadReport），test_state.mjs +275（incoming harness + 08/10 两侧用例保留）
- 风险点：进度屏渲染（安装/卸载共用）、数据目录二次确认、客户端路径拒绝、result 屏服务退出轮询
- 建议先测：启动卸载任务→进度屏/日志/失败/刷新恢复；模式切换重置；`data_dir` 字段 400；result 屏服务退出切换
- 已知未覆盖：真实浏览器逐屏视觉对照未重跑（沿用此前 QA 证据）
- Blocker：上轮 `app.js:1014` `uninstall` 未定义已修，反证删行→1 红证实承重；本次 merge 保留该修复
- 反证：删 `uninstall` 定义恰 1 红 ReferenceError、HTTP 41/41 + 前端 38/38 全绿
- QA 建议：full

## Worker Report

status: done — merged origin/sync/v0.4.2 into feat/08-webui-uninstall, resolved both conflicts preserving both sides, pushed, PR #10 mergeable CLEAN
branch: feat/08-webui-uninstall @ 04061fa34 (merge parents 7a7fd5e7d + 5933e3470)
mr: https://github.com/ftlgithub/nanobot/pull/10 (head 04061fa34, MERGEABLE/CLEAN; conflict-resolution comment posted)
tests: node --test packaging/webui/tests/test_state.mjs → 38 pass / 0 fail (34 baseline + 4 incoming service-lifecycle tests); python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' → Ran 41 tests OK (includes HTTP black-box test_http.py)
acceptance: 7/7 unchanged, ticket/spec files not edited by worker; app.js loadState keeps both incoming result-screen schedulePoll() and ticket needsDetect(app.state); test_state.mjs withApp keeps timer cleanup + incoming method field/handlers.fetch, and retains both ticket-08 uninstall tests and ticket-10 no-keep-alive/keep-alive tests; pollOnce/downloadReport/showFatal carry incoming fix
risks: untracked .omo/ left uncommitted; merge commit carries sync/v0.4.2 ticket-file updates from incoming branch (.scratch status/handoff), not authored by worker; merge-only change, no new browser visual QA rerun
questions: none
poteto: poteto-mode, bug-fix, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: 顶栏胶囊模式切换+切换确认重置 通过(未改动，合并保留); 卸载步骤条六步 通过(未改动); 1 检测 通过(未改动); 2 清单 通过(未改动); 3 选项(程序文件默认否/数据目录默认否+路径警告+二次确认) 通过(未改动); 4 确认(PM2/systemd/容器/目录+不动其他 PM2) 通过(未改动); 5 执行(复用执行屏+失败操作条) 通过(未改动); 6 结果(已删除/保留/失败) 通过(未改动); 640px 顶栏响应式 通过(未改动); 合并后整屏浏览器视觉对照 未覆盖(本次仅合并冲突解决，两侧代码均为此前 QA/Review 已验版本)

## Rework Log

- 2026-12-20 review REQUEST_CHANGES（PR #10 `6425364603` @ head `23da88ab1`）→ `changes-requested`：Blocker `packaging/webui/app/app.js:1010` `updateProgressView()` 引用未定义的 `uninstall`（仅为 `renderProgress()` 局部变量），进度屏渲染（安装/卸载）抛 `ReferenceError: uninstall is not defined`，验收 5 不满足；thread `PRRT_kwDOTbCFTc7GiRS_`（discussion `r4989148495`）。
- 2026-12-20 返工派工：worker `ctx_83e26017a0fa`（`opencode-go/deepseek-v4.1-flash`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/08-webui-uninstall`，定向只修该 thread（`updateProgressView()` 内取 `uninstall = app.state.mode === "uninstall"` + 补进度屏 DOM 回归用例）；允许改动面 `packaging/webui/app/`、`packaging/webui/tests/`；PR #10 自动更新，不新建 MR。
- 2026-12-20 返工收口：worker `ctx_83e26017a0fa` done，head `7a7fd5e7d`（PR #10 自动更新）；`updateProgressView()` 内定义 `uninstall`（app.js:1003），新增安装/卸载进度屏 DOM 回归用例（前端 34/34、HTTP 41/41，report-check rc=0）；端口 pass 置 in-review，thread `PRRT_kwDOTbCFTc7GiRS_` 待 reviewer 复核 resolve。
- 2026-12-20 merge 门禁退回 `changes-requested`（PR #10 `issuecomment-7872647434` @ head `7a7fd5e7d`）：`mergeable=false`/`dirty`，与 `origin/sync/v0.4.2 656c0bfa0` 在 `packaging/webui/app/app.js`（`loadState`：main 侧 result `schedulePoll()` vs 本票 `needsDetect`）与 `packaging/webui/tests/test_state.mjs` 冲突。
- 2026-12-20 返工派工（解冲突）：worker `ctx_c9beeba53448`（`opencode-go/deepseek-v4.1-flash`，run `run_b8bf4df9387e`/task `task_ed039444e1f2`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/08-webui-uninstall`，只做合并 `origin/sync/v0.4.2` 并保留双方语义（`schedulePoll()` + `needsDetect`，两侧测试都保留），允许改动面 `packaging/webui/app/app.js`、`packaging/webui/tests/test_state.mjs`；PR #10 自动更新，不新建 MR。
- 2026-12-20 解冲突收口：worker `ctx_c9beeba53448` done，merge commit `04061fa34`（parents `7a7fd5e7d`+`5933e3470`，PR #10 自动更新，MERGEABLE/CLEAN）；两处冲突合并保留双方语义，前端 38/38、HTTP 41/41（report-check rc=0）；端口 pass 置 in-review。

## QA Evidence

- run 1797706481 · head `04061fa34` · 2026-12-20 03:02 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（返工复验 merge 解冲突 head `04061fa34`；PR #10 9 文件 +1878/−56，非测试 6 文件 +1012/−53；delta 仅 `app.js` +31、`test_state.mjs` +275 与票面；交接 `QA: full`）
- MR：https://github.com/ftlgithub/nanobot/pull/10 `OPEN`，head `04061fa34`（`git ls-remote` 一致），base `sync/v0.4.2` 5933e3470；review threads 1 已 resolve / 0 未解决；comments 2 / reviews 3 COMMENTED / checks 0（GraphQL+REST 独立回读）；`MERGEABLE / CLEAN`，与当前 `origin/sync/v0.4.2 faec9f826` `merge-tree` 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步 | ✅ | UI 探针 42/42：取消 confirm 保持安装模式且 0 次 `/api/mode`；确认后六步=1 检测/2 清单/3 选项/4 确认/5 执行/6 结果（`01-uninstall-detect.png`）；HTTP 84/84 覆盖 `/api/mode` 清空安装/卸载草稿与检测 |
| 2 | 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰 | ✅ | 3 已装勾选、STT disabled+灰+未检测到原因；取消 TTS 后服务端 `components=gateway,asr`、侧栏/摘要无 `nanobot-tts`、结果「TTS·保留·按选择保留」、argv `--keep tts,stt`（`02`/`16-result-kept-tts.png`） |
| 3 | 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径 | ✅ | 默认两删除框未勾；勾数据→显示确认+实际路径、Next disabled 点不进；确认后前进；摘要列出程序/数据实际路径与「已二次确认」（`03`–`06`）。**P2 联动缺陷见下（沿用上轮，未改）** |
| 4 | 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用 | ✅ | 摘要含 `nanobot-gateway`/`nanobot-tts`、`*.service`、`qwen3-asr（保留镜像）`、purge 时程序目录/数据目录；note 含「只操作本栈应用；不会改动其他 PM2 应用与 dump.pm2」（`06`/`07`） |
| 5 | 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败 | ✅ | 真实 Chrome 42/42：`正在卸载`、步骤标题、进度/耗时、日志 XSS 纯文本、暂停/恢复滚动、刷新同 task-1（invocations=1）、失败四操作 retry/skip/abort/view-log、结果三态胶囊、完整日志、报告下载字节一致、完成关闭（`08`–`15`）；另跑 ticket 10 结果屏探针 20/20（默认无 keep-alive 5 轮全转关、keep-alive 结果屏全功能、陈旧错误横幅清空、refresh 到 result 后退出转关；`t10/ui-probe-t10.log`） |
| 6 | 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径 | ✅ | 真实驱动+假 PM2：外部 `nanobot-gateway` 未调用 `pm2 delete`，日志「不属于本栈…保留」、failed rc1；`/api/form`、`/api/task`、`/api/validate` 拒路径（HTTP 84/84）。**P3 兄弟前缀边界见下** |
| 7 | HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过 | ✅ | 隔离 worktree @ `04061fa34`：`node --test test_state.mjs` 38/38；`unittest` 41/41（py3.9.6/3.11；py3.12 既有 flaky 见下）；独立 HTTP 84/84、真实驱动 27/28（唯一红=P3）、Chrome UI 42/42、ticket 10 探针 20/20 |

### 缺陷 / 风险
- **P2（沿用上轮，merge 未触及）· 数据删除与程序文件删除强制联动**：勾「同时删除数据目录」自动勾「同时删除程序文件」；取消数据后 `purge` 仍 true；取消程序文件会连带清掉数据确认；`state.py` `purge = purge or purge_data`，数据-only 删除不可达（期望按原型/故事 29 独立选择）。证据：`ui-probe.log` OBSERVE `data-delete-coupling-*`、`http-probe.log` 强制 `--purge`、`04`/`05` 截图；因摘要/开始前可见定 P2。
- **P3（04 既有）· `remove_pm2_app` 前缀匹配**：外部同名 PM2 路径 `$PREFIX-other/...` 会被 `case "$path" in "$a"*)` 误判本栈并 `pm2 delete`（`real-driver-probe.log` sibling 红）；普通外部路径已正确拒绝；`install-stack.sh` 未在本票改动。
- **P3（沿用上轮）· 文案/视觉**：失败进度标题显示内部 id `步骤 uninstall_gateway 执行失败`；真实卸载报告标题仍 `# 安装报告`；对照原型检测行用完整组件名/PM2·systemd 句、执行步名中文标题、`.step .name` 92px vs 原型 120px；无新 token/组件/依赖/外链，23 组计算样式 token 一致，900/640 断点与 1280/800/640/390 无横向溢出。
- **P3 · py3.12 既有 flaky**：`test_http.py:815` 在 `wait_until(commands.log 存在)` 后立即 `json.loads`，`stub-driver.sh` `printf > commands.log` 先建后写的窗口读到空串 → `JSONDecodeError`（subtest abort）。本轮 py3.12 全量 1 错；定向重跑 1 红 1 绿；py3.9.6/3.11 全绿；`test_http.py` 不在本次 delta 内。
- **P3 · 覆盖缺口**：`loadState` 的 detect 自动分支（`needsDetect`）无定向用例（反证停用该分支 38/38 全绿），行为由 Chrome UI 探针检测流覆盖。
- 反证（均在本轮隔离 worktree）：CP-A 删 `loadState` result 分支 `schedulePoll()` → 1 红（test 35 refresh-result 转关）；CP-C 删 `updateProgressView()` 内 `const uninstall` → 7/38 `not ok`。
- 未覆盖：Kylin V11 真机/root/真实 PM2·systemd·docker·GPU（归 09）；非 headless/弱网未测；本机无 gh CLI login，PR 用 token REST/GraphQL 回读；checks 为空。

### 证据
- `~/.orca/bots/qa-butler/evidence/qa-iw08-04061fa34/`：`SUMMARY.md`、`brief.txt`、`delta-stat.txt`/`delta-code.diff`、`merge-tree-check.txt`、`node-test.log`（38/38）、`unittest-py3.log`/`unittest-python3.11.log`（41/41）、`unittest-python3.12.log`+`unittest-py312-rerun1/2.log`（既有 flaky）、`http-probe.log`+`http-probe-results.json`（84/84）、`real-driver-probe.log`+`real-driver-results.json`（27/28）、`ui-probe.log`+`ui-probe-results.json`（42/42）、`t10/ui-probe-t10.log`+`t10/ui-probe-results.json`（20/20）、截图 `01`–`17`/`proto-*`/`t10/01`–`06`、`cpA-node.log`/`cpB-node.log`/`cpC-node.log`、`pr10.json`/`pr10-files.json`/`pr10-graphql.json`
- 隔离 worktree `/Users/ftl/.qa-nanobot-iw08-04061fa34`（head `04061fa34`）

## Outcome

MR !10 merged by merge-butler at 4417feb6d (head 04061fa34, base sync/v0.4.2); tests: node --test packaging/webui/tests/test_state.mjs 38/38 PASS + python3.11 -m unittest discover -s packaging/webui/tests -p 'test_*.py' 41/41 PASS, verified on clean worktrees of both head 04061fa34 and merge commit 4417feb6d
