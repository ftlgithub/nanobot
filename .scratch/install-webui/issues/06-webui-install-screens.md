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

**MR:**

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
