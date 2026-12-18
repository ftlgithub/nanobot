# Design Delta · install-webui（安装器 WebUI）

- 模式：existing（Orca 产品外的一次性安装网页；沿用已采纳的静态原型，不建第二套设计系统）
- Surface：mixed（页面是 ui；HTTP 服务是 backend）
- 依据：`.scratch/install-webui/spec.md` @ `eaf69c953`、`packaging/webui/prototype/index.html` @ `d0368b176`、`packaging/webui/prototype/README.zh-CN.md`、`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/docs/INSTALL-WIZARD.zh-CN.md`、`docs/adr/0001-install-stack-ndjson-driver.md`、`docs/adr/0002-installer-webui-auth-trust-boundary.md`
- 结论：**0 个新组件、0 个 token、0 个第三方依赖**。安装模式六屏 1:1 照 `index.html`；卸载模式六屏只用原型已有的 class 与形态；唯一新增的样式规则是窄屏顶栏换行。
- 产物：`packaging/webui/prototype/index.html`（安装，已采纳，不改）；`.scratch/install-webui/prototype/uninstall.html`（卸载六屏静态原型，新增）。
- 静态审查：通过（2026-12-18）——5 字段齐全；新增清单只有 1 条响应式规则；0 新 token；无外部 CDN / 远程图片 / 外部字体。

## 1. 复用映射

### 1.1 全局骨架（安装与卸载共用）

| 区块 | 用什么 | 说明 |
|---|---|---|
| 顶栏 | `.topbar` / `.topbar-in` / `.brand` / `.mark` | 「耘」标记 + 「耘智管家 · 安装向导」；不改品牌 |
| 模式切换 | `.steps button` 胶囊 | 安装 / 卸载两个按钮，放在步骤条最前，用一条 `border-left` 分隔；当前模式用 `.on` |
| 步骤条 | `.steps` + `.steps button.on` | 安装：检测 / 选择 / 参数 / 确认 / 执行 / 结果；卸载：检测 / 清单 / 选项 / 确认 / 执行 / 结果 |
| 主机信息 | `.host` | 实际 IP / 主机名 + 系统名，运行时注入，不写死 |
| 主栅格 | `.wrap`（`1fr 310px`） | 左内容 + 右摘要；≤900px 摘要 `order:-1` |
| 卡片 | `.card` | 所有区块 |
| 摘要 | `.aside .card` + `.sum` + `.note` | sticky；安装/卸载各一套摘要行 |
| 屏幕切换 | `.screen` / `.screen.on` | 单页多屏，不换路由 |

### 1.2 安装六屏（照 `index.html`）

| 屏 | 原型区块 | 交互稿 |
|---|---|---|
| 1 检测 | `#s-detect`：`.card` + `.row`（`.k` / `.v` / `.pill.ok|warn|err`）+ `.actions` | §4.1 |
| 2 选择 | `#s-select`：`.choice`（checkbox + `.t` / `.d` / `.tag` / `.why` / `.disabled`） | §4.2 |
| 3 参数 | `#s-params`：两张 `.card`；`.grid`（2 列，`.full` 跨列）、`label.f`、`input` / `select`、`.hint` | §4.3 + §4.4（按原型合并为一屏） |
| 4 确认 | `#s-summary`：`.row` 编号行 + `.note` 影响范围 + `.actions` | §4.5 |
| 5 执行 | `#s-progress`：`.bars`、`.hint` 百分比/耗时、`.step` 行 + `.pill`、`.log` | §4.6 |
| 6 结果 | `#s-result`：`.card` + `.kv`（`.k` / `.v` / `.copy`）、`pre`、`.actions` | §4.7 |

### 1.3 卸载六屏（新，`uninstall.html`）

