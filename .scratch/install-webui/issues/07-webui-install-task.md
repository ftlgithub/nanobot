# 07: WebUI 安装任务：执行 / 结果 / 恢复

**What to build:** 从确认页开始一次真实安装任务：服务端单任务锁保证同一时间只有一个安装；后端以 argv 数组启动驱动脚本，消费 NDJSON 事件并维护步骤、进度、日志缓冲与最终结果；执行屏显示进度条、百分比、耗时、每步状态与实时日志（可暂停自动滚动）；失败时可重试该项、跳过继续、查看日志或中止；刷新页面后从服务端恢复；结果屏显示汇总、服务地址、恰好三项扩展配置值、转写 JSON，支持复制、下载 Markdown 报告、查看完整日志与退出服务。

**Blocked by:** 03, 06

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/task.py`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-webui-install-task

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/8 head `07dcb7909`（base `sync/v0.4.2`）

- [x] 开始任务后再次请求开始返回 409，另一个标签页只看到进度、不能重复启动。
- [x] 步骤状态、耗时、总进度与日志随事件更新；日志轮询按偏移不丢行；自动滚动可暂停/恢复。
- [x] 失败时 `retry` / `skip` / `abort` 从页面发出并到达驱动 stdin，页面状态与驱动最终状态一致。
- [x] 执行中刷新页面后恢复步骤、进度与日志位置，不重复启动子进程。
- [x] 结果页显示退出码、服务地址、三项扩展配置值（平台地址不显示）、转写 JSON；复制、报告下载、完整日志、退出服务均可用。
- [x] 中止或退出服务后子进程不残留；`--keep-alive` 语义正确。
- [x] HTTP 黑盒测试用 `INSTALL_STACK_BIN` 桩驱动覆盖以上路径；状态纯函数测试通过；无外部资源。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载任务（08）。
- 修改安装脚本的步骤逻辑（01–04 已完成）。

**风险**

- 子进程终止与日志关闭顺序不当会留孤儿进程；测试要断言进程组已结束。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，7/7）→ ready-to-merge
- head：`07dcb7909`（PR #8，base `sync/v0.4.2`；8 文件 +2193/−58，非测试 5 文件 1506 行；交接 `QA: full`）
- 独立复测：隔离 worktree dev `unittest` 34/34（py3.11/3.12）、`node --test test_state.mjs` 23/23；自有桩+真实服务 HTTP 探针 96/96；真实 Chrome headless UI 探针 37/38（唯一红=默认无 `--keep-alive` 任务结束页面竞态 P2）；反证 CP-A 放回 platform→4 红、CP-B 篡改 stdin cmd→skip/abort 4 红
- 硬校验：PR #8 `OPEN / MERGEABLE / CLEAN`、head `07dcb7909`、review comments 0 / reviews 0 / check runs 0（GitHub REST 独立回读；本机 `gh` 缺失）；与当前 `origin/sync/v0.4.2 4b337b77c` merge-tree 无冲突
- 遗留风险：见 `## QA Evidence`，无未解决 P0/P1；P2=未加 `--keep-alive` 时任务结束偶发停留结果屏且下载报告/完整日志不可用（加 `--keep-alive` 结果页全可用）
- 链接：https://github.com/ftlgithub/nanobot/pull/8 / spec `.scratch/install-webui/spec.md` / 证据 `~/.orca/bots/qa-butler/evidence/qa-iw07-07dcb7909/`

## Worker Report

