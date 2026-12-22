# 03: TUI 模型配置屏（URL / 可选 API Key / 获取列表 / 改选与回退）

**What to build:** 在 TUI 交互式安装向导中（仅选主程序时）于语音屏之后增加模型配置屏：进入时调用共享模块检测已有配置并提示来源与已填 URL/模型；`ui_inputbox` 输入/修改模型服务 URL（允许留空）；新增 `ui_passwordbox`（whiptail `--passwordbox`，纯文本回退 `read -rs` 不回显）可选输入 API Key（留空保留已有 key，提示不回显、不落日志）；「获取模型列表」调用共享模块拉取，用 `ui_menu` 列出模型（已有默认模型排首并标注、否则首个默认选中；含「手动输入模型名」「暂不配置」）；拉取失败/空列表先 `ui_msgbox` 显示中文错误，再给「重试 / 手动输入模型名（非必填）/ 暂不配置」菜单；无 python3 时提示并跳过模型配置不阻塞安装。选好的 URL/模型/API Key（key 走环境变量）带入 `prepare_install` 与安装步骤；`summary_text`/`build_plan` 显示模型（provider/model 或「未配置模型」）；`--yes`/无 TTY 下按 flags/env → 已有配置默认 → 未配置的顺序处理，不交互。

**Blocked by:** 02

**Surface:** mixed

**Design:** `.scratch/install-model-config/prototype/design-delta.md @ aebd80511`

**模块:** `packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-tui-model-screen

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 选中主程序时，TUI 流程在语音屏之后出现模型配置屏；未选主程序不出现，既有屏幕顺序与文案不回归。
- [ ] URL 可输入/修改并预填检测到的已有 URL；已有配置时提示来源与已有默认模型；空输入允许继续（暂不配置）。
- [ ] 可选 API Key 输入不回显（whiptail `--passwordbox` / 纯文本 `read -rs`）；留空保留已有 provider 的 `apiKey`；key 不出现在终端回显、日志、摘要、报告与子进程 argv。
- [ ] 「获取模型列表」成功时菜单列出模型并默认选中已有默认模型（在列表）否则首个，可改选；失败/空列表显示中文错误并可选重试、手填模型名（非必填）或暂不配置，不阻塞安装。
- [ ] 无 `python3` 时明确提示并跳过模型配置，安装继续完成。
- [ ] `--yes`/无 TTY 非交互路径按显式参数/环境变量 → 已有配置默认 → 未配置处理，不读取 TTY；摘要/计划文案体现模型或「未配置模型」。
- [ ] `packaging/tests/install-stack.test.sh` 增加 TUI/非交互模型屏黑盒用例（桩 `whiptail`/管道输入/临时 HOME 与配置），既有 TUI 与驱动测试全绿，无新依赖。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 共享模块本身的检测/拉取/写入逻辑（01）与安装 `model` 步骤（02，本票只接入交互与参数）。
- WebUI 卡片与 HTTP API（04、05）。
- 文档与交付包刷新（06）。

## 风险

- 纯文本回退下密码输入若用普通 `read` 会回显并留在终端：必须 `read -rs` 且兼容非 TTY 路径。
- 新屏只在主程序路径出现；避免影响仅安装 TTS/ASR 的场景与既有 `--yes` 输出格式。
- whiptail 交互在无 whiptail 的测试机只能靠桩验证，需在测试中同时覆盖 text 回退与桩 whiptail 调用参数。

## 交接

（由接手 Bot 填写）
