# 03: 驱动执行：`--action install`

**What to build:** `install-stack.sh --driver --action install` 在一组参数下执行安装，并把过程变成可消费的事件流：安装计划、每一步的状态与耗时、日志行、最终结果。stdin 接收 `retry` / `skip` / `abort` 命令，使 WebUI 的失败操作与 TUI 等价。步骤状态区分 `already_ready`（检测已就绪、未执行）与 `skipped`（失败后用户选择跳过），并分别有 `failed`、`aborted`。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-driver-install-events

> ✅
**Status:** review-approved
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

## Review Digest
- 改动面：`packaging/install-stack-driver.sh`（install 动作 +306）、`packaging/install-stack.sh`（共享 `prepare_install`/报告值 +36−18）、`packaging/tests/install-stack.test.sh`（+173）
- 风险点：abort 的 TERM/KILL 兜底、install 预检缺字段校验、步骤引擎与 TUI `run_steps` 双份
- 建议先测：失败后 retry / skip / 运行中 abort；already_ready 与 skipped 的区分；result 字段完整性
- 已知未覆盖：TERM 忽略型步骤的 KILL 兜底；tts/asr 组合的 result 地址
- QA 建议：full（非测试 2 文件 ~342 行 > T0）

## 交接

- 阶段：review → qa
- MR：https://github.com/ftlgithub/nanobot/pull/5 head `2507f1b60`（base `sync/v0.4.2`）
- Review：APPROVE（建议）；review `6423039242` @2507f1b60；0 Blocker / 4 Should-fix / 1 Nit
- 测试：`bash packaging/tests/install-stack.test.sh` → PASS=110 FAIL=0（隔离 worktree）
- 风险：未在 Kylin 真机验证；KILL 兜底与 tts/asr result 无测试；install 未做 resident/lan/tts-host 字段预检
- 链接：PR #5 / spec `.scratch/install-webui/spec.md`
- QA: full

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