| 屏 | 用的既有形态 | 内容 |
|---|---|---|
| 1 检测 | `.card` + `.row` + `.pill` | 网关 / TTS / STT / ASR：`已安装`（ok）/ `未检测到`（plain），附进程或目录一行；底部 `[重新检测] [继续]` |
| 2 清单 | `.choice` + `.tag pill` | 每个已装组件一张卡，默认勾选；说明「取消勾选表示保留」 |
| 3 选项 | `.choice` + `.note` + `.btn.danger` | 「删除程序文件」默认不勾；「删除数据目录」默认不勾，勾选后显示路径警告与「我确认删除（不可恢复）」二次确认 |
| 4 确认 | `.row` + `.note` | 列出将删除的 PM2 应用、systemd 单元、容器、目录；注明「不会改动其他 PM2 应用」；`[返回修改] [开始卸载]`（danger） |
| 5 执行 | 同安装执行屏 | `.bars` + `.step` + `.log`；失败操作条同安装 |
| 6 结果 | `.row` + `.pill` + `.actions` | 已删除（ok）/ 保留（plain）/ 失败（err）；`[查看完整日志] [下载报告] [完成]` |

## 2. 新增清单

| 新增 | 为什么不能复用 | 规模 |
|---|---|---|
| `@media(max-width:640px){.topbar-in{height:auto;min-height:56px;flex-wrap:wrap;padding-top:8px;padding-bottom:8px}}` | 顶栏多了模式切换，窄屏必须换行；原规则固定 56px 会溢出 | 1 条规则 |
| 无新组件、无新 token、无第三方依赖 | 卸载全部由 `.card` / `.row` / `.choice` / `.pill` / `.btn` / `.note` / `.log` / `.kv` 组合 | — |

## 3. 视觉变更点

1. **顶栏多一个模式胶囊组**：安装 / 卸载，沿用 `.steps button` 的圆角、字号与 `.on` 底色；不新增颜色。
2. **卸载的破坏性动作**：主按钮用既有 `.btn.danger`（红字红边），数据目录删除的警告用 `.note`，确认用 `.choice` + `.why` 红字；不新造警示色。
3. **安装参数屏不拆页**：按原型把路径/端口和语音选项放在同一屏的两张卡里；交互稿 §4.3/§4.4 只是同一屏的两节。
4. **没有暗色主题**：原型只有亮色一套；本 feature 不新增暗色，若要跟随系统暗色需 owner 另签。
5. **不改原型 `index.html`**：安装屏就是它；所有新增只落在卸载原型与 design-delta。

## 4. 页面清单 + 状态覆盖

只有一个页面，按模式分两套六屏（见 §1.2 / §1.3）。状态覆盖（安装与卸载相同）：

| 状态 | 表现 |
|---|---|
| empty | 没有已装组件 / 没有可选组件：`EmptyState` 式卡片 + 说明，不显示假数字 |
| loading | 检测、字段校验、提交中：按钮禁用 + 行内 `进行中` 胶囊 / 骨架行 |
| partial | 部分检测项不可用：该行 `⚠ 警告` + 原因；可用组件照常可选 |
| error | 字段错误 `.field-err`；后端错误红色 `Callout` 卡（reason / next）；任务失败步骤 `✘ 失败` |
| permission | token 无效/过期：整页错误卡「链接无效或已过期，请在服务器终端查看最新地址」；非 root 的步骤失败在日志说明 |
| success | 结果页 `.pill.ok` + 地址 / 配置值 / 报告 |
| long-running | 执行屏：进度条、百分比、耗时、自动滚动日志、失败操作条 |

## 5. 响应式 / 主题策略

- 沿用原型断点，不新增断点：
  - ≤900px：`.wrap` 单列，摘要 `order:-1`；
  - ≤640px：`.grid` 单列；顶栏允许换行（§2 的唯一新规则）；`.actions` 保持右对齐，按钮可换行。
- 主题：只用 `:root` 里的既有变量；不写死新颜色，不覆盖原型的字体与阴影。
- 滚动：页面整体滚动；日志面板 `max-height:280px` 内滚动，暂停/恢复只改自动滚动行为。
- 离线：无远程图片、无 CDN、无字体外链；图标仍用文字/符号与现有样式。
