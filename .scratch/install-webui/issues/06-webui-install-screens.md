# 06: WebUI 前端：安装四屏 + 摘要联动

**What to build:** 在安装器 WebUI 中实现原型的前四屏（检测、选择、参数、确认）与右侧 sticky 摘要，严格对照 `index.html` 的结构、颜色、间距、断点与组件形态；参数屏按原型把「主程序」和「语音」放在同一屏的两张卡里。字段失焦触发服务端校验，错误显示在字段下方并禁用「下一步」；组件勾选和字段变化实时更新摘要；不可安装组件不进摘要。前端零依赖、完全离线，状态到渲染的映射是无 DOM 的纯函数，可用 `node --test` 测试。

**Blocked by:** 05

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/app/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-webui-install-screens

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/6

- [ ] 六屏框架、顶栏（品牌、步骤条、主机信息）与右侧摘要就位；安装四屏的结构、断点（900 / 640）与颜色变量对照 `index.html`，无自创控件或颜色。
- [ ] 检测屏逐项显示状态胶囊与原因；选择屏的不可安装组件置灰、disabled 并显示原因。
- [ ] 参数屏两张卡、两列网格与跨列字段同原型；失焦校验的错误显示在字段下方，未修正时下一步禁用。
- [ ] 摘要随组件勾选、安装目录、端口、常驻方式、TTS 绑定、局域网策略实时更新；不可安装组件不出现。
- [ ] 所有资源本地（扫描无 http(s) 外链、无外部字体/图标）；不使用内联脚本，满足 `default-src 'self'`。
- [ ] `node --test` 覆盖状态 JSON → 渲染模型的纯函数；DOM 行为在浏览器手工对照原型。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 执行与结果两屏（07）。
- 卸载模式（08）。

## Comment

worker 连续两次网络/API 错误（ECONNRESET → getaddrinfo ENOTFOUND opencode.ai）已停止（dispatch ctx_0851c5764da6），无代码产出；票回 ready-for-agent 待下一轮重派。

## Review Digest

- 改动面：8 文件 +1223/−78；新增 `packaging/webui/app/{app.js,index.html,state.js,styles.css}` 与 `tests/test_state.mjs`，`server/__main__.py` 默认静态目录改指 app，删 `server/static/{index.html,style.css}`
- 风险点：失焦校验请求与后续编辑的竞争、不可安装组件的摘要过滤、服务端默认值占位、CSP/离线资源
- 建议先测：参数屏失焦校验错误显示与下一步禁用；勾选/取消组件后摘要与端口实时更新；不可安装组件不进摘要；900/640 断点与 sticky 摘要；刷新后服务端状态回读
- 已知未覆盖：执行/结果两屏属 07、卸载属 08；无 CI pipeline（由 merge-butler 在 head 复测）
- 结论：APPROVE（建议），review `6423756788` @`bff56ebbc`；0 Blocker / 0 建议修 / 1 小问题（不阻塞，无 inline）
- QA 建议：full（非测试 7 文件 +937/−78，远超 T0；含前端渲染与服务器默认路径）

## 交接

- 阶段：review → qa
- MR：https://github.com/ftlgithub/nanobot/pull/6 head `bff56ebbc`（base `sync/v0.4.2`）
- QA：full（Review Digest 建议；非测试 7 文件 +937/−78）
- 验证：node --test 15/15；unittest 26 OK；install-stack PASS=79 FAIL=0；Chrome headless DOM 28/28（worker 自报）；反证 ×4 承重
- 风险：1 小问题（`validate()` 旧响应竞争，不阻塞）；服务端默认值占位 / ASR 字段拆分 / 确认屏 plan 与开始安装留 07；case-pm2 在 macOS 慢（既有行为）
- 链接：review `6423756788` / PR #6 / spec `.scratch/install-webui/spec.md` / design `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

## Worker Report

status: done
branch: feat/06-webui-install-screens (bff56ebbc pushed to origin/github and gitlab)
mr: https://github.com/ftlgithub/nanobot/pull/6
tests: node --test packaging/webui/tests/test_state.mjs 15 pass/0 fail; python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' Ran 26 tests OK; bash packaging/tests/install-stack.test.sh PASS=79 FAIL=0; Chrome headless DOM 对照原型 28/28 断言通过
acceptance: 六项均满足——六屏框架/顶栏（品牌·步骤条·主机信息）/右侧 sticky 摘要与安装四屏结构、900/640 断点、颜色变量对照 index.html；检测屏逐项胶囊与原因；不可安装组件置灰 disabled 且显示原因；参数屏主程序/语音两张卡、两列网格、TTS 目录跨列，失焦触发 /api/validate 错误显示在字段下方并禁用下一步，修正后恢复；摘要随组件勾选、安装目录、端口、常驻方式、TTS 绑定、局域网策略实时更新且不可安装组件不出现；全部资源本地、无外链/外部字体/图标、无内联脚本；node --test 覆盖状态 JSON→渲染模型纯函数
risks: 服务端 /api/state 与 /api/validate 不返回默认值，前端以「留空使用检测默认值」占位、摘要显示「默认」而不写死默认值；ASR 按驱动字段拆成 ASR 目录/模型目录/GPU/端口（原型把 GPU/端口合并为演示输入）；确认屏行内容暂由表单事实派生，plan 事件与开始安装按钮留待 07；install-stack.test.sh 的 case-pm2 在 macOS 约等 180s 后仍全绿（既有行为，非本票引入）
questions: none（执行/结果两屏属 07、卸载属 08，均未改）
poteto: poteto-mode, playbooks/feature, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: 逐项——§1.1 全局骨架（topbar/brand/mark/steps/host/wrap/aside/screen）通过；§1.2 安装六屏：1 检测、2 选择、3 参数（主程序与语音同屏两张卡）、4 确认 通过，5 执行、6 结果 未覆盖（07）；§1.3 卸载六屏 未覆盖（08）；§2 新增清单 通过（安装模式 0 新组件、0 新 token、0 第三方依赖；唯一新增响应式规则属卸载）；§3 视觉变更点：参数屏不拆页两卡 通过，不改原型 index.html、不新增颜色/暗色 通过；§4 状态覆盖：安装四屏内 empty/loading/partial/error/permission 通过，success/long-running 未覆盖（07）；§5 响应式/主题：900px 单列+摘要 order:-1、640px grid 单列、`:root` 变量与离线资源 通过；偏差：空字段默认值以占位/「默认」显示、ASR 目录与 GPU/端口拆分、确认行由表单事实派生（plan 与开始安装 07 接入）
