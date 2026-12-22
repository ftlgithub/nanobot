# 05: WebUI 参数页「模型配置」卡片（自动填充 / 拉取列表 / 改选与回退 / 摘要结果展示）

**What to build:** 在 WebUI 安装向导参数页新增「模型配置」卡（主程序卡之后、语音卡之前，仅主程序相关）：URL 输入 + 「获取模型列表」按钮（复用 `.path-row`/`.btn.small`）、可选 API Key 密码框（已配置时提示「已配置，留空保留」，不回显）、模型选择区（拉取成功用 `<select>` 列出并默认选中已有默认模型/首个，可改选；失败或空列表切为文本输入手填模型名，非必填）、状态行（加载中 / 已获取 N 个模型 / 自动填充来源 / 中文错误 / 未配置）与失败提示 `.note`（可手填或暂不配置，不阻塞）；进入参数页及切换 `data_dir`（用户未手改模型字段时）调用 detect 自动填充并拉取；摘要、侧栏、确认页、执行计划与结果页显示所选 provider/model 或「未配置模型」；`canContinue` 允许未配置模型继续；`resultModel` 增加 model 段；`styles.css` 仅把 `input[type=password]` 并入现有输入框样式（不新增 token）；所有服务端/用户文本按文本转义渲染，无外部资源；API Key 值不进入页面 DOM 文本/状态提示/本地状态快照/错误文案。

**Blocked by:** 04

**Surface:** ui

**Design:** `.scratch/install-model-config/prototype/design-delta.md @ aebd80511`

**模块:** `packaging/webui/app/state.js`、`packaging/webui/app/app.js`、`packaging/webui/app/styles.css`、`packaging/webui/tests/test_state.mjs`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-webui-params-model-card

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/22 head `e1e4187e0`（base `sync/v0.4.2`）

- [x] 参数页渲染第三张 `.card`「模型配置」（按 design-delta 复用既有 class，不新增 token、颜色或组件）；未选主程序时不显示。
- [x] URL 输入与「获取模型列表」调用 `/api/model-config/fetch`：加载中禁用按钮并显示进行中状态；成功列出模型并默认选中已有默认模型（在列表）否则首个，改选后表单与摘要同步；失败/空列表显示中文错误与手填输入，可留空继续。
- [x] API Key 使用 `type=password` 输入且不回显；已有 key 时只显示已配置提示；key 不进入摘要/确认显示、页面 DOM 文本、状态提示、错误文案、本地状态快照与服务端快照（DOM 挂载测试断言页面文本与属性中无 key 明文）。
- [x] 进入参数页调用 `/api/model-config/detect` 自动填充 URL 与模型并拉取列表；切换 `data_dir` 且用户未手改模型字段时重新检测回填，已手改则保留用户输入；刷新后从 `/api/state` 恢复 URL/列表/已选模型/状态。
- [x] 摘要、侧栏、确认页显示模型（provider/model 或「未配置模型」）；未配置时 `canContinue` 为真且可开始安装；结果页显示 `result.model`（provider/model 或未配置标注）。
- [x] `state.js` 纯模型函数（`FIELDS`/`paramsModel`/`summaryModel`/`confirmModel`/`resultModel`/`formPayload`）与 DOM 挂载测试覆盖：列表/手填/未配置/错误/加载/来源状态、切换目录重检、未配置可继续、密码输入与 XSS 文本转义。
- [x] `styles.css` 仅新增/扩展密码输入样式（0 新 token）；页面无外部 CDN/字体/图标；`node --test packaging/webui/tests/test_state.mjs` 全绿。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 服务端 API 与密钥存储（04）。
- 共享模块、安装脚本与 TUI（01–03）。
- 修改六屏结构、步骤条、卸载模式页面或引入暗色主题。
- 模型请求参数（temperature 等）与多 provider 管理。

## 风险

- 自动填充与用户手改的边界：切换 `data_dir` 时不能覆盖用户已输入的 URL/模型/API Key；需用「是否手改」标记并测试。
- 密码框值不得进入摘要、错误提示、页面 DOM 文本、本地状态快照或日志；前端状态中只保留布尔/占位提示；测试需断言页面文本/属性与状态模型均无 key 明文。
- 模型卡增加参数页高度，需在 900px/640px 断点下不破坏既有布局与目录选择对话框。

## 交接

