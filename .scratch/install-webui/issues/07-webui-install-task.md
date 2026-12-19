# 07: WebUI 安装任务：执行 / 结果 / 恢复

**What to build:** 从确认页开始一次真实安装任务：服务端单任务锁保证同一时间只有一个安装；后端以 argv 数组启动驱动脚本，消费 NDJSON 事件并维护步骤、进度、日志缓冲与最终结果；执行屏显示进度条、百分比、耗时、每步状态与实时日志（可暂停自动滚动）；失败时可重试该项、跳过继续、查看日志或中止；刷新页面后从服务端恢复；结果屏显示汇总、服务地址、恰好三项扩展配置值、转写 JSON，支持复制、下载 Markdown 报告、查看完整日志与退出服务。

**Blocked by:** 03, 06

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/task.py`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-webui-install-task

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/8 head `07dcb7909`（base `sync/v0.4.2`）

- [ ] 开始任务后再次请求开始返回 409，另一个标签页只看到进度、不能重复启动。
- [ ] 步骤状态、耗时、总进度与日志随事件更新；日志轮询按偏移不丢行；自动滚动可暂停/恢复。
- [ ] 失败时 `retry` / `skip` / `abort` 从页面发出并到达驱动 stdin，页面状态与驱动最终状态一致。
- [ ] 执行中刷新页面后恢复步骤、进度与日志位置，不重复启动子进程。
- [ ] 结果页显示退出码、服务地址、三项扩展配置值（平台地址不显示）、转写 JSON；复制、报告下载、完整日志、退出服务均可用。
- [ ] 中止或退出服务后子进程不残留；`--keep-alive` 语义正确。
- [ ] HTTP 黑盒测试用 `INSTALL_STACK_BIN` 桩驱动覆盖以上路径；状态纯函数测试通过；无外部资源。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载任务（08）。
- 修改安装脚本的步骤逻辑（01–04 已完成）。

**风险**

- 子进程终止与日志关闭顺序不当会留孤儿进程；测试要断言进程组已结束。

## 交接

- 阶段：review → qa
- 结论：**完成**，worker 自检票面 7 条验收全覆盖
- 评审结论：APPROVE（建议）——验收 7/7，无 Blocker，0 未解决线程；PR #8 `07dcb7909` 试并 origin/sync/v0.4.2 无冲突（详见 `## Review Digest`）
- head：`07dcb7909`（PR #8，base `sync/v0.4.2`）
- 测试：`python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'` → Ran 34 tests OK；`node --test packaging/webui/tests/test_state.mjs` → 23/23 pass；Chrome headless 主/失败流程冒烟通过
- 门禁：report-check.sh rc=0；PR #8 review threads 0 未解决（GraphQL `reviewThreads.nodes=[]`）
- 风险：未加 `--keep-alive` 时任务结束服务自动退出；结果屏新增「步骤结果」卡（复用既有 .card/.step/.pill，0 新 token）；未重跑 install-stack shell 套件（避免与并行 worker 争用端口）
- 链接：https://github.com/ftlgithub/nanobot/pull/8 / spec `.scratch/install-webui/spec.md`
- QA: full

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
