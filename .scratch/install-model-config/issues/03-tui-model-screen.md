# 03: TUI 模型配置屏（URL / 可选 API Key / 获取列表 / 改选与回退）

**What to build:** 在 TUI 交互式安装向导中（仅选主程序时）于语音屏之后增加模型配置屏：进入时调用共享模块检测已有配置并提示来源与已填 URL/模型；`ui_inputbox` 输入/修改模型服务 URL（允许留空）；新增 `ui_passwordbox`（whiptail `--passwordbox`，纯文本回退 `read -rs` 不回显）可选输入 API Key（留空保留已有 key，提示不回显、不落日志）；「获取模型列表」调用共享模块拉取，用 `ui_menu` 列出模型（已有默认模型排首并标注、否则首个默认选中；含「手动输入模型名」「暂不配置」）；拉取失败/空列表先 `ui_msgbox` 显示中文错误，再给「重试 / 手动输入模型名（非必填）/ 暂不配置」菜单；无 python3 时提示并跳过模型配置不阻塞安装。选好的 URL/模型/API Key（key 走环境变量）带入 `prepare_install` 与安装步骤；`summary_text`/`build_plan` 显示模型（provider/model 或「未配置模型」）；`--yes`/无 TTY 下按 flags/env → 已有配置默认 → 未配置的顺序处理，不交互。

**Blocked by:** 02

**Surface:** mixed

**Design:** `.scratch/install-model-config/prototype/design-delta.md @ aebd80511`

**模块:** `packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-tui-model-screen

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/23 head `8c15be295`（base `sync/v0.4.2`）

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

- 阶段：review → qa（review 建议 APPROVE；本票未 merge）
- 结论：PR #23 head `8c15be295` 首评 **APPROVE（建议）**，7/7 验收逐条核对通过，无 Blocker；REST review `6454097899` COMMENTED、0 未解决线程、无 CI
- 证据：隔离 worktree 复测 `bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0；反证 ×3 均承重（去 `build_steps` 双非空→恰 2 红、去 `screen_model || return 1`→14 红、`read -rs` 去 `-s`→结构断言恰 1 红，恢复复绿）；`bash -n` / `git diff --check` 干净
- 结构偏差（已裁定）：`install-stack.sh` 1999 ≤ 2000 行，模型屏在 sourced 文件 `packaging/install-stack-model-ui.sh`（spec:95 允许「移入独立文件」，缺失时降级提示）；ticket 06 已补交付清单要求（commit `332c72ff5`）
- 风险点：whiptail 交互仅以桩验证（text 回退与桩 argv 均覆盖）；新配置 provider 名由共享模块写入时才确定，摘要对新配置显示 model+URL；TUI 不读取已有 apiKey，鉴权服务拉取需用户输入 key，留空保留已有 key
- 建议先测：text/桩 whiptail 下的 URL 预填与改选、密码不回显与留空保留已有 key、HTTP 500/空列表重试与手填/跳过、无 python3 跳过、非 TTY/`--yes` 优先级；真机 TTY 不回显与交付包含 `install-stack-model-ui.sh` 一并核对；真实模型服务端到端归 07
- 链接：https://github.com/ftlgithub/nanobot/pull/23 / spec `.scratch/install-model-config/spec.md`
- QA: full

## Review Digest
- 改动面：install-stack.sh +22/−18、install-stack-model-ui.sh +122、install-stack.test.sh +226/−2（3 文件 +370/−20）
- 风险点：API Key 不回显/不入日志与 argv、TUI 失败回退与非 TTY 门控、sourced 模块在交付包中的存在性
- 建议先测：桩 whiptail `--passwordbox` + text `read -rs`；已有配置 URL/默认模型预填；500/空列表→重试/手填/暂不配置；无 python3 与 `--yes`/无 TTY 非交互
- 已知未覆盖：真机 TTY 密码不回显（当前为结构断言 + 桩用例）；交付包含 `install-stack-model-ui.sh`（归 06）
- 不阻塞项：`model_fetch` 用 `eval` 承接 shlex.quote 后的赋值；`default_model` 在 URL 输入前固定导致改 URL 后旧默认模型仍标「已有默认」
- QA 建议：full（非测试 2 文件 162 行 > T0，涉及 TUI 交互、密码输入、非 TTY 与交付 sourced 文件）

## Worker Report

status: done（实现与全量测试完成，PR 待评审）
branch: feat/03-tui-model-screen @ 8c15be295
mr: https://github.com/ftlgithub/nanobot/pull/23（base sync/v0.4.2）
tests: bash packaging/tests/install-stack.test.sh -> PASS=344 FAIL=0（提交后连续两次全量通过；新增 TUI/非交互模型相关断言 40 项）
acceptance: 主程序语音屏后出现模型屏（仅 main；TTS-only 用例验证不出现）；检测已有配置并提示来源、预填 URL/默认模型；URL 可改、空 URL 暂不配置；API Key 走 --passwordbox / read -rs，output/log/report/whiptail argv 无明文，留空保留已有 key；fetch 成功菜单已有默认为首并标注、可改选/手填/暂不配置；HTTP 500 与空列表中文错误 + 重试/手填/跳过且不阻塞；无 python3 提示并跳过；--yes/无 TTY 按 flags/env→已有配置→未配置且不读 TTY；summary/plan 显示模型或 provider/model；build_steps 仅 URL 与模型双非空才进 model 步
risks: 1) 02 已 1995/2000 行，本屏放在同目录 sourced 模块 install-stack-model-ui.sh（install-stack.sh 1999 行，缺失时降级提示）；06 票必须把该文件加入 build-delivery.sh 的 required_files/复制清单，否则交付包没有 TUI 模型屏。2) 新配置的 provider 名写入时才由共享模块确定，摘要对新配置显示 model+URL（已有配置显示 provider/model）。3) TUI 不读取已有 apiKey（detect 只返回 has_api_key），鉴权服务的列表拉取需用户输入 key，留空仍保留配置里的 key。4) whiptail 交互仅以桩验证。
questions: 无（请评审确认 sourced 模块方案；若要求全部塞回 install-stack.sh，需要在 ≤2000 行上限内另做取舍）
tdd: 入口 bash packaging/tests/install-stack.test.sh；先加用例跑出 22 FAIL（缺 screen_model/ui_passwordbox、仅 URL 仍进 model 步导致失败、text 菜单把渲染写 stdout 污染 $(...) 返回值、whiptail 缺失断言冲突）；实现 sourced 模型屏 + ui_can_read/非 TTY 门控 + build_steps 双非空 + 菜单渲染改 stderr 后 PASS=344 FAIL=0，提交后连续两次全量通过。
design-delta: 已有配置提示（文本）/URL ui_inputbox/API Key ui_passwordbox/模型 ui_menu（已有默认首+标注、手填、暂不配置）/失败中文 msgbox+重试菜单/摘要计划模型行/0 新 token、0 新依赖 均通过；偏差：屏幕实现放在 sourced 独立文件（票面模块只列 install-stack.sh，但 spec 与 02 QA 明确允许超 2000 行时移入独立文件）；未覆盖：WebUI 卡片（04/05）、交付包刷新（06）。
