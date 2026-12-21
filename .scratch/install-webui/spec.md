# Spec: 安装包 WebUI 安装向导

## Problem Statement

语音栈已有 TUI 安装向导，但只能在服务器的 SSH 终端里操作：现场实施人员往往只有一台笔记本，需要在局域网里用浏览器完成安装；长表单、日志和多步确认在窄终端里难读，也没有刷新恢复、复制结果、下载报告的界面。现有一套已采纳的六屏表单原型，但没有对应的 Web 服务、会话、任务控制与卸载页面。

## Solution

在交付目录提供一个短生命周期的本地 Web 安装向导：`start-installer-webui.sh` 启动一个只用 Python 3 标准库的 HTTP 服务（默认 `0.0.0.0:8090`），终端打印带一次性 token 的地址；用户在内网电脑打开后，按**严格的六屏表单原型**完成检测、组件选择、参数、摘要、执行与结果，或用同一框架完成卸载。服务端保存会话与任务状态，页面刷新可恢复；所有安装动作仍由 `install-stack.sh` 编排，WebUI 不复制安装逻辑。前端零依赖、完全离线，视觉以 `packaging/webui/prototype/index.html` 为唯一基准。

## User Stories

1. 作为现场实施人员，我想在服务器终端启动 Web 安装向导并在自己的笔记本浏览器里打开，这样我不必在 SSH 终端里完成长表单。
2. 作为现场实施人员，我想用带一次性 token 的链接进入，这样不知道链接的人不能操作安装。
3. 作为现场实施人员，我想 token 换会话后从 URL 消失，这样地址栏和浏览器历史里不会留下长期凭据。
4. 作为现场实施人员，我想 token 过期时看到明确提示和「去服务器终端查看最新地址」的说明，这样我知道下一步该做什么。
5. 作为现场实施人员，我想在检测页看到操作系统、架构/C 库、沐曦卡与显存、内存/磁盘、端口和工具的逐项结果与原因，这样我能先发现不满足的条件。
6. 作为现场实施人员，我想重新检测，这样环境变化后不用重开向导。
7. 作为现场实施人员，我想在有组件不可用时仍进入选择页并看到置灰原因，这样我能只装可行的部分。
8. 作为现场实施人员，我想勾选主程序、extras、TTS、ASR 并看到预计磁盘占用，这样我能按现场需要选择。
9. 作为现场实施人员，我想不可安装的组件不进摘要，这样摘要不会骗我。
10. 作为现场实施人员，我想输入安装目录和数据目录，失焦即校验并显示展开后的绝对路径，这样我不用猜错误在哪。
11. 作为现场实施人员，我想输入网关端口和 WS 端口，看到范围、占用和互异校验，这样不会到执行阶段才失败。
12. 作为现场实施人员，我想在目录已存在或已有 `config.json` 时看到「复用/升级」提示，这样我不会意外覆盖。
13. 作为现场实施人员，我想设置 TTS 目录/端口/绑定、ASR 目录/模型目录/GPU/端口、常驻方式和局域网网关策略，这样我能适配现场资源。
14. 作为现场实施人员，我想在缺镜像或模型时看到准备提示且不能继续，这样我不会卡在执行阶段。
15. 作为现场实施人员，我想在摘要里看到将执行的每一步、目标路径、端口、常驻方式和影响范围，这样我能确认没有破坏性操作。
16. 作为现场实施人员，我想从摘要返回修改，这样不用重跑整个向导。
17. 作为现场实施人员，我想在执行时看到总进度、每步状态与耗时、实时日志，这样我能判断是否卡住。
18. 作为现场实施人员，我想暂停/恢复日志自动滚动，这样我能读错误。
19. 作为现场实施人员，我想某步失败时可以重试该项、跳过继续、查看日志或中止，这样我能按现场情况处理。
20. 作为现场实施人员，我想刷新或重连页面后回到当前步骤并继续看日志，这样网络抖动不会丢任务。
21. 作为现场实施人员，我想在另一个标签页打开时只看到进度、不能再开一个安装任务，这样不会并发写坏环境。
22. 作为现场实施人员，我想在结果页看到成功/失败汇总与退出码，这样我能判断整体结果。
23. 作为现场实施人员，我想一键复制浏览器扩展需要的网关地址、TTS 地址和客户端标识，这样我不用手抄。
24. 作为现场实施人员，我想一键复制网关转写配置 JSON 片段，这样我能直接贴进 `config.json`。
25. 作为现场实施人员，我想下载 Markdown 报告和查看完整日志，这样我能留档和排查。
26. 作为现场实施人员，我想在完成后退出服务，这样主机上不会留下常驻进程。
27. 作为现场实施人员，我想在安装/卸载之间切换，并在切换前确认重置未提交的表单，这样不会误带配置。
28. 作为现场实施人员，我想在卸载模式看到检测到的本栈组件并默认全选，这样我能保留不想删的组件。
29. 作为现场实施人员，我想分别选择是否删除程序文件和是否删除数据目录，并在删数据前二次确认路径，这样不可恢复的操作不会误触。
30. 作为现场实施人员，我想在卸载摘要里看到将删除的 PM2 应用、systemd 单元、容器和目录，并注明不动其他 PM2 应用，这样我能放心。
31. 作为现场实施人员，我想在卸载结果里看到已删除、保留和失败项，这样我能知道还剩什么。
32. 作为现场实施人员，我想同名但不属于本栈的 PM2 应用被拒绝并保留、计入失败，这样共享主机上的其他应用是安全的。
33. 作为现场实施人员，我想在服务已退出时看到「安装向导已关闭」页，这样我不会对着死页面操作。
34. 作为实施人员，我想 WebUI 与 TUI 的检测、默认值、校验和安全规则一致，这样两个入口不会给出不同结果。
35. 作为维护者，我想 WebUI 只调用 `install-stack.sh`、不复制安装逻辑，这样修脚本时两个前端同时受益。
36. 作为维护者，我想前端资源全部本地、无 CDN/外部字体/图标库，这样离线交付可用。
37. 作为开发者，我想拿到结构化的检测/进度事件而不是解析人类日志，这样前端和后端不会因日志措辞改变而坏。
38. 作为开发者，我想 WebUI 的 HTTP API 有黑盒测试、`install-stack.sh` 的驱动协议有桩测试，这样我能改实现而不怕回归。
39. 作为现场实施人员，我想区分「已就绪跳过」和「失败后跳过」，这样结果不会把两件事混成一件。

