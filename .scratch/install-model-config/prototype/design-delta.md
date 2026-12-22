# Design Delta · install-model-config（安装向导模型配置）

- 模式：existing（沿用已采纳的安装器 WebUI 设计系统与 TUI 对话框，不建第二套视觉语言）
- Surface：mixed（参数页模型卡与 TUI 屏幕是 ui；共享模块、驱动与 HTTP API 是 backend）
- 依据：`.scratch/install-model-config/spec.md`、`packaging/webui/app/styles.css`（基准为 `packaging/webui/prototype/index.html`）、`packaging/webui/prototype/README.zh-CN.md`、`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/docs/INSTALL-WIZARD.zh-CN.md`、`docs/adr/0001-install-stack-ndjson-driver.md`、`docs/adr/0002-installer-webui-auth-trust-boundary.md`
- 结论：**0 个新组件、0 个新 token、0 个第三方依赖**。参数页新增第三张 `.card`「模型配置」，全部由现有 `.card` / `.grid` / `.full` / `label.f` / `input` / `select` / `.path-row` / `.btn.small` / `.hint` / `.field-err` / `.pill` / `.note` / `.kv` 组合；唯一新增的样式规则是把 `input[type=password]` 并入现有输入框样式选择器。TUI 在语音屏之后新增模型配置屏，沿用 `ui_inputbox` / `ui_menu` / `ui_yesno` 与 whiptail 对话框形态，仅新增一个 `ui_passwordbox` 适配器（`--passwordbox` / 纯文本不回显输入）。
- 产物：`packaging/webui/app/styles.css`、`packaging/webui/app/app.js`、`packaging/webui/app/state.js`（实现阶段落盘）；本文件为设计契约，无独立 HTML 原型。
- 静态审查：通过（2026-12-22）——5 字段齐全；新增清单仅 1 条输入类型样式规则；0 新 token；无外部 CDN / 远程图片 / 外部字体；所有新文案为中文；未引入新颜色、新圆角、新断点。

## 1. 复用映射

### 1.1 WebUI 参数页「模型配置」卡（新卡，第三张）

| 区块 | 用什么 | 说明 |
|---|---|---|
| 卡片外壳 | `.card` + `.card h2` | 标题「模型配置」；位置在主程序卡之后、语音卡之前（主程序相关，选主程序时显示） |
| 栅格 | `.grid` + `.full` | 两列栅格，URL 与状态/模型区按需跨列；≤640px 自动单列 |
| URL 行 | `.full` + `label.f` + `.path-row` + `input[type=text]` + `.btn.small` | 标签「模型服务 URL」，输入框占满剩余宽度，右侧按钮「获取模型列表」；与路径字段的「选择…」同一形态 |
| API Key | `label.f` + `input[type=password]` | 可选密码框，`autocomplete="off"`；已有时在 `.hint` 写「已配置，留空保留」；不回显、不写摘要 |
| 模型选择 | `label.f` + `select`（拉取成功时）/ `input[type=text]`（失败或空列表时手填） | 拉取成功列出模型并默认选中已有默认模型（在列表）否则首个，可改选；失败/空列表切为手填模型名（非必填） |
| 状态行 | `.hint` + `.pill`（`info` / `ok` / `warn` / `err` / `plain`） | 加载中 `info`「获取中…」、成功 `ok`「已获取 N 个模型」、自动填充来源 `plain`「来自已有配置：<路径>」、失败 `err` 中文原因、未配置 `plain`「未配置模型」 |
| 字段错误 | `.field-err` | URL 非法/过长等校验错误显示在 URL 输入下方；「下一步」在错误未修正前禁用 |
| 未配置提示 | `.note` | 拉取失败或空列表时的说明块：可手填模型名，或保持留空「暂不配置」，不阻塞安装 |
| 目录自动重检 | 沿用主程序卡的 `data_dir` 字段变化事件 | 用户未手改模型字段时重新检测回填；已手改则保留用户输入 |

### 1.2 WebUI 摘要 / 侧栏 / 结果

| 区块 | 用什么 | 说明 |
|---|---|---|
| 摘要行 | `.row`（`.k` / `.v`）与 `.aside .sum li` | 新增一行「模型」：`<provider> / <model>`（及 URL），未配置显示「未配置模型」 |
| 确认页 | `.row` 编号行 | 计划含 `model` 步时显示「写入模型配置 → `<data_dir>/config.json`（provider / model）」；未配置时显示「未配置模型（安装后可在设置页配置）」 |
| 结果页 | `.card` + `.kv`（`.k` / `.v`）或 `.row` | 「模型配置」卡显示 provider、model、URL（无 key），未配置时显示 `⚠ 未配置模型` 的 `.pill.warn` |
| 执行页 | 现有 `.step` + `.pill` | 新步骤 id `model`，标题「模型配置」，状态胶囊沿用现有映射（进行中/成功/已就绪跳过/失败/跳过） |

### 1.3 TUI 模型配置屏（新屏，仅主程序）

| 区块 | 用什么 | 说明 |
|---|---|---|
| 已有配置提示 | `ui_msgbox` / `say` 文本 | 显示检测到的来源与已填 URL/模型；无已有配置时给默认示例 URL 占位提示 |
| URL 输入 | `ui_inputbox`（纯文本回退） | 标签「模型服务 URL」，允许留空（暂不配置） |
| API Key | `ui_passwordbox`（新适配器：whiptail `--passwordbox`；text 模式 `read -rs`） | 可选，留空保留已有 key；提示文案说明不回显、不落日志 |
| 获取列表 / 改选 | `ui_menu` | 选项：模型列表（已有默认模型排首并标注「已有默认」）、「手动输入模型名」、「暂不配置」；失败时先 `ui_msgbox` 显示中文错误，再给「重试 / 手动输入 / 暂不配置」菜单 |
| 手动模型名 | `ui_inputbox` | 非必填，留空等同暂不配置 |
| 摘要 / 计划 | 现有 `summary_text` / `build_plan` 文本 | 增加一行「模型：`<provider> / <model>`」或「模型：未配置」 |

