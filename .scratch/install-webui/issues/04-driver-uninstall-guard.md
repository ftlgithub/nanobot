# 04: 卸载步骤化与删除护栏：`--action uninstall`

**What to build:** 卸载走与安装相同的步骤引擎：`install-stack.sh --driver --action uninstall` 先给出检测到的本栈组件清单，再按用户选择逐项执行 `uninstall_<comp>` 和可选的 `purge` 步骤，输出与安装同 schema 的步骤事件和结果（已删除 / 保留 / 失败）。删除目标只来自检测结果、默认值或本次安装会话，客户端只能传组件枚举与布尔选项，不能传路径。`remove_dir` 的拒绝清单扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身。

**Blocked by:** 03

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-driver-uninstall-guard

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/7 head `3121d1509`（base `sync/v0.4.2`）

- [ ] `--action uninstall` 的组件清单事件来自实际检测（gateway / tts / stt / asr）；未安装的组件报 `already_ready`。
- [ ] 选中的组件逐项产生步骤事件；结果区分已删除、保留、失败；同名但不属于本栈的 PM2 应用被拒绝并保留，计入失败。
- [ ] `--keep`、`--purge`、`--purge-data` 语义与 TUI 一致；`purge` 是独立步骤，可单独看到状态。
- [ ] 客户端传路径参数时服务端不接受或忽略；删除目标只来自检测值 / 默认值 / 本次会话记录。
- [ ] `remove_dir` 拒绝 `/ /etc /usr /var /opt /root /home /tmp` 本身与 `$HOME`、空值；桩测试逐项覆盖。
- [ ] TUI 卸载路径的行为与文案不回归。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载页面（08）。
- 删除非本栈应用或执行全局 PM2 命令。

## 交接

- 阶段：review → qa
- 结论：APPROVE（建议）→ review-approved；review `6424784111` @`3121d1509`（REST COMMENTED，正文含结论）
- head：`3121d1509`（PR #7，base `sync/v0.4.2`）
- 独立验证：隔离 worktree 全量 `bash packaging/tests/install-stack.test.sh` → PASS=182 FAIL=0（exit 0）；brief PR OPEN/MERGEABLE/CLEAN、0 未解决线程、无 CI checks（merge-butler head 复测）
- 验收：6/6 逐条核对通过；无 Blocker / 无 Should-fix；2 条 Nit 不阻塞（--components 帮助枚举仍写安装枚举、remove_dir 未归一化 `..`）
- 落点：3 文件全在票面模块内，无票面文件、无 scope creep
- 风险：未在真机 Kylin/GPU/docker 验证；TUI pty/whiptail 卸载路径未自动化
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/7 / spec `.scratch/install-webui/spec.md`

## Review Digest
- 改动面：packaging/install-stack.sh（+90−19，uninstall 装配/解析/删除护栏）、install-stack-driver.sh（+81−2，uninstall action 协议）、tests/install-stack.test.sh（+158）；3 文件
- 风险点：删除目标信任边界（客户端路径忽略/回填）、remove_dir 拒绝清单、同名非本栈 PM2 拒绝、purge 独立步骤
- 建议先测：driver uninstall 实机逐项删除/保留（gateway/tts/stt/asr），--purge/--purge-data 组合，foreign 同名 PM2 场景
- 已知未覆盖：真机 Kylin/GPU/docker 未验证；TUI 卸载交互未自动化；remove_dir 的 `..` 段未归一化（Nit）
- QA 建议：full（非测试 2 文件 +171 行 ≫ T0）

## Worker Report

status: done
branch: feat/04-driver-uninstall-guard @ 3121d1509 (pushed to origin)
mr: https://github.com/ftlgithub/nanobot/pull/7
tests: bash packaging/tests/install-stack.test.sh -> PASS=182 FAIL=0 (full suite, exit 0; 55 new assertions)
acceptance: driver --action uninstall emits detected gateway/tts/stt/asr components (uninstalled reason/state already_ready), per-step uninstall_<comp> + independent purge step events, result kept/failed with done/kept/failed distinctions; foreign same-name PM2 app refused & kept as failure; --keep/--purge/--purge-data match TUI and purge-data alone stays no-op without --purge; client path/port argv ignored for driver uninstall (defaults/env targets only); remove_dir rejects / /etc /usr /var /opt /root /home /tmp themselves, $HOME, empty (plus trailing slash/dot), covered by per-path stub tests; TUI uninstall copy/behavior regression assertions pass
risks: not verified on real Kylin host/GPU/docker; TUI interactive (pty/whiptail) uninstall path not automated; driver uninstall --components selection is gateway/tts/stt/asr (rejects main/extras); purge_files now propagates remove_dir refusal as failure (intentional safety change; TUI still preserves existing copy)
questions: 无
poteto: poteto-mode, feature playbook, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a（票面 Design 为 n/a；无视觉设计项）