## Surface

mixed

- WebUI 服务（HTTP API、会话、任务控制）是 backend；六屏页面与卸载页面是 ui。拆票时逐票标注。

## Design System

- mode: existing
- source: `packaging/webui/prototype/index.html`（已采纳的六屏表单原型及其 CSS 变量）、`packaging/webui/prototype/README.zh-CN.md`（设计语言）、`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`（行为交互稿）
- constraints: 零第三方前端依赖、完全离线；无 CDN、外部字体或图标库；只沿用原型已有的颜色、圆角、间距、状态胶囊、按钮、卡片、日志与表格形态；不引入第二套视觉语言；响应式断点沿用原型的 900px / 640px。

## UX Decision Brief

- Job: 在内网电脑上通过浏览器完成语音栈的安装或卸载，并在结束时拿到可复制的配置值和可下载的报告。
- 用户模式 / 频率 / 风险: 现场实施人员，低频使用、高风险操作（root、改 PM2/systemd/docker、可删除数据）；界面必须把影响范围说清楚，危险操作默认关闭并要求二次确认。
- 核心路径: 打开带 token 的地址 → 检测 → 选择组件 → 参数（主程序 + 语音）→ 摘要 → 执行 → 结果（复制 / 下载报告）→ 退出服务。
- 恢复路径: 刷新或断线后由服务端会话恢复当前步骤与日志；执行失败可重试 / 跳过 / 中止；token 失效回终端看新地址；卸载可从摘要返回修改。
- 必需状态: empty（没有已装组件、没有可选组件）、loading（检测、字段校验、提交）、partial（部分检测不可用、部分步骤失败）、error（字段错误、后端错误、任务失败）、permission（token 无效/过期、非 root）、success、long-running（安装/卸载执行中、日志轮询）。

## Design