status: done — 实现 WebUI 安装任务执行/结果/恢复并推送分支，PR #8 待评审（34 个 HTTP 测试 + 23 个前端纯函数测试 + Chrome headless 主/失败流程冒烟通过）
branch: feat/07-webui-install-task（head 07dcb7909 已 push 到 origin 与 gitlab；rebase 到 origin/sync/v0.4.2 8859d4784；base sync/v0.4.2）
mr: https://github.com/ftlgithub/nanobot/pull/8
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' → Ran 34 tests OK；node --test packaging/webui/tests/test_state.mjs → 23/23 pass；bash -n packaging/webui/tests/stub-driver.sh packaging/webui/start-installer-webui.sh 通过；Chrome headless 冒烟走通检测→选择→参数→确认→执行→结果→完整日志→退出服务，并验证失败屏按钮、暂停/恢复自动滚动、平台地址不显示
acceptance: 全部满足——start 后再次 start/并发 detect 返回 409 且实例计数为 1；步骤/耗时/总进度/日志随事件更新，/api/log?offset=N 按字节偏移无丢行无重复；失败时 retry/skip/abort 经页面/API 写入驱动 stdin，最终状态与驱动一致（retry→succeeded，skip→failed/失败后跳过，abort→failed/已中止）；刷新从服务端恢复 progress 屏、步骤、进度与日志且不重起子进程；结果屏显示退出码、服务地址、恰好三项扩展配置值（过滤 platform）、转写 JSON，报告下载内容与服务器文件一致，完整日志、复制、退出服务可用；中止/退出/终止服务后进程树无残留，--keep-alive 保持存活而默认任务结束自动退出；HTTP 黑盒测试使用 INSTALL_STACK_BIN 桩驱动，状态纯函数测试与离线资源扫描通过
risks: 按 spec 未加 --keep-alive 时任务结束即服务自动退出（结果页操作需 --keep-alive；已按交互稿语义实现并测试）；结果屏为区分「已就绪跳过/失败后跳过」新增「步骤结果」卡（仅复用 .card/.step/.pill，0 新 CSS/token）；空闲超时现在会退出服务（原 ticket 05 的 401 空闲会话用例已更新为服务退出）；未改动 install-stack 脚本，未重跑其耗时约 6.5 分钟的 shell 套件（避免与并行 worker 争用端口 18835/18836）
questions: none
poteto: poteto-mode, playbooks/feature, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: 引用 .scratch/install-webui/prototype/design-delta.md @ e9fd636——§1.1 全局骨架 通过（沿用）；§1.2 安装六屏：检测/选择/参数/确认 沿用上票通过未改，执行屏 通过（.bars/.hint/.step/.log + 失败操作条复用 .card/.note/.actions/.btn），结果屏 通过（.kv/.copy/pre/.actions）含 1 处偏差：新增「步骤结果」卡复用 .card/.step/.pill 以分别显示「已就绪跳过」「失败后跳过」，0 新组件/0 新 token；§1.3 卸载六屏 未覆盖（08）；§2 新增清单 通过（本次 0 新 CSS、0 新 token、0 第三方依赖）；§3 视觉变更点 通过（未改 prototype/index.html、无新颜色/控件）；§4 状态覆盖 执行屏 long-running/error（失败操作条）、结果屏 success/partial（已就绪/失败跳过/退出码）、closed（安装向导已关闭）通过，empty/loading/permission 沿用前票；§5 响应式/主题 通过（沿用 900/640 断点与 :root 变量，离线无外链）

## Review Digest
- 改动面：server/task.py +619（TaskRunner/协议消费/进程树回收）、server/http.py +171（/api/task /api/log /api/report）、app/state.js +208、app/app.js +469、tests +692（5 非测试文件 1506 行）
- 风险点：单任务二次 start、日志偏移丢行、失败 retry/skip/abort 到 stdin、退出进程树残留、platform 过滤
- 建议先测：失败 step 后 retry/skip/abort 全路径 + 执行中刷新恢复 + exit 后 driver/child 均 reap
- 已知未覆盖：瞬时非 200 轮询会停更（app.js pollOnce，Nit）；hostile-JSON 测试 error 码依赖 Python≥3.11（本机 python3=3.9.6 会红，3.11/3.12 全绿）
- 建议修：test_http.py:462 只断言 status 400 或固定测试解释器到 3.11+
- 反证 ×3 承重：去单任务守卫→409 测试红 / 忽略 log offset→逐行测试红 / 放回 platform→隐藏测试红
- QA 建议：full（非测试 5 文件 1506 行，新增 API + 进程生命周期 + 视觉变化）
- 评审结论：APPROVE（建议）；34 HTTP + 23 state 测试 Python 3.11/3.12 全绿；无 CI（merge-butler head 复测）；0 未解决线程；PR diff 无票面文件；试并 main 干净

