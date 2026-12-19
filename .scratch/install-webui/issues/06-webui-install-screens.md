# 06: WebUI 前端：安装四屏 + 摘要联动

**What to build:** 在安装器 WebUI 中实现原型的前四屏（检测、选择、参数、确认）与右侧 sticky 摘要，严格对照 `index.html` 的结构、颜色、间距、断点与组件形态；参数屏按原型把「主程序」和「语音」放在同一屏的两张卡里。字段失焦触发服务端校验，错误显示在字段下方并禁用「下一步」；组件勾选和字段变化实时更新摘要；不可安装组件不进摘要。前端零依赖、完全离线，状态到渲染的映射是无 DOM 的纯函数，可用 `node --test` 测试。

**Blocked by:** 05

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/app/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-webui-install-screens

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/6

- [x] 六屏框架、顶栏（品牌、步骤条、主机信息）与右侧摘要就位；安装四屏的结构、断点（900 / 640）与颜色变量对照 `index.html`，无自创控件或颜色。
- [x] 检测屏逐项显示状态胶囊与原因；选择屏的不可安装组件置灰、disabled 并显示原因。
- [x] 参数屏两张卡、两列网格与跨列字段同原型；失焦校验的错误显示在字段下方，未修正时下一步禁用。
- [x] 摘要随组件勾选、安装目录、端口、常驻方式、TTS 绑定、局域网策略实时更新；不可安装组件不出现。
- [x] 所有资源本地（扫描无 http(s) 外链、无外部字体/图标）；不使用内联脚本，满足 `default-src 'self'`。
- [x] `node --test` 覆盖状态 JSON → 渲染模型的纯函数；DOM 行为在浏览器手工对照原型。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 执行与结果两屏（07）。
- 卸载模式（08）。

## Comment

worker 连续两次网络/API 错误（ECONNRESET → getaddrinfo ENOTFOUND opencode.ai）已停止（dispatch ctx_0851c5764da6），无代码产出；票回 ready-for-agent 待下一轮重派。

## Review Digest

- 改动面：返工增量 `bff56ebbc`→`f137f78e8`（2 文件 +288/−15：`app.js` +29/−15、`test_state.mjs` +274）；全 PR 8 文件 +1496/−78
- 风险点：P1 默认下拉 `value=""` 丢失、P2 失焦校验旧响应竞争（返工定向修复，反证承重）
- 建议先测：三个下拉选回默认→提交值省略/校验通过/摘要显示默认/下一步可点；有效端口失焦后飞行中改 0→旧 OK 响应不点亮下一步、新 blur 校验报错；900/640 断点与 sticky 摘要；不可安装组件不进摘要；CSP/离线资源
- 已知未覆盖：queued 排队校验路径无直接用例（代码正确）；执行/结果两屏属 07、卸载属 08；无 CI pipeline（merge-butler 在 head 复测）
- 结论：APPROVE（建议），review `6424031979` @`f137f78e8`；0 Blocker / 0 建议修 / 1 小问题（旧响应丢弃需再次失焦，不阻塞，无 inline）
- QA 建议：full（全 PR 7 非测试文件 +944/−78，含前端渲染与服务器默认路径）

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，6/6）；上轮 P1/P2 已独立复验修复，反证承重
- head：`f137f78e8`（PR #6，base `sync/v0.4.2`，`fa0bda002` 测试先行 + `f137f78e8` 修复；已 push）
- 独立复测：`node --test` 17/17、unittest 26 OK、`install-stack.test.sh` 79/0、真实 launcher+驱动 smoke、Chrome 独立探针 78/78；反证：回退 `el()` 空值修复→dev #15 红+探针 P1 红并阻断；回退 `validate()` 快照/丢弃→dev #16 红+探针 P2 红（旧响应点亮下一步进确认屏）
- 硬校验：PR #6 head `f137f78e8`、`MERGEABLE/CLEAN`、review threads 0 未解决（GH GraphQL 独立回读）；diff 仅 2 文件 +288/−15（无票面/scope creep）
- 遗留风险：见 `## QA Evidence`，无未解决 P0/P1
- 链接：`## Worker Report` / PR #6 / 证据 `evidence/qa-iw06-f137f78e8/`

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