- existing：`design_delta: .scratch/install-webui/prototype/design-delta.md @ e9fd636`
- 卸载原型：`.scratch/install-webui/prototype/uninstall.html @ e9fd636`
- 安装基准：`packaging/webui/prototype/index.html @ d0368b176`（已采纳，不改）
- `approved by ftl on 2026-12-18 @ e9fd636`

## Test Plan

- Given 服务已启动且终端打印了带 token 的地址 / When 浏览器首次打开该地址 / Then 服务设置 HttpOnly 会话 cookie 并 303 重定向到不带 token 的首页。
- Given 一次性 token 已换取过会话 / When 再次用同一 token 打开 / Then 显示「链接无效或已过期」，不建立新会话。
- Given 没有会话 cookie / When 请求任意 API / Then 返回 401 且不泄露主机路径或日志。
- Given 一个安装任务正在执行 / When 另一个标签页请求开始新任务 / Then 返回 409，页面进入只读进度视图。
- Given 检测页 / When 点击重新检测 / Then 表格逐项更新，且不修改任何文件。
- Given ASR 不可安装 / When 进入选择页 / Then ASR 卡片置灰、复选框 disabled、显示原因，摘要中不出现 ASR。
- Given 参数页 / When 输入非法端口、被占用端口或相同网关/WS 端口后失焦 / Then 对应字段下方显示错误，`下一步` 禁用；修正后恢复。
- Given 参数页 / When 安装目录已存在或数据目录已有 `config.json` / Then 显示「复用/升级」提示而不是静默覆盖。
- Given 已选 TTS 且缺厂商镜像 / When 进入语音参数 / Then 显示准备提示，`下一步` 保持禁用。
- Given 摘要页 / When 修改过组件或参数后回来 / Then 摘要反映最新值，影响范围提示始终可见。
- Given 摘要页 / When 点击开始安装 / Then 后端以 argv 数组启动 `install-stack.sh`，Web 进程不拼接 shell 字符串。
- Given 执行页 / When 驱动事件依次到达 / Then 每步状态（等待/执行中/成功/跳过/失败）、耗时与总进度按事件更新，日志面板自动滚动。
- Given 某步失败 / When 选择重试 / Then 同一任务从该步继续；选择跳过 / Then 该步记为失败并继续后续步骤；选择中止 / Then 子进程被终止且任务结束。
- Given 某一步检测为已就绪 / When 执行流过该步 / Then 该步状态是 `already_ready` 而不是 `skipped`，结果页分别显示「已就绪跳过」与「失败后跳过」。
- Given 执行中刷新页面 / When 重新加载 / Then 从服务端恢复当前步骤、日志偏移与进度，不重复启动任务。
- Given 安装成功 / When 进入结果页 / Then 显示退出码、服务地址、三项扩展配置值（网关地址、TTS 地址、客户端标识）与转写 JSON；平台地址不显示。
- Given 结果页 / When 点击复制 / Then 文本进入剪贴板，且页面不使用外部脚本。
- Given 结果页 / When 点击下载报告 / Then 下载 `install-stack.sh` 生成的 Markdown 报告，内容与服务器文件一致。
- Given 卸载模式 / When 检测到 gateway、tts、stt、asr / Then 六屏切为「检测 → 清单 → 选项 → 确认 → 执行 → 结果」，清单默认全选，取消勾选表示保留。
- Given 卸载选项 / When 勾选删除数据目录 / Then 必须再勾选「我确认删除（不可恢复）」并显示路径，否则不能前进。
- Given 同名但不属于本栈的 PM2 应用 / When 执行卸载 / Then 该应用被拒绝并保留，结果计入失败项。
- Given 卸载请求 / When 客户端试图传入数据目录路径或非法删除目标 / Then 服务端忽略/拒绝该路径，删除目标只来自检测值，且 `/etc` 等受保护目录被拒绝。
- Given 安装或卸载结束且未加 `--keep-alive` / When 任务收尾 / Then 服务退出，页面显示「安装向导已关闭」。
- Given 静态资源 / When 扫描交付文件 / Then 没有 http(s) 外部引用、CDN、外部字体或图标库。
- Given 构造的日志或字段含 `<script>` / When 渲染到页面 / Then 作为文本转义显示，不执行。
- Given 请求 `/../../etc/passwd` 或编码变体 / When 访问静态资源 / Then 返回 404，不越出静态目录。
- Given `install-stack.sh` 以 TUI 模式运行 / When 驱动模式关闭 / Then 原有 whiptail/纯文本行为与输出不变（回归）。