## QA Evidence

- run 1797699053 · head `07dcb7909` · 2026-12-20 01:05 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #8 全 8 文件 +2193/−58；非测试 5 文件 1506 行；交接 `QA: full`）
- MR 元数据：PR #8 `OPEN / MERGEABLE / CLEAN`，head `07dcb7909` 与票一致，base `sync/v0.4.2`；review comments 0 / reviews 0 / check runs 0（GitHub REST 独立回读；`git ls-remote refs/pull/8/head` 一致；与当前 `origin/sync/v0.4.2 4b337b77c` merge-tree 无冲突；本机无 `gh`，brief 源失败已用 REST 补齐）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 开始后再次请求开始 409；另一标签页只看进度不可重复启动 | ✅ | HTTP 探针 96/96：顺序二次 start 409、并发双 start 恰 1×200/1×409、运行中 detect 409、install 子进程仅 1 次；Chrome 第二标签页 h1=正在安装、无开始按钮、仅步骤「5 执行」可点 |
| 2 | 步骤/耗时/总进度/日志随事件更新；offset 轮询不丢行；自动滚动可暂停/恢复 | ✅ | HTTP：percent 50/75/100、步骤耗时 350/0/340/330、按 offset 收集日志逐行等于 `/api/log`（无重无漏）、越界/负数/非数字 offset 400；Chrome：hint 百分比与 bar 宽度一致、进行中/成功/已就绪跳过 pill 与耗时、暂停后新增日志 scrollTop 不动、恢复跳到底部 |
| 3 | 失败时 retry/skip/abort 从页面到驱动 stdin，页面与驱动最终状态一致 | ✅ | Chrome 三流程：失败条「步骤 config 执行失败」；点击后 stdin 分别收到 `{"cmd":"retry"|"skip"|"abort"}`；终态 retry→succeeded/退出码 0、skip→failed/失败后跳过、abort→failed/已中止/exit 1；「查看日志」只滚动不发命令 |
| 4 | 执行中刷新恢复步骤/进度/日志，不重复启动子进程 | ✅ | Chrome `Page.reload`：同 task-1、仍在 running、4 步骤与 main 成功恢复、日志完整无重复；install 调用仍 1 次、pid 未变 |
| 5 | 结果页退出码/服务地址/三项扩展值（无平台）/转写 JSON；复制、报告下载、完整日志、退出服务可用 | ✅（`--keep-alive`） | Chrome+HTTP：安装完成/退出码 0/4 服务地址/恰 3 扩展值均有复制、无 platform/`not-for-ui`、transcript 中 `<script>` 仅文本；复制调用 `writeText` 精确值；下载 report 字节=服务器文件；完整日志 78 行含 XSS 文本为纯文本；退出服务→已关闭+rc0。**默认无 `--keep-alive` 有 P2 竞态，见下** |
| 6 | 中止/退出服务后无残留子进程；`--keep-alive` 语义正确 | ✅ | 探针：abort 后 driver/child pid 均亡；运行中 exit 与 SIGTERM 均在 ~4.5s 内回收 driver+child 且 rc0；默认任务毕自动退出 rc0；`--keep-alive` 任务毕存活且关闭空闲超时、显式 exit rc0；无 `--keep-alive` + idle-timeout 0.6s 自动退出 |
| 7 | HTTP 黑盒测试用 `INSTALL_STACK_BIN` 桩驱动；状态纯函数测试过；无外部资源 | ✅ | 读码确认 test_http 经 `INSTALL_STACK_BIN` 注入桩驱动；隔离工作树 `unittest` 34/34（py3.11 与 py3.12）、`node --test test_state.mjs` 23/23；app 4 文件外部引用 0；系统 py3.9 下 1 条 hostile-JSON 测试红（见 P3） |

