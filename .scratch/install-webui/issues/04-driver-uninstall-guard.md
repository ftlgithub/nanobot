# 04: 卸载步骤化与删除护栏：`--action uninstall`

**What to build:** 卸载走与安装相同的步骤引擎：`install-stack.sh --driver --action uninstall` 先给出检测到的本栈组件清单，再按用户选择逐项执行 `uninstall_<comp>` 和可选的 `purge` 步骤，输出与安装同 schema 的步骤事件和结果（已删除 / 保留 / 失败）。删除目标只来自检测结果、默认值或本次安装会话，客户端只能传组件枚举与布尔选项，不能传路径。`remove_dir` 的拒绝清单扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身。

**Blocked by:** 03

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-driver-uninstall-guard

> 🟡
**Status:** in-progress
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

- 阶段：dev → in-review
- 结论：**完成**，worker 自检票面 6 条验收全覆盖
- head：`3121d1509`（PR #7，base `sync/v0.4.2`）
- 测试：`bash packaging/tests/install-stack.test.sh` → PASS=182 FAIL=0
- 门禁：report-check.sh rc=0；PR #7 review threads 0 未解决（GraphQL `reviewThreads.nodes=[]`）
- 风险：未在真机 Kylin/GPU/docker 验证；TUI 交互路径未自动化
- 链接：https://github.com/ftlgithub/nanobot/pull/7 / spec `.scratch/install-webui/spec.md`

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
