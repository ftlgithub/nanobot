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

**MR:**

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
