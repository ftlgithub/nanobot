# 01: 规则提取：检测项 / 字段校验 / 步骤事件

**What to build:** 现有 TUI 安装向导的行为完全不变，但脚本内部的检测数据、字段校验规则和步骤事件变成三份可复用函数：`detect_items`（检测项模型，`env_report` 改为它的文本渲染器）、`check_field`（路径/端口/语音/组件等字段规则，交互循环改为调用它）、`ui_step`（步骤事件，text/whiptail 下为空实现）。后续驱动模式与 TUI 共用同一份规则，不复制。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/2 head `8e927d2`（base `sync/v0.4.2`）

- [x] `detect_items` 产出检测项模型，`env_report` 只渲染该模型；相同桩环境下文本输出与改动前一致。
- [x] `check_field` 覆盖 `prefix`、`data_dir`、`gw_port`、`ws_port`、`tts_dir`、`tts_port`、`tts_host`、`asr_dir`、`asr_model_dir`、`asr_gpu`、`asr_port`、`resident_mode`、`lan_mode`、`components`，并在失败时给出原因；`prompt_path`、`prompt_port`、`screen_voice` 改调它。
- [x] `ui_step` 在 text / whiptail 下为空操作，`run_steps` 在步骤状态迁移处调用它。
- [x] `packaging/tests/install-stack.test.sh` 全绿，TUI 模式的输出、退出码与交互无回归。
- [x] 不新增依赖，不改任何用户可见文案。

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

- 阶段：merge → done
- 结论：**PASS_WITH_RISK (full) 5/5**，无 P0/P1/P2 缺陷；P3 遗留见 `## QA Evidence`
- head：`8e927d2`（`git ls-remote` 复核 `refs/pull/2/head`，与票面一致）
- 门禁：`bash packaging/tests/install-stack.test.sh` PASS=55 FAIL=0；base↔head 文本输出差分逐字节一致
- 给 merge-butler：代码面可合；whiptail 交互屏未 pty 实测（本机无 whiptail）
- 证据：`~/.orca/bots/qa-butler/evidence/qa-b01-8e927d2/`（SUMMARY.md）
- 链接：PR #2 https://github.com/ftlgithub/nanobot/pull/2 / spec `.scratch/install-webui/spec.md`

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

## QA Evidence

- run 1797569638 · head 8e927d27e · 2026-12-18 13:20 CST
- **结论：** PASS_WITH_RISK
- **范围：** full
- 隔离环境：head `~/.qa-b01-8e927d2`、base merge-base `999b51d3f` `~/.qa-b01-base`；head 经 `git ls-remote` 复核

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | detect_items 模型；env_report 只渲染；文本与旧版一致 | ✅ | `env-diff.log` 7 场景逐字节同 rc；`detect-items-probe.log` 13/13；反证 A1 1 红 / A2 3 红 |
| 2 | check_field 14 字段+原因；prompt_path/prompt_port/screen_voice 改调 | ✅ | `check-field-probe.log` 54/54；`field-diff.log` 8 场景 base=head；`prompt-retry-probe.log` 6/6；反证 B 1 红 |
| 3 | ui_step text/whiptail 空操作；run_steps 迁移处调用 | ✅ | `ui-step-probe.log` 7/7（ready/done、failed/skipped、retry、aborted） |
| 4 | install-stack.test.sh 全绿；TUI 输出/退出码/交互无回归 | ✅ | `head-install-stack.test.log` PASS=55 FAIL=0；检测 7 + 字段 8 场景 base↔head 逐字节一致 |
| 5 | 不新增依赖，不改用户可见文案 | ✅ | 新增行仅复用既有 cut/grep/sed/tr；全部差分输出一致 |

- 原始文件：`~/.orca/bots/qa-butler/evidence/qa-b01-8e927d2/`（SUMMARY.md、pr2.diff、head-install-stack.test.log、env-diff.*、detect-items-probe.*、check-field-probe.*、field-diff.*、ui-step-probe.*、prompt-retry-probe.*、counterproof.*）
- **遗留风险：**
  1. whiptail 交互屏未 pty 实测（本机未安装 whiptail）
  2. `check_field` 的 `tts_host`/`resident_mode`/`lan_mode`/`components` 目前只在未来驱动模式可达；TUI 只走路径/端口字段，已直接调用函数验证
  3. dev 套件对 `ui_step` 零覆盖（反证 C：删 done 事件 0 红），驱动适配器落地时建议补断言
  4. `gh` 未登录：PR #2 thread/CI 未独立核；head 已用 `git ls-remote` 复核
  5. `[a-z]` 字符范围受 locale 影响（components 规则），既有 `validate_args` 同样如此，非本 PR 引入

## Outcome

MR #2 merged by merge-butler at 4986a74c; tests: bash packaging/tests/install-stack.test.sh PASS=55 FAIL=0 (head 8e927d27e + main 复验 4986a74c)
