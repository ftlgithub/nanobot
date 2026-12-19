# 03: 驱动执行：`--action install`

**What to build:** `install-stack.sh --driver --action install` 在一组参数下执行安装，并把过程变成可消费的事件流：安装计划、每一步的状态与耗时、日志行、最终结果。stdin 接收 `retry` / `skip` / `abort` 命令，使 WebUI 的失败操作与 TUI 等价。步骤状态区分 `already_ready`（检测已就绪、未执行）与 `skipped`（失败后用户选择跳过），并分别有 `failed`、`aborted`。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-driver-install-events

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/5 head `2507f1b60`（base `sync/v0.4.2`）

- [ ] 事件顺序为 `hello` → `plan` → 若干 `step` / `log` → `result` → `end`，每行合法 JSON。
- [ ] 检测已就绪的步骤报 `already_ready` 且不执行；失败步骤报 `failed` 并等待 stdin 命令。
- [ ] `retry` 只重跑当前失败步；`skip` 把该步记为 `skipped` 并继续；`abort` 终止当前步（TERM 后 KILL）并以失败结束。
- [ ] `result` 含退出码、报告路径、日志路径、服务地址、恰好三项扩展配置值（网关地址、TTS 地址、客户端标识）与转写 JSON 片段。
- [ ] 桩测试断言：不出现越界 PM2 命令，TUI 模式输出不变，无定时器、无新依赖。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载（04）。
- WebUI 页面与 HTTP 服务（05 起）。

## 交接

- 阶段：dev → in-review（MR 已开，待 Review）
- MR：https://github.com/ftlgithub/nanobot/pull/5 head `2507f1b60`（base `sync/v0.4.2`）
- 测试：`bash packaging/tests/install-stack.test.sh` → PASS=110 FAIL=0（macOS bash 3.2 桩环境；无 GPU/docker/网络）
- 风险：未在 Kylin 真机验证（手工验收待做）；abort 的 KILL 兜底假设进程组在 TERM 后可被回收
- 链接：PR #5 / spec `.scratch/install-webui/spec.md`
- 备注：worker 两轮未发 `worker_done`；九行回报取自 worker 消息 `msg_fbecb926b9fe`，dispatch `ctx_efc0b6fc7bb5` 已由 dev 停掉（`state=stopped`），task 已置 completed。

## Worker Report

status: done
branch: feat/03-driver-install-events
mr: https://github.com/ftlgithub/nanobot/pull/5
tests: bash packaging/tests/install-stack.test.sh → PASS=110 FAIL=0（macOS bash 3.2 桩环境；无 GPU/docker/网络）
acceptance: 全部通过并逐项有桩测试：hello→plan→step/log→result→end 且每行合法 JSON；already_ready 检测后不执行；failed 等待 stdin；retry 只重跑当前步；skip 记 skipped 并继续后续步；abort 对运行中步骤 TERM 后 KILL 并以失败结束；result 含退出码/报告/日志路径/服务地址/恰好三项扩展值/转写 JSON；无越界 PM2 命令；TUI 输出不变；驱动无定时器、无新依赖
risks: 未在 Kylin 真机验证（手工验收待做）；04 卸载与 05+ WebUI 尚未消费该协议；abort 的 KILL 兜底假设进程组在 TERM 后可被回收
questions: 无
poteto: poteto-mode, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a