## Out of Scope

- HTTPS、用户账号体系、多用户并发；只在可信内网使用。
- 下载模型、厂商镜像或系统包。
- 自动配置浏览器扩展（只展示需要填写的三项值）。
- 修改 GPU0 上的服务。
- 长期常驻服务、多个并发安装任务、多实例。
- 改变安装逻辑或 TUI 的交互；驱动模式是增量接口。
- 卸载非本栈应用，或执行全局 PM2 命令。
- 在结果页展示动环平台地址（Markdown 报告保留现有行）。
- 中文以外的界面语言。

## Further Notes

- 资料（工作区当前版本）：`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/webui/prototype/index.html`、`packaging/webui/prototype/README.zh-CN.md`、`packaging/docs/INSTALL-WIZARD.zh-CN.md`。交互稿与原型 README 在工作区有未提交修改，以当前工作区版本为准。
- 冲突处理：**原型优先**负责布局与视觉；交互稿负责原型没有画的行为（鉴权、恢复、卸载、校验提示）；TUI 文档负责与后端的一致性。原型把「路径与端口」和「语音选项」画在同一屏的两张卡里，WebUI 按原型六屏实现，不拆成七屏。
- 卸载模式原型未画：在 PROTOTYPE 阶段按同一设计语言补六屏并交 owner 签字，不自行发明新的视觉。
- 原型中 TTS 绑定默认显示 `0.0.0.0`、交互稿写 `127.0.0.1`：实际默认值一律来自环境检测 / `install-stack.sh`，前端不写死。
- 结果页只展示三项扩展配置值；原 README 的四项写法已按 2026-12-18 决定改为三项，平台地址由扩展自身选项页填写。
- 架构评审（2026-12-18）：结论见 `.scratch/install-webui/architecture.md`、`docs/adr/0001-install-stack-ndjson-driver.md`、`docs/adr/0002-installer-webui-auth-trust-boundary.md`（后两者 Proposed，待 owner 接受）；驱动接口采用「`--driver --action ...` + 同级 driver 文件」方案。
- 已实测参考环境：Kylin V11 (Swan25)，192.168.12.26，2 × MetaX N260，PM2 上存在多套其他应用。
- 同仓库已有 `.scratch/install-wizard`（TUI）spec，本 feature 不动它；WebUI 复用同一后端脚本。
- 工期粗估：交互稿约 5.5 人日，加驱动协议与卸载设计约 6.5–7.5 人日，拆票时再细化。

## Implementation Decisions

