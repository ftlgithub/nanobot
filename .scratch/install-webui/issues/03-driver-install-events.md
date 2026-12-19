# 03: 驱动执行：`--action install`

**What to build:** `install-stack.sh --driver --action install` 在一组参数下执行安装，并把过程变成可消费的事件流：安装计划、每一步的状态与耗时、日志行、最终结果。stdin 接收 `retry` / `skip` / `abort` 命令，使 WebUI 的失败操作与 TUI 等价。步骤状态区分 `already_ready`（检测已就绪、未执行）与 `skipped`（失败后用户选择跳过），并分别有 `failed`、`aborted`。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-driver-install-events

> 🔴
**Status:** changes-requested
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/5 head `2507f1b60`（base `sync/v0.4.2`）

- [x] 事件顺序为 `hello` → `plan` → 若干 `step` / `log` → `result` → `end`，每行合法 JSON。
- [x] 检测已就绪的步骤报 `already_ready` 且不执行；失败步骤报 `failed` 并等待 stdin 命令。
- [x] `retry` 只重跑当前失败步；`skip` 把该步记为 `skipped` 并继续；`abort` 终止当前步（TERM 后 KILL）并以失败结束。
- [x] `result` 含退出码、报告路径、日志路径、服务地址、恰好三项扩展配置值（网关地址、TTS 地址、客户端标识）与转写 JSON 片段。
- [x] 桩测试断言：不出现越界 PM2 命令，TUI 模式输出不变，无定时器、无新依赖。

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

- 阶段：qa → merge
- MR：https://github.com/ftlgithub/nanobot/pull/5 head `2507f1b60`（base `sync/v0.4.2`）
- QA：PASS_WITH_RISK（full）5/5 → ready-to-merge
- 测试：head `install-stack.test.sh` PASS=110 FAIL=0（base 79/0）；独立探针 41/41
- 风险：P3×6（`--help` 文本、预检失败无 plan/result、步间 abort 标记、tts/asr 地址未覆盖、gh 未登录、未上 Kylin 真机）
- 链接：`## QA Evidence` / PR #5 / spec `.scratch/install-webui/spec.md`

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

## QA Evidence

- run 1797677272 · head 2507f1b60d · 2026-12-19 19:13 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（非测试 2 文件 ~342 行 > T0；Review Digest 建议 full）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | `hello → plan → step/log → result → end`，每行合法 JSON | ✅ | 独立 NDJSON 校验器：happy / retry / skip 全过（probe.log P1/P3/P4） |
| 2 | `already_ready` 不执行；`failed` 等待 stdin | ✅ | 重跑 `install.sh` 调用数不增；failed 后 2s 仍阻塞且无后续步（P2/P3） |
| 3 | `retry` 只重跑当前步；`skip` 继续；`abort` TERM→KILL | ✅ | main running×2 / config×1；skip 后 config done；TERM 忽略型步骤 ≤15s 被清（P3–P7；反证 cpA/cpC） |
| 4 | `result` 含退出码/报告/日志/服务地址/恰三项扩展值/转写 JSON | ✅ | result 逐字段解析；extension_values 恰 3 键；transcript 可解析（P8） |
| 5 | 桩测试：无越界 PM2、TUI 不变、无定时器、无新依赖 | ✅ | PM2 无变更命令；`--version`/`--check`/`--yes` 输出与 base 一致；driver 无 sleep/read -t；仅新增 mkfifo（P1/P9/P10） |

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw03-2507f1b60/`（probe.log 41/41、qa-iw03-probe.sh、cpA–C.log、head-suite.log 110/0、base-suite.log 79/0、pr5.diff、tui-yes.diff 空）

**遗留风险：**
- P3 `--help` 新增 `--action install` 说明（唯一 TUI 可见 diff；其余输出逐字节一致）。
- P3 预检失败只发 `hello → end`（无 plan/result；dev 测试已固化该口径）。
- P3 abort 落在两步之间时，未启动的下一步也会被标 `aborted`（不影响终止与 rc）。
- P3 tts/asr 组合的 result 地址、共享金样本 `protocol-v1.jsonl` 的 install 事件未覆盖。
- P3 gh 未登录：PR #5 未解决 thread 数未独立核（head 经 ls-remote 仍 `2507f1b60`）。
- P3 未在 Kylin 真机/GPU/docker 验证。

## Rework Log

- 2026-12-19 返工 worker（dispatch `ctx_4c1da7d9c080`）连续两次 `ECONNRESET`（模型 API 连接被重置），未回报即中断；nudge 续跑一次仍失败，worker 已 `worker-stop`。worktree `03-driver-install-events` 留有未提交改动（测试 `PASS=108 FAIL=2`：`report marks failed`、注释含 timeout 触发 `no polling timer`）。票回到 `changes-requested`，下一轮续跑。
