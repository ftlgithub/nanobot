# 08: WebUI 卸载六屏与卸载任务

**What to build:** 在同一个 WebUI 里加卸载模式：顶栏胶囊切换（切换前确认重置未提交表单），六屏为检测本栈组件、组件清单（默认全选，取消即保留）、删除选项（程序文件默认否；数据目录默认否且需二次确认并显示路径）、摘要（列出 PM2 应用 / systemd 单元 / 容器 / 目录，注明不动其他 PM2）、执行、结果（已删除 / 保留 / 失败）。卸载复用安装的任务锁、事件、日志、刷新恢复和结果下载，只是 `mode=uninstall`；页面形态对照 `uninstall.html` 原型。

**Blocked by:** 04, 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-webui-uninstall

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/10

- [ ] 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步。
- [ ] 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰。
- [ ] 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径。
- [ ] 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用。
- [ ] 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败。
- [ ] 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径。
- [ ] HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装流程（06、07）。
- 卸载非本栈应用。

**风险**

- 数据目录删除不可恢复；默认关闭与二次确认不能被前端状态绕过，后端必须以服务端状态为准。

## 交接

- 阶段：review → qa
- 结论：返工增量复评 **APPROVE（建议）**——上轮 Blocker `app.js:1010/1011` `uninstall` 未定义已修（`updateProgressView()` 内 `const uninstall = app.state.mode === "uninstall"`，head `7a7fd5e7d`），新增安装/卸载进度屏 DOM 回归用例 2 条；前端 34/34、HTTP 41/41
- 改动面：`packaging/webui/app/`、`packaging/webui/tests/`（返工 delta 2 文件 +93/−0）
- 验证：隔离 worktree @ `7a7fd5e7d` 前端 `node --test test_state.mjs` 34/34、`python3 -m unittest discover` 41/41（Python 3.9.6）；反证删该行→#32/#33 恰 2 红 `ReferenceError: uninstall is not defined`（32/34），恢复 34/34（修复与回归用例均承重）
- 线程：PR #10 我开的 thread `PRRT_kwDOTbCFTc7GiRS_`（@ `app.js:1011`）已 resolve，无未解决 conversation
- 风险：真实浏览器逐屏视觉对照未做，留 09/QA；无 CI，merge-butler 在 head 复测
- QA: full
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

status: done — 08 WebUI 卸载六屏与卸载任务已实现并推送分支，PR #10 待评审
branch: feat/08-webui-uninstall
mr: https://github.com/ftlgithub/nanobot/pull/10
tests: node --test packaging/webui/tests/test_state.mjs: 34/34 pass; python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py': 41/41 OK
acceptance: 返工 thread PRRT_kwDOTbCFTc7GiRS_ 已修复（updateProgressView 内定义 uninstall，新增安装/卸载进度屏 DOM 回归用例）；原票验收 5 的进度屏阻塞解除，其余验收项未越界改动
risks: thread PRRT_kwDOTbCFTc7GiRS_ 已改并有回归测试覆盖，待 reviewer resolve；无其他未 resolve thread；未做真实浏览器视觉核对
questions: none
poteto: poteto-mode,principle-prove-it-works,principle-test-behavior-not-implementation,principle-model-the-domain,principle-fix-root-causes,principle-laziness-protocol,principle-sequence-verifiable-units,deslop
design-delta: 通过：进度屏复用既有 .bars/.hint/.step/.pill/.log 与失败操作条，符合 §1.2/§1.3 执行屏形态，无新样式/token/组件

## Rework Log

- 2026-12-20 review REQUEST_CHANGES（PR #10 `6425364603` @ head `23da88ab1`）→ `changes-requested`：Blocker `packaging/webui/app/app.js:1010` `updateProgressView()` 引用未定义的 `uninstall`（仅为 `renderProgress()` 局部变量），进度屏渲染（安装/卸载）抛 `ReferenceError: uninstall is not defined`，验收 5 不满足；thread `PRRT_kwDOTbCFTc7GiRS_`（discussion `r4989148495`）。
- 2026-12-20 返工派工：worker `ctx_83e26017a0fa`（`opencode-go/deepseek-v4.1-flash`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/08-webui-uninstall`，定向只修该 thread（`updateProgressView()` 内取 `uninstall = app.state.mode === "uninstall"` + 补进度屏 DOM 回归用例）；允许改动面 `packaging/webui/app/`、`packaging/webui/tests/`；PR #10 自动更新，不新建 MR。
- 2026-12-20 返工收口：worker `ctx_83e26017a0fa` done，head `7a7fd5e7d`（PR #10 自动更新）；`updateProgressView()` 内定义 `uninstall`（app.js:1003），新增安装/卸载进度屏 DOM 回归用例（前端 34/34、HTTP 41/41，report-check rc=0）；端口 pass 置 in-review，thread `PRRT_kwDOTbCFTc7GiRS_` 待 reviewer 复核 resolve。
