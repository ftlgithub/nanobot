# 01: 规则提取：检测项 / 字段校验 / 步骤事件

**What to build:** 现有 TUI 安装向导的行为完全不变，但脚本内部的检测数据、字段校验规则和步骤事件变成三份可复用函数：`detect_items`（检测项模型，`env_report` 改为它的文本渲染器）、`check_field`（路径/端口/语音/组件等字段规则，交互循环改为调用它）、`ui_step`（步骤事件，text/whiptail 下为空实现）。后续驱动模式与 TUI 共用同一份规则，不复制。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `detect_items` 产出检测项模型，`env_report` 只渲染该模型；相同桩环境下文本输出与改动前一致。
- [ ] `check_field` 覆盖 `prefix`、`data_dir`、`gw_port`、`ws_port`、`tts_dir`、`tts_port`、`tts_host`、`asr_dir`、`asr_model_dir`、`asr_gpu`、`asr_port`、`resident_mode`、`lan_mode`、`components`，并在失败时给出原因；`prompt_path`、`prompt_port`、`screen_voice` 改调它。
- [ ] `ui_step` 在 text / whiptail 下为空操作，`run_steps` 在步骤状态迁移处调用它。
- [ ] `packaging/tests/install-stack.test.sh` 全绿，TUI 模式的输出、退出码与交互无回归。
- [ ] 不新增依赖，不改任何用户可见文案。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 驱动协议本身（02 起）。
- 任何 WebUI 代码或新依赖。
