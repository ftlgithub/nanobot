# 01: 规则提取：检测项 / 字段校验 / 步骤事件

**What to build:** 现有 TUI 安装向导的行为完全不变，但脚本内部的检测数据、字段校验规则和步骤事件变成三份可复用函数：`detect_items`（检测项模型，`env_report` 改为它的文本渲染器）、`check_field`（路径/端口/语音/组件等字段规则，交互循环改为调用它）、`ui_step`（步骤事件，text/whiptail 下为空实现）。后续驱动模式与 TUI 共用同一份规则，不复制。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/2 head `8e927d2`（base `sync/v0.4.2`）

- [ ] `detect_items` 产出检测项模型，`env_report` 只渲染该模型；相同桩环境下文本输出与改动前一致。
- [ ] `check_field` 覆盖 `prefix`、`data_dir`、`gw_port`、`ws_port`、`tts_dir`、`tts_port`、`tts_host`、`asr_dir`、`asr_model_dir`、`asr_gpu`、`asr_port`、`resident_mode`、`lan_mode`、`components`，并在失败时给出原因；`prompt_path`、`prompt_port`、`screen_voice` 改调它。
- [ ] `ui_step` 在 text / whiptail 下为空操作，`run_steps` 在步骤状态迁移处调用它。
- [ ] `packaging/tests/install-stack.test.sh` 全绿，TUI 模式的输出、退出码与交互无回归。
- [ ] 不新增依赖，不改任何用户可见文案。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 驱动协议本身（02 起）。
- 任何 WebUI 代码或新依赖。

## Review Digest
- 改动面：packaging/install-stack.sh（detect_items/check_field/ui_step 提取，prompt_path/prompt_port/screen_voice/run_steps 改调）、packaging/tests/install-stack.test.sh（+20 断言）；2 文件 +222 −60
- 风险点：检测文本渲染等价性、字段规则与 validate_args 同口径、ui_step 事件终态
- 建议先测：`--check` 文本输出与旧版一致（已差分 3 场景逐字节相同）；交互模式非法输入可重试、非交互下退出 1
- 已知未覆盖：whiptail 交互未 pty 实测；check_field 14 字段中 9 个无失败路径用例
- QA 建议：full（非测试文件 239 行 > T0 的 30 行）

## 交接

- 阶段：review → qa
- 结论：APPROVE（建议），无 Blocker。head `8e927d2`；`bash packaging/tests/install-stack.test.sh` PASS=55 FAIL=0；`--check` 文本输出 base↔head 三场景逐字节一致；3 条非阻塞观察见 PR review（ui_step 终态语义、env_report 自检测、check_field 用例覆盖）。
- PR #2 head `8e927d2`（OPEN/MERGEABLE/CLEAN，base `sync/v0.4.2`）；review 已发（COMMENTED，无 inline、无未 resolve 线程）；分支相对 base 仅 1 提交、2 文件。
- 风险：whiptail 交互屏未 pty 实测（worker 记录）；`validate_args` 保留独立 CLI 校验。
- QA: full

## Worker Report

（2026-12-18 由 git 历史 `0ceffd748` 的交接补回，原文九行）
status: done
branch: feat/01-extract-shared-rules
mr: https://github.com/ftlgithub/nanobot/pull/2
tests: bash packaging/tests/install-stack.test.sh -> PASS=55 FAIL=0 (baseline 35, +20 new assertions)
acceptance: all met - detect_items fills the item model and env_report is only its text renderer; check_field covers all 14 fields and prompt_path/prompt_port/screen_voice call it; ui_step is a no-op for text/whiptail and run_steps emits every transition
risks: validate_args keeps separate CLI checks on purpose (exit 2 contract, no port-occupancy check); interactive whiptail screens ride unchanged code paths, not a pty run
questions: none
poteto: poteto-mode, deslop, refactoring, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units
design-delta: n/a (ticket Design is n/a)