## 2. 新增清单

| 新增 | 为什么不能复用 | 规模 |
|---|---|---|
| 样式规则：把 `input[type=password]` 加入现有 `input[type=text],input[type=number],select` 选择器（以及 `input:focus` 不变） | 现行样式未覆盖密码输入框；不新增规则会导致宽度/边框/圆角与其它输入不一致 | 1 条选择器扩展 |
| TUI `ui_passwordbox` 适配器（whiptail `--passwordbox` / 纯文本不回显 `read -rs`） | 现有 `ui_inputbox` 在 whiptail 下明文回显、在纯文本下也明文；API Key 需要不回显 | 1 个函数，两种 UI 后端 |
| 无新组件、无新 token、无新颜色、无新断点、无第三方依赖 | 模型卡完全由 `.card` / `.grid` / `.path-row` / `.btn.small` / `select` / `.hint` / `.field-err` / `.pill` / `.note` 组合 | — |

## 3. 视觉变更点

1. **参数页多一张「模型配置」卡**：放在「主程序」与「语音」之间，沿用同一 `.card` 间距（`.card + .card` 16px）、同一 `.grid` 两列与 `.full` 跨列；标题字号与其它卡一致。
2. **URL + 动作按钮**：URL 输入与「获取模型列表」按钮放在 `.path-row` 内，形态与「选择…」按钮一致；按钮在拉取中禁用并显示「获取中…」，不引入 spinner 或新图标。
3. **API Key 密码框**：视觉与文本输入完全一致，仅 `type=password` 遮蔽输入；已配置状态只用 `.hint` 文字说明，不回显任何字符或掩码长度。
4. **模型选择区**：成功时是现有 `select`；失败/空列表时是现有文本输入，不做自定义下拉；状态行用 `.hint` + `.pill` 表达加载/成功/错误/来源，不新增警示色。
5. **摘要/确认/结果**：模型信息作为既有 `.row` / `.sum` / `.kv` 的一行，未配置用既有 `.pill.warn` 或「未配置模型」文案，不新造卡片类型。
6. **TUI**：新屏与现有 `screen_voice` 同一交互范式（`ui_inputbox` / `ui_menu`），仅 API Key 用 `ui_passwordbox` 不回显；文本摘要多一行「模型」。
7. **不改原型 `index.html`**：原型保持已采纳状态；本次变更全部落在实现样式与 design-delta。

## 4. 页面清单 + 状态覆盖

页面：WebUI 安装向导（参数页新增卡；摘要/执行/结果页新增模型行与模型步）+ TUI 安装向导（新增模型屏；摘要/结果/报告新增模型信息）。卸载模式不变。

| 状态 | 表现 |
|---|---|
| empty | 未检测到已有配置且未拉取：URL 输入为空并显示示例占位（`http://<host>:<port>/v1`），模型选择区显示「尚未获取模型列表」的 `.hint`；列表为空：显示 `.note`「服务未返回模型，可手动填写模型名或暂不配置」+ 手填输入 |
| loading | 自动检测 / 拉取中：「获取模型列表」按钮禁用、`.pill.info`「获取中…」；安装执行中 `model` 步 `.pill.info` 进行中 |
| partial | 已有配置检测到 URL 但拉取失败：URL 保持预填，状态行 `.pill.err` 中文原因，仍可手填或暂不配置；已有配置 JSON 损坏：`.pill.warn` 提示并停止自动填充，不覆盖文件 |
| error | URL 非法/连接失败/超时/401/403/非 2xx/非 JSON：字段下方 `.field-err` 或状态行 `.pill.err` 中文原因（不含 key、不含响应体）；安装步骤失败沿用现有失败操作条（重试/跳过/中止） |
| permission | 未带会话/Origin 校验失败：沿用现有 401/403 与整页错误；无 API Key 访问需鉴权的模型服务：状态行提示「鉴权失败（401/403），请检查 API Key」 |
| success | 拉取成功：`select` 列出模型并默认选中，`.pill.ok`「已获取 N 个模型」；自动填充来源用 `.pill.plain`「来自已有配置」；摘要/结果显示 provider / model |
| long-running | 安装执行页 `model` 步与其他步骤一致显示状态、耗时与日志；日志与结果页不出现 API Key |

## 5. 响应式 / 主题策略

- 沿用现有断点，不新增断点：
  - ≤900px：`.wrap` 单列，摘要 `order:-1`（模型摘要行随摘要一起置顶）；
  - ≤640px：`.grid` 单列，URL 行 `.path-row` 仍为「输入 + 按钮」横向排列（按钮不折到输入上方）；`.actions` 按钮可换行。
- 主题：只用 `:root` 既有变量与现有硬编码中性色（与 `styles.css` 一致），不新增颜色、字体、阴影或圆角。
- 滚动与离线：模型卡不引入内部滚动；页面整体滚动；无远程图片、无 CDN、无字体外链、无图标库；图标仍用文字/符号。
- TUI：沿用 whiptail 高度/宽度计算（`box_h` / `box_w`）与纯文本回退，不新增终端能力依赖。