- **形态与依赖**：`start-installer-webui.sh` 是薄启动器；服务端只用 Python 3 标准库（`http.server` / `json` / `subprocess` / `secrets` 等）；前端原生 HTML/CSS/JS。交付物不含 npm、框架、CDN、外部字体或图标库。
- **模块边界**：安装器 WebUI 服务（Python 标准库，分 HTTP、鉴权、页面状态、任务四类职责）→ 驱动与编排（bash：`install-stack.sh` 入口 + 驱动 adapter）→ 既有安装脚本。前端只经 HTTP JSON 与服务通信。依赖单向无环：前端不知道驱动协议，服务端不知道安装规则，脚本不知道 HTTP/会话。服务端持有页面状态，前端只渲染。
- **视觉基准**：`packaging/webui/prototype/index.html` 是布局与视觉的唯一基准；设计语言见原型 README。安装模式严格六屏：检测 → 选择 → 参数（主程序 + 语音两张卡）→ 确认 → 执行 → 结果，右侧 sticky 摘要。断点 900px / 640px 沿用原型。
- **与 TUI 同源**：两个前端驱动同一个 `install-stack.sh`，检测、默认值、校验、安全规则只有一份实现；WebUI 不重写任何安装步骤。
- **驱动协议（唯一耦合面）**：`install-stack.sh --driver --action <detect|validate|install|uninstall>`，`--driver` 隐含非交互；协议实现放同级新文件 `install-stack-driver.sh`，仅在 `--driver` 下被 source，入口只多 flag、source 与装配。stdout 每行一个 JSON（首行 hello、末行 end；事件类型 `items` / `components` / `field` / `plan` / `step` / `log` / `result`，v1 冻结）；stdin 仅在 install/uninstall 运行中接收 `{"cmd":"retry|skip|abort"}` 行命令，使失败操作与 TUI 一致。步骤状态含 `pending / running / done / already_ready / failed / skipped / aborted`，区分「已就绪跳过」与「失败后跳过」。TUI 驱动模式关闭时输出完全不变。WebUI 后端只消费该协议，不解析人类日志。
- **服务与任务**：单进程、单任务；服务端保存每个模式的会话状态机（安装/卸载）与表单配置，配置只在内存、不落盘；任务日志写临时文件；页面刷新从服务端恢复。服务端启动驱动脚本的唯一注入点是 `INSTALL_STACK_BIN`（默认同级 `install-stack.sh`），测试据此换桩，不靠 PATH。
- **鉴权**：启动时生成一次性 token 并打印；用 `compare_digest` 比较并在锁内原子消费；换取会话后 `Set-Cookie: HttpOnly; SameSite=Strict; Path=/`（无 `Secure`，因为无 TLS；文档写明局域网嗅探风险）并重定向到无 token 地址；服务退出即会话失效。写接口要求 `application/json`，校验 `Origin` 等于 `http://<Host>:<port>`（或缺失）、`Host` 为本机 IP 字面量或 localhost（兼挡 DNS rebinding），拒绝 `Sec-Fetch-Site: cross-site`。默认绑定 `0.0.0.0:8090` 并在终端警告仅可信内网；不做 HTTPS 和账号体系。请求日志不记 query（token 在 URL）与 cookie。
- **生命周期**：任务结束、用户点「退出服务」或空闲 15 分钟后服务退出（`--keep-alive` 关闭后者）；退出后页面显示已关闭。
- **安装流程**：严格按原型六屏；参数屏同时含主程序卡与语音卡；摘要随勾选和字段实时更新；字段失焦校验；有错时不能前进。
- **卸载流程**：顶栏模式切换（沿用原型步骤条的胶囊样式），切换前确认重置未提交表单。六屏为：检测本栈已装组件（gateway / tts / stt / asr）→ 组件清单（默认全选，取消=保留）→ 选项（删除程序文件默认否；删除数据目录默认否，需二次确认并显示路径）→ 摘要（列出 PM2 应用、systemd 单元、容器、目录，注明不动其他 PM2）→ 执行 → 结果（已删除/保留/失败）。复用同一任务、锁、事件、日志、结果下载（mode=uninstall），不复用安装屏幕；脚本侧把卸载并入同一 `STEPS` 循环（`uninstall_<comp>` + 可选 `purge` 步），页面才能拿到逐项状态与「已删除/保留/失败」。同名非本栈 PM2 应用拒绝并保留，计入失败。**删除目标只来自检测值/默认值/本次安装会话，客户端只传组件枚举与布尔选项、不传路径**；`remove_dir` 的拒绝清单从 `/`、`$HOME`、空扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身。
- **结果页**：服务地址；恰好三项扩展配置值（网关地址、TTS 地址、客户端标识）；网关转写 JSON 片段；复制按钮用 Clipboard API 并对不可用时降级；Markdown 报告下载；完整日志查看。结果页不展示平台地址；Markdown 报告仍保留 `write_report` 现有的平台地址行，因为报告是 TUI/WebUI 共用产物且 TUI 规格要求包含它。
- **安全**：一律 argv 数组传参、不拼 shell；字段走允许列表（端口数字、路径不以 `-` 开头且不含换行/NUL、组件枚举）；静态文件用启动时建的表或 `realpath` + `commonpath`；下载接口不接受路径参数，只按角色取当前任务文件；日志、报告和字段按文本转义；响应头 `Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Content-Type-Options: nosniff`、`Content-Security-Policy: default-src 'self'`；界面和日志不出现 token。
- **错误与边界**：token 无效/过期、已有任务（只读）、服务已退出、后端失败（重试/跳过/中止）、断线重连、缺少 Python 3 时启动器明确报错。
- **兼容性**：Kylin V11 / Ubuntu x86_64，系统自带 `python3`；完全离线可运行。
- **架构命中**：required —— 需要把字段规则与组件规则从交互循环提成共用函数，并给脚本加机器接口与新模块边界；即使不改脚本也要在 Python 复制规则，退化更重。
  - ADR: `docs/adr/0001-install-stack-ndjson-driver.md`、`docs/adr/0002-installer-webui-auth-trust-boundary.md`（均 Accepted，2026-12-18）

