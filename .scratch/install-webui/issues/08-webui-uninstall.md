# 08: WebUI 卸载六屏与卸载任务

**What to build:** 在同一个 WebUI 里加卸载模式：顶栏胶囊切换（切换前确认重置未提交表单），六屏为检测本栈组件、组件清单（默认全选，取消即保留）、删除选项（程序文件默认否；数据目录默认否且需二次确认并显示路径）、摘要（列出 PM2 应用 / systemd 单元 / 容器 / 目录，注明不动其他 PM2）、执行、结果（已删除 / 保留 / 失败）。卸载复用安装的任务锁、事件、日志、刷新恢复和结果下载，只是 `mode=uninstall`；页面形态对照 `uninstall.html` 原型。

**Blocked by:** 04, 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-webui-uninstall

> 🟡
**Status:** in-progress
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

- 阶段：merge 门禁退回（解冲突）→ in-review
- 结论：已合并 `origin/sync/v0.4.2` 解冲突并推送，PR #10 head `04061fa34`，`MERGEABLE / CLEAN`
- head：`04061fa34`（merge commit，parents `7a7fd5e7d` + `5933e3470`；PR #10 base `sync/v0.4.2`）
- 冲突与处理：`packaging/webui/app/app.js`（`loadState` 同时保留 incoming result 屏 `schedulePoll()` 与本票 `needsDetect`）；`packaging/webui/tests/test_state.mjs`（`withApp` 保留 timer 清理 + incoming `method` 字段/`handlers.fetch`，并同时保留 08 卸载用例与 10 no-keep-alive/keep-alive 用例）；`pollOnce`/`downloadReport`/`showFatal` 携带 incoming 修复
- 测试：`node --test packaging/webui/tests/test_state.mjs` 38 pass / 0 fail（34 baseline + 4 incoming）；`python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'` 41 tests OK（含 HTTP 黑盒 `test_http.py`）
- 硬校验：PR #10 head `04061fa34`（与 `git ls-remote` 一致）、`mergeable=MERGEABLE / mergeStateStatus=CLEAN`、review threads 1 已 resolve / 0 未解决；worker 九行 report-check rc=0
- 遗留风险：合并提交带入 incoming 分支的 `.scratch` 票面更新（非 worker 编写）；本次仅解冲突，未重跑浏览器视觉对照（两侧代码均为此前 QA/Review 已验版本）；untracked `.omo/` 未提交
- 链接：https://github.com/ftlgithub/nanobot/pull/10

## Review Digest
- 改动面：app.js/state.js/styles.css + server http/state/task + tests（9 文件；非测试 6 文件 +1012/−53）
- 返工 delta：app.js +1（updateProgressView 内定义 uninstall）、test_state.mjs +92（2 条安装/卸载进度屏 DOM 回归）
- 风险点：进度屏渲染（安装/卸载共用）、数据目录二次确认前后端口径、客户端路径拒绝
- 建议先测：启动卸载任务→进度屏渲染/日志轮询/失败重试/刷新恢复；模式切换重置；`data_dir` 字段 400
- 已知未覆盖：真实浏览器逐屏视觉对照未做
- Blocker：上轮 `app.js:1010` `uninstall` 未定义已修（head `7a7fd5e7d`），反证删行→2 红证实承重，已 resolve thread；本次 APPROVE
- 反证：删服务端二次确认 gate / 放行 `data_dir` 字段各恰红 1 条；HTTP 41/41 + 前端 34/34 全绿
- QA 建议：full（复评进度屏 DOM 路径 + 补 uninstall.html 视觉对照）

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

