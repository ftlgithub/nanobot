# 05: WebUI 参数页「模型配置」卡片（自动填充 / 拉取列表 / 改选与回退 / 摘要结果展示）

**What to build:** 在 WebUI 安装向导参数页新增「模型配置」卡（主程序卡之后、语音卡之前，仅主程序相关）：URL 输入 + 「获取模型列表」按钮（复用 `.path-row`/`.btn.small`）、可选 API Key 密码框（已配置时提示「已配置，留空保留」，不回显）、模型选择区（拉取成功用 `<select>` 列出并默认选中已有默认模型/首个，可改选；失败或空列表切为文本输入手填模型名，非必填）、状态行（加载中 / 已获取 N 个模型 / 自动填充来源 / 中文错误 / 未配置）与失败提示 `.note`（可手填或暂不配置，不阻塞）；进入参数页及切换 `data_dir`（用户未手改模型字段时）调用 detect 自动填充并拉取；摘要、侧栏、确认页、执行计划与结果页显示所选 provider/model 或「未配置模型」；`canContinue` 允许未配置模型继续；`resultModel` 增加 model 段；`styles.css` 仅把 `input[type=password]` 并入现有输入框样式（不新增 token）；所有服务端/用户文本按文本转义渲染，无外部资源；API Key 值不进入页面 DOM 文本/状态提示/本地状态快照/错误文案。

**Blocked by:** 04

**Surface:** ui

**Design:** `.scratch/install-model-config/prototype/design-delta.md @ aebd80511`

**模块:** `packaging/webui/app/state.js`、`packaging/webui/app/app.js`、`packaging/webui/app/styles.css`、`packaging/webui/tests/test_state.mjs`

**Worktree:**

> 🔵
**Status:** ready-for-agent

**MR:**

- [ ] 参数页渲染第三张 `.card`「模型配置」（按 design-delta 复用既有 class，不新增 token、颜色或组件）；未选主程序时不显示。
- [ ] URL 输入与「获取模型列表」调用 `/api/model-config/fetch`：加载中禁用按钮并显示进行中状态；成功列出模型并默认选中已有默认模型（在列表）否则首个，改选后表单与摘要同步；失败/空列表显示中文错误与手填输入，可留空继续。
- [ ] API Key 使用 `type=password` 输入且不回显；已有 key 时只显示已配置提示；key 不进入摘要/确认显示、页面 DOM 文本、状态提示、错误文案、本地状态快照与服务端快照（DOM 挂载测试断言页面文本与属性中无 key 明文）。
- [ ] 进入参数页调用 `/api/model-config/detect` 自动填充 URL 与模型并拉取列表；切换 `data_dir` 且用户未手改模型字段时重新检测回填，已手改则保留用户输入；刷新后从 `/api/state` 恢复 URL/列表/已选模型/状态。
- [ ] 摘要、侧栏、确认页显示模型（provider/model 或「未配置模型」）；未配置时 `canContinue` 为真且可开始安装；结果页显示 `result.model`（provider/model 或未配置标注）。
- [ ] `state.js` 纯模型函数（`FIELDS`/`paramsModel`/`summaryModel`/`confirmModel`/`resultModel`/`formPayload`）与 DOM 挂载测试覆盖：列表/手填/未配置/错误/加载/来源状态、切换目录重检、未配置可继续、密码输入与 XSS 文本转义。
- [ ] `styles.css` 仅新增/扩展密码输入样式（0 新 token）；页面无外部 CDN/字体/图标；`node --test packaging/webui/tests/test_state.mjs` 全绿。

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

（由接手 Bot 填写）