- 阶段：merge → done
- 结论：head `e1e4187e0` full 7/7 通过；dev `test_state.mjs` 62/62、`install-stack.test.sh` 304/0；独立纯模型探针 60/60 + 反证 6 组、独立真实 UI 探针（head 源码 + QA 自带驱动桩/假模型服务 + headless Chrome）28/28；MR OPEN/MERGEABLE/CLEAN、reviewThreads 0、与 `origin/sync/v0.4.2` merge-tree rc=0
- 证据：`## QA Evidence` + `evidence/qa-nb-imc05-e1e4187e0/`（SUMMARY、探针、截图、日志）
- 遗留风险（P3）：手改/输入 key 置 `modelTouched` 后切 `data_dir` 不再自动重检；一次 fetch 失败清空服务端模型列表（刷新回落手填）；900/640 仅 headless 几何+截图，仓库无 CI
- 下一步：merge-butler 合并；真实模型服务/网关端到端归 07
- 链接：https://github.com/ftlgithub/nanobot/pull/22
- QA: full

## Review Digest
- 改动面：app.js +248/−19、state.js +216/−7、styles.css +1/−1、test_state.mjs +607/−4（4 文件 +1072/−31，全在声明模块）
- 风险点：API Key 边界与保存竞态、detect/fetch 状态切换、data_dir 重检与手改冲突
- 建议先测：进入参数页自动 detect 回填 + 拉取；key 保存与 fetch 竞态；失败/空列表手填；未配置继续安装
- 已知未覆盖：900px/640px 真机视觉；切换至无配置目录时旧目录自动填充 URL/模型残留（Nit）
- 不阻塞项：`data_dir` 每次 blur 无条件重检；`applyModelDetection` 不在 not_found 时清空旧回填；确认页模型行文案与 design-delta §1.2 略有出入
- QA 建议：full（非测试 3 文件 465 行 > T0，且为参数页/摘要/结果页可见 UI 变更）

## Worker Report

status: done, ready for review (worktree clean, branch pushed, no out-of-scope changes)
branch: feat/05-webui-params-model-card (HEAD e1e4187e0, pushed to origin)
mr: https://github.com/ftlgithub/nanobot/pull/22 (base sync/v0.4.2, the remote default branch)
tests: node --test packaging/webui/tests/test_state.mjs -> 62 tests / 62 pass / 0 fail; bash packaging/tests/install-stack.test.sh -> PASS=304 FAIL=0 (tail -3, includes install-stack.sh line guard and shared-module structure assertions)
acceptance: 7/7 完成 — 参数页第三张「模型配置」卡（主程序后语音前，未选主程序不渲染，复用既有 class、0 新 token/颜色/组件）；获取列表加载中禁用按钮、成功用 select 默认选中已有模型（在列表）否则首个、失败/空列表切手填并给中文错误与 .note；API Key 为 password 不回显，key 不进摘要/确认/页面文本与属性/本地视图快照/错误文案（测试断言）；进入参数页与 data_dir 未手改时 detect 回填、已手改不覆盖、刷新从 /api/state 恢复；摘要/侧栏/确认显示 provider/model 或「未配置模型」，未配置时 canContinue/canStart 仍为真，结果页显示 result.model（未配置为 .pill.warn）；styles.css 仅把 input[type=password] 并入既有输入规则，前端无外部资源
risks: 900px/640px 断点只按既有 grid/path-row 复用保证布局，未做真机截图（视觉由 QA 独立验）；API Key 在浏览器密码框内保留到提交为止，本地视图只存 hasApiKey 布尔，服务端只存布尔快照；fetch 若在 key 保存途中点击会先等待该保存完成再请求（有专门 DOM 用例）
questions: 无
tdd: seam = state.js 纯模型 + packaging/webui/tests/test_state.mjs 的 node --test（含极简 DOM 挂载）。先加模型卡单测（模块导出缺失即红），再实现 state.js 转绿；随后加 4 条 DOM 挂载/样式测试（无模型卡、无 detect 请求、无 password 选择器失败）→ 接 app.js + styles.css 转绿；key 保存竞态用例在移除 await 守卫时确定性失败、恢复后通过；最终 62/62，全量 install-stack PASS=304，无跳过场景
design-delta: 通过 — §1.1 复用映射 9 行（.card/.grid/.full/label.f/.path-row/.btn.small/select/.hint+pills/.field-err/.note/data_dir 重检）全部用既有形态实现；§1.2 摘要 .row/.sum、确认编号行、结果 .card+.kv 与 .pill.warn 通过；§2 新增清单仅实现 styles 的 1 条选择器扩展（0 新 token，测试断言 token 数不变），TUI ui_passwordbox 未覆盖（属 07 票范围）；§3 视觉变更点 1–7 中 WebUI 部分通过且未改原型 index.html；§4 状态覆盖 empty/loading/partial/error/success 通过，long-running 的 model 步沿用既有步骤 UI（驱动侧 03/06）

