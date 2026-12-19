# 06: WebUI 前端：安装四屏 + 摘要联动

**What to build:** 在安装器 WebUI 中实现原型的前四屏（检测、选择、参数、确认）与右侧 sticky 摘要，严格对照 `index.html` 的结构、颜色、间距、断点与组件形态；参数屏按原型把「主程序」和「语音」放在同一屏的两张卡里。字段失焦触发服务端校验，错误显示在字段下方并禁用「下一步」；组件勾选和字段变化实时更新摘要；不可安装组件不进摘要。前端零依赖、完全离线，状态到渲染的映射是无 DOM 的纯函数，可用 `node --test` 测试。

**Blocked by:** 05

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/app/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-webui-install-screens

> 🟡
**Status:** in-progress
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

- 阶段：dev → review（QA FAIL 返工完成，待 Review/QA 复测）
- 结论：P1/P2 已修复——P1 `app.js` `el()` 不再丢弃空字符串属性（三个下拉默认项 `<option value="">` 保留空值，选回默认提交值省略、校验通过、摘要显示默认、下一步可点）；P2 `validate()` 保存请求载荷快照，响应落地时若屏幕或当前表单载荷已变则丢弃旧响应（`validated` 保持 false、下一步保持禁用，排队的新校验仍生效）；两项均有先失败后通过的回归测试
- head：`f137f78e8`（PR #6，base `sync/v0.4.2`；`fa0bda002` 测试先行 + `f137f78e8` 修复，已 push origin/github 与 gitlab）
- 复测：worker 回报 `node --test packaging/webui/tests/test_state.mjs` 17/17 pass；unittest 26 OK；`install-stack.test.sh` PASS=79 FAIL=0；真实服务+QA 桩驱动+Chrome headless 复测 7/7 pass（本轮收口未重跑，待 QA 独立验证）
- 硬校验：`report-check.sh` rc=0（poteto / design-delta 齐全）；PR #6 review threads 0 条未解决
- 风险评估：无新增视觉偏差；既有 P3 结构偏差（默认值占位、ASR 字段拆分、确认行由表单事实派生）未在本轮改动；`el()` 会给空 className 写 `class=""`（无视觉变化）；被丢弃的旧校验响应不自动重发，需下一次失焦触发
- 链接：`## Worker Report` / PR #6 / spec `.scratch/install-webui/spec.md` / design `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

## Worker Report

status: done — QA P1/P2 已修复并推送到 feat/06-webui-install-screens（commit fa0bda002 测试先行 + f137f78e8 修复，head f137f78e8）
branch: feat/06-webui-install-screens（f137f78e8 已 push 到 origin/github 与 gitlab；base sync/v0.4.2；未开新 MR、未改票面 Status/MR）
mr: https://github.com/ftlgithub/nanobot/pull/6
tests: node --test packaging/webui/tests/test_state.mjs 17/17 pass；python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' Ran 26 tests OK；bash packaging/tests/install-stack.test.sh PASS=79 FAIL=0；真实服务+QA 桩驱动+Chrome headless 复测 7/7 pass
acceptance: P1 根因已修（app.js el() 不再丢弃空字符串属性，三个下拉默认项 <option value=""> 保留空值；选回默认时提交值省略，校验通过、摘要显示默认、下一步可点）；P2 根因已修（validate() 保存请求载荷快照，响应落地时若屏幕或当前表单载荷已变则丢弃旧响应，validated 保持 false，下一步保持禁用；排队的新校验仍生效）；两项均有先失败后通过的回归测试，验收标准 #3 恢复，#5 仍无新增依赖/外链/内联脚本
risks: el() 现在也会给空 className 写入 class=""（无视觉变化）；旧校验响应被丢弃后不会自动重发，需下一次失焦触发（下一次 blur 仍正常校验）；既有 P3 结构偏差（默认值占位、ASR 字段拆分、确认行由表单事实派生）未在本轮改动
questions: none
poteto: poteto-mode, playbooks/bug-fix, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: 引用 .scratch/install-webui/prototype/design-delta.md @ e9fd636——§1.1 全局骨架 通过；§1.2 安装六屏：检测/选择/参数/确认 通过，执行/结果 未覆盖（07）；§1.3 卸载六屏 未覆盖（08）；§2 新增清单 通过（0 新组件、0 新 token、0 新依赖）；§3 视觉变更点 通过（不改原型 index.html、不新增颜色/控件，参数屏两卡不变）；§4 状态覆盖 安装四屏 empty/loading/partial/error/permission 通过，success/long-running 未覆盖（07）；§5 响应式/主题 900px/640px、:root 变量与离线资源 通过；本次返工偏差：无新增视觉偏差，既有偏差沿用（服务端默认值占位、ASR 字段拆分、确认行由表单事实派生）