## Testing Decisions

好的测试只验证外部行为：给定桩环境与 HTTP 请求或 NDJSON 命令，得到可观察的响应、事件、文件与退出码；不测试内部函数或页面实现细节。

**测试 seam（按高低排序，尽量少）：**

1. **WebUI HTTP API（主 seam）**：在临时目录、临时 HOME 和随机端口启动真实服务；`INSTALL_STACK_BIN` 指向桩驱动（服务按绝对路径启动，PATH 桩不生效；桩按参数输出预定 NDJSON 事件并按 stdin 命令响应），用 Python 标准库 HTTP 客户端驱动。断言：cookie/重定向/401、页面状态、任务锁、事件到 UI 状态、失败控制、卸载、报告下载、路径穿越与转义。
2. **`install-stack.sh` 驱动协议（次 seam）**：扩展现有 `packaging/tests/install-stack.test.sh` 黑盒 harness（桩 `pm2` / `docker` / `mx-smi` / `curl` / `ss` / `systemctl` 等），断言 NDJSON 事件序列与 `retry` / `skip` / `abort` 的处理；同时回归 TUI 模式输出不变。
3. **共享金样本**：`packaging/webui/tests/fixtures/protocol-v1.jsonl`，Python 编解码测试与 shell 驱动测试都读它；两种语言各写一份编解码，没有共同样本就会各自通过却互不兼容。
4. **前端纯函数**：把屏幕状态与渲染映射抽成无 DOM 的 ES module，用仓库已有的 `node --test` 跑；DOM 行为由浏览器手工/QA 验证。
5. **结构断言**：服务入口只做装配（行数上限，失败信息写清如何拆）；模块依赖单向；静态资源离线自包含。这算 lint，不算行为 seam。

**必须覆盖的场景**：见 `## Test Plan`（token 单次使用、未授权、任务锁、安装成功、失败重试/跳过/中止、刷新恢复、卸载保留与清理、卸载删除目标护栏、外部同名 PM2 拒绝、已就绪跳过 vs 失败跳过、字段校验、路径穿越、XSS 转义、服务退出、离线资源、TUI 回归）。

**Prior art**：`packaging/tests/install-stack.test.sh` 的黑盒桩 harness；仓库 `cli/*.test.ts` 的 `node --test` 用法。

**手工验收**：在 Kylin 主机用独立端口跑完整安装与卸载，确认不影响其他 PM2 应用，并对照原型逐屏检查视觉。

## 交接记录（2026-12-18）

- feature-slug: `install-webui`
- spec: `.scratch/install-webui/spec.md`
- 票：`.scratch/install-webui/issues/`（9 张，全部 `ready-for-agent`）
- 就绪（无阻塞）：01
- 依赖：02 ← 01；03 ← 02；04 ← 03；05 ← 02；06 ← 05；07 ← 03 + 06；08 ← 04 + 07；09 ← 07 + 08
- 建议 frontier：01 → 02 → 03 / 05 并行 → 04 / 06 → 07 → 08 → 09

## 交接记录（2026-12-21 · 11 真机复验遗留 P3）

- 来源：11 Kylin 8091 真机复验（PR #12），owner 在 item 100 裁定「拆新票修」。
- 票：12 `12-delivery-check-locale-count.md`、13 `13-driver-purge-step-detail.md`（均 P3，`ready-for-agent`）
- 就绪（无阻塞）：12、13 均可立即开工；12 不依赖 11 合并，13 依赖的 04 已 done。
- 契约正本与回执：`.scratch/install-webui/intake/20261221-1046-*.md` / `.ack`