## QA Evidence

- run 1 · head `e1e4187e0` · 2026-12-22 14:25
**结论：** PASS_WITH_RISK
**范围：** full
- 定档：`qa-tier.sh suggest` T1（`review_suggest_not_smoke(full)`、非测试 3 文件 492 行、ui_visual_unknown），交接 `QA: full` 只升不降 → full；预算 3600s，elapsed 1614s（未超）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 第三张「模型配置」卡（主程序后语音前、仅主程序相关、复用既有 class） | ✅ | 真实 UI 卡片顺序/class（U3/U4）；无主程序不出卡（state A7） |
| 2 | URL+获取列表：加载禁用、成功列表默认选中、改选同步、失败/空列表手填+中文提示+可留空继续 | ✅ | UI U6/U7/U11/U15/U16/U17；loading（state B8，现场「获取中…」） |
| 3 | API Key password、不回显、已配置提示、key 不进摘要/确认/DOM/状态/错误 | ✅ | UI U5/U9/U13/U14/U24/U27；state F2/F4/F5/G8 |
| 4 | 进入参数页 detect 自动填充并拉列表；data_dir 未手改重检、已手改保留；刷新恢复 | ✅ | UI U7/U12/U18/U20；state D1–D6/E1–E7/F1–F3 |
| 5 | 摘要/侧栏/确认页/结果页显示模型或「未配置模型」；未配置可继续；result.model | ✅ | UI U10/U17/U21/U23；state G1–G7/H1–H2 |
| 6 | state.js 纯模型函数 + 挂载测试覆盖（列表/手填/未配置/错误/加载/来源/重检/密码/XSS） | ✅ | 独立探针 60/60 + 反证 6 组；dev `test_state.mjs` 62/62 |
| 7 | styles.css 仅扩展密码输入、0 新 token、无外部资源、测试全绿 | ✅ | state I3/I4/I5；install-stack 304/0 |

**证据：**
- 隔离 worktree `/Users/ftl/.qa-nanobot-imc05-e1e4187e0` @ `e1e4187e0`（base `43e6db8a7`）；base worktree `/Users/ftl/.qa-nanobot-imc05-base`
- dev：`node --test packaging/webui/tests/test_state.mjs` 62/62；`bash packaging/tests/install-stack.test.sh` 304/0（首次 302/2 为未触及的 macOS 端口检测 flaky，重跑 304/0，base 亦 304/0）
- 独立纯模型探针 `qa05_state_probe.mjs` head 60/60；反证 6 组各定向红：cpA F4/F5（key 进 defaults）、cpB D3（去 touched 守卫）、cpC C2（fetch 覆盖手填）、cpD E7（去主程序闸）、cpE A7（无主程序也出卡）、cpF A5（password→text）
- 独立真实 UI 探针 `qa05_ui_probe.mjs` 28/28：head 源码起 WebUI + QA 自带 stub 驱动/假 `/v1/models` + headless Chrome；覆盖 detect 回填与来源、data_dir 重检、手改保留、fetch 成功/失败、key 保存后 DOM/`/api/state`/请求日志无明文、刷新恢复、确认页与结果页模型行、900/640 无横向溢出、无 JS 异常
- MR #22 head 与 `refs/pull/22/head` 一致、MERGEABLE/CLEAN、reviewThreads 0；与 `origin/sync/v0.4.2` merge-tree `39ca4bb1e2ed047eb6a81b804899e05d66a7b14d`（rc=0）
- 截图：`params-900.png`、`params-640.png`、`confirm-1280.png`、`result-1280.png`；详见 `evidence/qa-nb-imc05-e1e4187e0/SUMMARY.md`

**遗留风险：**
- P3 手改/改选模型字段或输入 API Key 置 `modelTouched`，之后切 `data_dir` 不再自动重检（保守不覆盖用户输入，刷新后可恢复；U18 已验证保留）
- P3 一次 fetch 失败会清空服务端模型快照的列表/URL（`record_model_error`），刷新回落手填（表单 URL/模型仍从 draft 恢复），需再点获取列表
- P3 `modelCard` 仅按表单值在列表中选默认项；只有 `state.model.selected` 而表单值缺失时选首个（正常 detect/刷新都会先写表单，未复现）
- 900/640 为 headless Chrome 几何断言+截图，未真机浏览器；仓库无 CI

## Outcome

MR !22 merged by merge-butler at ba6d9df; tests: bash packaging/tests/install-stack.test.sh PASS