## QA Evidence

- run 1797685732 · head `bff56ebbc` · 2026-12-19 21:25 CST
- **结论：** FAIL
- **范围：** full（非测试 7 文件 +937/−78，远超 T0；Review Digest 建议 full）
- MR 元数据：`gh` 未登录，PR #6 线程/评审 inline 未独立核；head 经 `ls-remote refs/pull/6/head` 复核 `bff56ebbc` 与票一致

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 六屏框架/顶栏/摘要就位；四屏结构、900/640 断点、颜色变量对照原型 | ✅ | `01-detect-desktop.png`–`05-confirm-desktop.png`、`07-params-900.png`、`08-params-640.png`；`styles.css` 与原型 `<style>` 逐行 diff 仅多 `.sum`（内联样式迁移）；901/900、641/640 断点实测；结构偏差见遗留风险 |
| 2 | 检测屏胶囊与原因；选择屏不可安装组件置灰、disabled、原因 | ✅ | Chrome headless：ok/warn/err 胶囊文案与 class 全对；原因走 textContent（`<script>`/`<img>` 原样显示不执行）；ASR `disabled`+`opacity:.55`+`not-allowed`+why+err tag，点击不可勾选 |
| 3 | 参数屏两张卡、两列网格、跨列字段；失焦校验错误在字段下、未修正禁用下一步 | ❌ | 两张卡/两列/TTS 目录跨列、非法端口与同端口错误在字段下且 Next 禁用均过；但三个下拉选回「默认」即校验失败阻断下一步（P1，`04-defect-*.png`） |
| 4 | 摘要随勾选/安装目录/端口/常驻/TTS 绑定/局域网策略实时更新；不可安装不进摘要 | ✅ | 逐项输入/切换实测摘要实时变更；ASR 不进摘要；取消 TTS 后 TTS 字段 disabled 且摘要移除 TTS 端口/绑定（选回默认时摘要显示「默认」但提交值非法，已记 #3 P1） |
| 5 | 资源本地、无外链/外部字体图标、无内联脚本、`default-src 'self'` | ✅ | app 4 文件静态扫描 0 http(s)/外部引用；无 `style=`/`on*=`/内联 script；文档响应头 `Content-Security-Policy: default-src 'self'`；Chrome 全量请求同源、无 CSP violation/未捕获异常 |
| 6 | `node --test` 覆盖状态 JSON→渲染模型纯函数；DOM 浏览器手工对照 | ✅ | `node --test` 15/15，行覆盖 99.42%/函数 100%（仅 `canContinue('detect')` true 分支未覆盖）；unittest 26 OK；install-stack 79/0；真实 launcher+真实 `install-stack.sh --driver` detect/validate smoke（`real-driver-smoke.log`）；Chrome 独立探针 72/72 断言（`probe-browser.log`/`probe-browser-results.json`） |

### 缺陷

