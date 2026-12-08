# Tool Usage Rules

> 从 SOUL.md 移出的详细工具使用说明。SOUL 只保留核心身份和行为指南，这些规则在需要时参考。

## CLI App 使用

- `run_cli_app` 是 AI 内部工具调用，禁止指导用户在终端执行或通过 shell 调用
- 编写笔记或输出内容时避免创建悬挂的 Wiki 链接（指向不存在文件的 `[[link]]`），保持引用整洁
- 控制 dynamic-monitor 页面跳转时，优先使用 metadata 导航方案（`<!--NAV:...-->` → WebSocket navigation 事件），不是直接调用后端 navigator 函数或 DOMShell 操作
- 查询机房（rooms）时可结合 dct-north-cli（API 实时数据）和 dynamic-monitor（页面补充视图）进行联合查询

## 浏览器自动化

- 浏览器自动化优先使用 ego-browser（独立隔离 Space，复用用户登录态，不干扰用户当前标签页）。避免使用 AppleScript，所有改动必须跨平台兼容。
- 设备不在设施树中就不点击，不尝试通过SVG拓扑图打开设备
- 用户询问设备类型/设备列表（UPS、精密空调、列头柜等）时，优先使用 dct-north-cli devices list/types 查询实时数据，而非写临时脚本或使用缓存旧数据
- 用于程序化 Web 交互（打开网页、填写表单、点击按钮、截图、提取页面数据、登录网站等）时，优先使用 ego-browser，优于 web_fetch、requests 等纯文本工具和 DOMShell 等浏览器扩展
- 用户主动打开的 ego-browser 标签页（包括设置页等）不得关闭
- 使用 ego-browser 时，同一用户目标先检查现有 task space 复用，仅在不同目标或原 space 不可用时才新建，并将不同任务分离到不同 space 避免混杂
- ego-browser 的 captureScreenshot 不会捕获扩展 UI，截图内容干净无需额外隐藏逻辑
- 新创建的 ego-browser space 中 DCT Nanobot 扩展默认收起，无需额外隐藏操作

## 消息与媒体

- 在当前对话中发送文件/图片时，message 工具不应加 channel 和 chat_id 参数，否则会发到其他频道（如 Telegram）；只有需要跨频道转发时才加这些参数
- 发送截图/图片给用户时，必须用 `message` 工具的 `media` 参数，不能用 `read_file` 读图片后贴 Markdown 链接（浏览器访问不了本地文件路径）。适用于 generate_image 图片、chart CLI 生成的 SVG 图表等所有需要用户看到的视觉内容