### 缺陷
**P2 · 默认（未加 `--keep-alive`）任务结束的页面竞态：偶发停留在结果屏且操作失败**
- 环境：macOS / Chrome headless 1280×1000 / `/usr/bin/python3` 3.9.6 / 真实服务默认静态目录 + 自有桩驱动（`QA_SCENARIO=browser_paced`，未加 `--keep-alive`）
- 步骤：检测→选择→参数→确认→开始安装→等任务完成（2 轮独立）；第 1 轮在结果屏点「下载报告」「查看完整日志」
- 预期：spec Test Plan「安装或卸载结束且未加 `--keep-alive` → 服务退出，页面显示『安装向导已关闭』」
- 实际：第 1 轮 server rc0 已退出、driver 已回收，但页面停在「安装完成」结果屏；点「下载报告」→「出错了 / 下载报告失败」，点「查看完整日志」无法读取（服务已退出）；第 2 轮正常显示「安装向导已关闭」（竞态：`app.js:244-264 pollOnce` 在服务关闭前拿到 succeeded 后 `stopPolling()`）
- 证据：`evidence/qa-iw07-07dcb7909/ui-probe.log`、`08b-default-stale-result-broken-actions.png`、`08-default-closed.png`；`--keep-alive` 下结果页全部操作通过（`03-result.png`、`04-result-full-log.png`）

### 遗留风险 / 未覆盖
- **P3**：结果页新增「步骤结果」卡（复用既有 .card/.step/.pill，0 新 token）属 Design 偏差；步骤名显示内部 id（main/config/gateway/tts）；Review 已列 Nit：`pollOnce` 遇瞬时非 200 停更（未独立做弱网/非 200 探针）。
- **P3**：本机系统 `python3` 3.9.6 跑 dev `test_http.py` 有 1 条 hostile-JSON 期望 `bad_json` 实得 `bad_field`（3.11/3.12 34/34 绿），仅测试兼容性；本机无 `gh`，PR 元数据/线程用 REST 独立回读。
- 未在 Kylin 真机/真实 `install-stack.sh` 驱动上跑（属 09 手工验收；本票按 spec 用 `INSTALL_STACK_BIN` 桩驱动）；剪贴板无焦点环境无法 `readText` 读回，探针以真实 `navigator.clipboard.writeText` 调用入参为准；降级 `execCommand` 路径未单独测；未测跨浏览器/真实弱网。

### 证据
- `~/.orca/bots/qa-butler/evidence/qa-iw07-07dcb7909/`：`SUMMARY.md`、`http-probe.log`+`http-probe-results.json`（96/96）、`ui-probe.log`+`ui-probe-results.json`（37/38，唯一红=上 P2）、`qa07_http_probe.py`/`qa07_ui_probe.mjs`/`qa_stub.py`、`unittest-py311.log`/`unittest-py312.log`/`state-node.log`、反证 `cpA-platform.log`（4 红）/`cpB-cmd.log`（4 红）、截图 `01-confirm.png`–`08b-default-stale-result-broken-actions.png`、`pr8.json`/`pr8-comments.json`/`pr8-reviews.json`/`pr8-checks.json`/`pr8.diff`
- 隔离 worktree `.qa-nanobot-iw07-07dcb7909`（head `07dcb7909`）、`.qa-nanobot-iw07-base`（`8859d4784`）

## Outcome

MR !8 merged by merge-butler at df55cebb (head 07dcb7909, base sync/v0.4.2). Tests: python3.11 -m unittest discover -s packaging/webui/tests -p "test_*.py" Ran 34 OK; node --test packaging/webui/tests/test_state.mjs 23 pass / 0 fail; bash -n stub-driver.sh + start-installer-webui.sh OK — all on clean worktrees at head and at merge commit. GATE OK, 7/7 acceptance boxes checked, 0 unresolved review threads.