- run 1797688613 · head `f137f78e8` · 2026-12-19 22:05 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（全 PR 8 文件 +1496/−78，返工增量 2 文件 +288/−15；Review Digest 建议 full）
- MR 元数据：PR #6 `OPEN/ MERGEABLE / CLEAN`，`head f137f78e8` 与票一致，review threads 0 未解决（GH GraphQL 独立回读）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 六屏框架/顶栏/摘要就位；四屏结构、900/640 断点、颜色变量对照原型 | ✅ | `evidence/qa-iw06-f137f78e8/01-detect-desktop.png`–`05-confirm-desktop.png`、`07-params-900.png`、`08-params-640.png`；返工增量未改 `state.js/styles.css/index.html`，结构/颜色/断点回归全过（探针 78/78） |
| 2 | 检测屏胶囊与原因；选择屏不可安装组件置灰、disabled、原因 | ✅ | Chrome headless：ok/warn/err 胶囊文案与 class 全对；原因走 textContent（注入不执行）；ASR `disabled`+`opacity:.55`+`not-allowed`+why+err tag，点击不可勾选 |
| 3 | 参数屏两张卡、两列网格、跨列字段；失焦校验错误在字段下、未修正禁用下一步 | ✅ | P1 已修：三个下拉首项保留 `value=""`，选回默认后提交载荷省略字段、校验通过、Next 可点、摘要显示默认（`04-*-default-ok.png`）；非法/重复端口错误在字段下且 Next 禁用；反证回退 `el()` 空值修复→dev #15 红、探针 P1 红并阻断（`cf1/`） |
| 4 | 摘要随勾选/安装目录/端口/常驻/TTS 绑定/局域网策略实时更新；不可安装不进摘要 | ✅ | 逐项输入/切换实测摘要实时变更；ASR 不进摘要；取消 TTS 后 TTS 字段 disabled 且摘要移除 TTS 端口/绑定；选回默认摘要显示 TTS 默认/默认/网关保持现状 |
| 5 | 资源本地、无外链/外部字体图标、无内联脚本、`default-src 'self'` | ✅ | app 4 文件静态扫描 0 http(s)/外部引用；无 `style=`/`on*=`/内联 script；文档响应头 `Content-Security-Policy: default-src 'self'`；Chrome 全量请求同源、无 CSP violation/未捕获异常 |
| 6 | `node --test` 覆盖状态 JSON→渲染模型纯函数；DOM 行为在浏览器手工对照 | ✅ | `node --test packaging/webui/tests/test_state.mjs` 17/17（行覆盖 99.42%/函数 100%）；unittest 26 OK；install-stack 79/0；真实 launcher+真实 `--driver` smoke（`real-driver-smoke.log`）；Chrome 独立探针 78/78（`probe-browser.log`/`probe-browser-results.json`）；P2 反证回退 `validate()` 快照→dev #16 红+探针 P2 红（旧 OK 响应点亮 Next 进确认屏，`cf2/`） |

### 缺陷

无 P0/P1（上轮 P1/P2 均已修复并经独立反证确认）。

### 遗留风险（P3）
- 旧校验响应被丢弃后不自动重发，需下一次失焦触发再校验/报错（Review 已记小问题；探针验证下一次 blur 正常报错并禁用 Next）。
- 既有结构/内容偏差（Review/Worker 已声明、非阻塞）：确认屏 6 条表单事实行替代原型步骤 1–5 且「开始安装」禁用留 07；参数屏新增 ASR 目录、拆分 ASR GPU/端口、三个下拉加「默认…」占位项；摘要端口/目录显示「默认」而非检测实际值。
- 未选组件的参数字段仅 `disabled`，无视觉置灰（原型无该状态）。
- 未在 Kylin 真机/真实桌面浏览器人工目视（Chrome 159 headless 1280×1000 + 901/900/641/640 断点实测）；执行/结果两屏属 07、卸载属 08；无 CI pipeline。

**遗留风险：** 上述 P3 行为/结构偏差与未覆盖项；无未解决 P0/P1。

## Rework Log

- 2026-12-19 QA FAIL（full，head `bff56ebbc`）→ `changes-requested`：P1 参数屏三个下拉（TTS 绑定/常驻方式/局域网网关访问）的「默认」选项缺 `value`（`app.js` `el()` 跳过空字符串属性），选回默认发送中文标签，服务端 400 `bad_field` / 驱动判非法，阻断下一步；P2 `validate()` 旧响应竞争可让非法端口进确认屏（Review 已记小问题）。
- 2026-12-19 21:27 返工派工：worker `ctx_64e5dd9c0af7`（`opencode-go/deepseek-v4.1-flash`，`worker-show` 配置回读一致），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/06-webui-install-screens`；定向修 P1 + P2（同一 `validate()` 流程小改），补回归测试，PR #6 自动更新、不新建 MR。
- 2026-12-19 返工完成（worker `ctx_64e5dd9c0af7`）：P1/P2 修复，commit `fa0bda002`（先失败回归测试）+ `f137f78e8`（修复），head `f137f78e8` 已 push 到 origin/github 与 gitlab；`test_state.mjs` 17/17、unittest 26 OK、`install-stack.test.sh` PASS=79 FAIL=0、真实服务+QA 桩驱动+Chrome headless 7/7 pass；`report-check.sh` rc=0；票重新进入 review。
- 2026-12-19 22:05 QA 复验 PASS_WITH_RISK（full，head `f137f78e8`）→ `ready-to-merge`：P1/P2 均修复并经独立探针与反证确认，无新增 P0/P1/P2；证据 `evidence/qa-iw06-f137f78e8/`。

## Outcome

PR #6 merged at c613a8dd; tests: node --test test_state.mjs 17/17 + python3 unittest 26 OK + install-stack 79/0 (head f137f78e8); post-merge node 17/17 + unittest 26 OK; install-stack post-merge blocked by other agents' hung runs on ports 18835/18836 (code byte-identical to head)