- run 1797704069 · head `7a7fd5e7d` · 2026-12-20 02:34 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #10 9 文件 +1878/−56；非测试 6 文件 +1012/−53；交接 `QA: full`）
- MR：https://github.com/ftlgithub/nanobot/pull/10 `OPEN`，head `7a7fd5e7d`（`git ls-remote` 一致），base `sync/v0.4.2` 3580166；review threads 1 已 resolve / 0 未解决；comments 0 / reviews 2 COMMENTED / checks 0（GraphQL+REST 独立回读）；**mergeable=false (dirty)** 与当前 `origin/sync/v0.4.2 656c0bfa` 冲突（见下）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步 | ✅ | UI：取消 confirm 保持安装模式且 0 次 `/api/mode`；确认后六步=1 检测/2 清单/3 选项/4 确认/5 执行/6 结果（`01-uninstall-detect.png`）；HTTP：`/api/mode` 清空安装/卸载草稿与检测（`ui-probe.log`/`http-probe.log`） |
| 2 | 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰 | ✅ | 3 已装勾选、STT disabled+灰+未检测到原因；取消 TTS 后服务端 `components=gateway,asr`、侧栏/摘要无 `nanobot-tts`、结果「TTS·保留·按选择保留」、argv `--keep tts,stt`（`02`/`16-result-kept-tts.png`） |
| 3 | 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径 | ✅ | 默认两删除框未勾；勾数据→显示确认+实际路径、Next disabled 点不进；确认后前进；摘要列出程序/数据实际路径与「已二次确认」（`03`–`06`）。**P2 联动缺陷见下** |
| 4 | 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用 | ✅ | 摘要含 `nanobot-gateway`/`nanobot-tts`、`*.service`、`qwen3-asr（保留镜像）`、purge 时程序目录/数据目录；note 含「只操作本栈应用；不会改动其他 PM2 应用与 dump.pm2」（`06`/`07`） |
| 5 | 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败 | ✅ | 真实 Chrome：`正在卸载`、步骤标题、进度/耗时、日志 XSS 纯文本、暂停/恢复滚动、刷新同 task-1（invocations=1）、失败四操作 retry/skip/abort/view-log、结果三态胶囊、完整日志、报告下载字节一致、完成关闭（`08`–`15`） |
| 6 | 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径 | ✅ | 真实驱动+假 PM2：外部 `nanobot-gateway` 未调用 `pm2 delete`，日志「不属于本栈…保留」、failed rc1；`/api/form`、`/api/task`、`/api/validate` 拒路径（HTTP 84/84）。**P3 兄弟前缀边界见下** |
| 7 | HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过 | ✅ | `node --test test_state.mjs` 34/34；`unittest` 41/41（3.9.6/3.11/3.12）；独立 HTTP 84/84、真实驱动 27/28、Chrome UI 42/42 |

### 缺陷 / 风险
- **P2 · 数据删除与程序文件删除强制联动**：勾「同时删除数据目录」自动勾「同时删除程序文件」；取消数据后 `purge` 仍 true；取消程序文件会连带清掉数据确认；`state.py` `purge = purge or purge_data`，数据-only 删除不可达（期望按原型/故事 29 独立选择）。证据：`ui-probe.log` OBSERVE `data-delete-coupling-*`、`http-probe.log` 强制 `--purge`、`04`/`05` 截图；因摘要/开始前可见定 P2。
- **P3（04 既有）· `remove_pm2_app` 前缀匹配**：外部同名 PM2 路径 `$PREFIX-other/...` 会被 `case "$path" in "$a"*)` 误判本栈并 `pm2 delete`（`real-driver-probe.log` sibling 红）；普通外部路径已正确拒绝；`install-stack.sh` 未在本票改动。
- **P3 · 文案/视觉**：失败进度标题显示内部 id `步骤 uninstall_gateway 执行失败`；真实卸载报告标题仍 `# 安装报告`；对照原型检测行用完整组件名/PM2·systemd 句、执行步名中文标题、`.step .name` 92px vs 原型 120px；无新 token/组件/依赖/外链，23 组计算样式 token 一致，900/640 断点与 1280/800/640/390 无横向溢出。
- **合并风险（重要）**：试并 `origin/sync/v0.4.2 656c0bfa` 在 `packaging/webui/app/app.js`（`loadState`：main `screen==="result" -> schedulePoll()` vs 分支 `needsDetect`）和 `packaging/webui/tests/test_state.mjs` 冲突；必须同时保留 ticket 10 的 result 轮询修复与本票 `needsDetect`，合并后复跑前端/HTTP 套件（`merge-conflict.txt`）。
- 未覆盖：Kylin V11 真机/root/真实 PM2·systemd·docker·GPU（归 09）；非 headless/弱网未测；本机无 gh CLI login，PR 用 token REST/GraphQL 回读；checks 为空。

### 证据
- `~/.orca/bots/qa-butler/evidence/qa-iw08-7a7fd5e7d/`：`SUMMARY.md`、`brief.txt`、`node-test.log`（34/34）、`unittest*.log`（41/41×3）、`http-probe.log`+`http-probe-results.json`（84/84）、`real-driver-probe.log`+`real-driver-results.json`（27/28）、`ui-probe.log`+`ui-probe-results.json`（42/42）、`qa08_http_probe.py`/`qa08_real_driver_probe.py`/`qa08_ui_probe.mjs`/`qa08_stub.py`、截图 `01`–`15`/`16`–`17`/`proto-*`、`pr10*.json`/`pr10.diff`/`merge-conflict.txt`
- 隔离 worktree `/Users/ftl/.qa-nanobot-iw08-7a7fd5e7d`（head `7a7fd5e7d`）