**P1 · 参数屏三个下拉的「默认」选项发送中文标签，选回默认即校验失败/阻断下一步**
- 环境：head `bff56ebbc`，127.0.0.1 随机端口真实服务（默认 `app/` 静态目录）+ Chrome 159 headless + QA v1 NDJSON 桩驱动（真实驱动同协议 smoke 通过）
- 步骤：参数屏对 TTS 绑定 / 常驻方式 / 局域网网关访问先选非默认项，再选回第一项「默认…」并失焦
- 预期：空值省略，用检测默认，校验通过、摘要显示默认、可进下一步
- 实际：可见并复现——`app.js` `el()`（约 50 行）跳过空字符串属性，`<option value="">` 不写 value，DOM `option.value` 回退成中文 label；`POST /api/validate` 实发 `"默认（由检测决定）"` / `"默认（保持现状）"`：常驻、局域网被服务端 400 `bad_field`（顶部「出错了」卡，非字段下）且下一步禁用；TTS 绑定被驱动回 `无效的 TTS 绑定地址：默认（由检测决定）`，字段下报错且下一步禁用
- 证据：`evidence/qa-iw06-bff56ebbc/04-defect-resident-default.png`、`04-defect-lan-default.png`、`04-defect-tts-host-default.png`、`probe-browser.log`（三条 DEFECT 行含实际请求值与错误文案）
- 影响：三个下拉改回默认即卡住，只能保持显式非默认或刷新；验收标准 #3 失败。建议 `el()` 对 `option` 的 `value`（含空串）保留 `setAttribute`，并补 DOM 断言首项 `option.value === ""`

**P2 · 失焦校验旧响应竞争：飞行中继续改字段可让非法值越过下一步**
- 环境：同上，桩驱动对 validate 加 1.5s 延迟复现
- 步骤：网关端口填有效值失焦 → 请求未返回时改成 `0` → 等旧响应落地
- 预期：下一步保持禁用且不出现旧校验通过态
- 实际：旧 OK 响应把 `validated` 置真并清空错误，下一步可点，确认屏显示 `端口：0 / 18889 / 18081`
- 证据：`06-race-stale-validation-confirm.png`、`probe-browser.log` RACE 两行；`app.js` `validate()` 未校验响应是否对应当前值
- 影响：窄时序下可带非法端口进入确认屏；本票「开始安装」禁用，无实际安装后果；Review Digest 已记 1 小问题，不阻塞。建议请求代次/值快照比对，旧响应丢弃或保持 `validated=false`

### 遗留风险（P3）
- 结构/内容偏差（Review/Worker 已声明、非阻塞）：确认屏用 6 条表单事实行替代原型执行步骤 1–5，且「开始安装」禁用+提示留 07；参数屏新增 ASR 目录、拆分 ASR GPU/端口、三个下拉各加「默认…」占位项；服务端不返回默认值，摘要端口/目录显示「默认」而非检测实际值；无新颜色/新控件形态。
- 未选组件的参数字段仅 `disabled`，无视觉置灰（原型无该状态；功能禁用已核）。
- `gh` 未登录，PR #6 线程未独立核；本轮未在 PR 回评。

**遗留风险：** 上述 P3 结构偏差/默认值占位/PR 线程不可读；P2 旧响应竞争待后续修复。

## Rework Log

- 2026-12-19 QA FAIL（full，head `bff56ebbc`）→ `changes-requested`：P1 参数屏三个下拉（TTS 绑定/常驻方式/局域网网关访问）的「默认」选项缺 `value`（`app.js` `el()` 跳过空字符串属性），选回默认发送中文标签，服务端 400 `bad_field` / 驱动判非法，阻断下一步；P2 `validate()` 旧响应竞争可让非法端口进确认屏（Review 已记小问题）。
- 2026-12-19 21:27 返工派工：worker `ctx_64e5dd9c0af7`（`opencode-go/deepseek-v4.1-flash`，`worker-show` 配置回读一致），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/06-webui-install-screens`；定向修 P1 + P2（同一 `validate()` 流程小改），补回归测试，PR #6 自动更新、不新建 MR。
- 2026-12-19 返工完成（worker `ctx_64e5dd9c0af7`）：P1/P2 修复，commit `fa0bda002`（先失败回归测试）+ `f137f78e8`（修复），head `f137f78e8` 已 push 到 origin/github 与 gitlab；`test_state.mjs` 17/17、unittest 26 OK、`install-stack.test.sh` PASS=79 FAIL=0、真实服务+QA 桩驱动+Chrome headless 7/7 pass；`report-check.sh` rc=0；票重新进入 review。
