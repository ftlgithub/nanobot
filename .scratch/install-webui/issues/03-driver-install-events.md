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

**MR:** https://github.com/ftlgithub/nanobot/pull/5 head `4d1832e7d`（base `sync/v0.4.2`）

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
- 改动面：`packaging/install-stack-driver.sh`、`packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`（PR #5 3 文件 +580−58；本轮 head `4d1832e7d` 对前轮 `2507f1b60` 为共享 `run_steps` 重构 +154−127）
- 风险点：KILL 兜底无用例（反证禁用 KILL→0 红）、install 模式 bad enum 预检无用例（反证删校验行→0 红）
- 建议先测：`driver install --resident bad --lan maybe` 预检；`trap '' TERM` 桩步骤的 KILL 兜底；报告 STATUS 的 skipped/already_ready 词汇
- 已知未覆盖：TERM 忽略型步骤的 KILL 兜底；tts/asr 组合的 result 地址（沿用上轮）
- QA 建议：full（非测试 2 文件 > T0）

## 交接

- 阶段：review → qa
- MR：https://github.com/ftlgithub/nanobot/pull/5 head `4d1832e7d`（base `sync/v0.4.2`）
- Review：增量复评 **APPROVE（建议）**，review `6423923810` @ `4d1832e7d`（前轮 `6423039242` @ `2507f1b60`）；隔离 worktree 全量 `bash packaging/tests/install-stack.test.sh` PASS=110 FAIL=0；验收 5/5
- 反证 ×4：skip→stop 恰 3 红（skip states/continues/result）、注入 `timeout` 恰 1 红（no polling timer）、去 install 预检 0 红（未覆盖）、禁 KILL 0 红（已知缺口）
- 遗留：上轮 5 条 inline 中 4 条代码已落地、KILL 用例仍未覆盖；5 条 review thread 全未 resolve，需 dev 回帖闭环（门禁要求无未解决 conversation）
- 上轮 QA（head `2507f1b60`）PASS_WITH_RISK 5/5；遗留 P3×6 见 `## QA Evidence`，本轮 head 变更后由 QA 复核
- 链接：`## Worker Report` / PR #5 / spec `.scratch/install-webui/spec.md`
- QA: full

## Worker Report

status: done
branch: feat/03-driver-install-events head 4d1832e7d（已 push，PR #5 自动更新，未开新 MR）
mr: https://github.com/ftlgithub/nanobot/pull/5
tests: bash packaging/tests/install-stack.test.sh → PASS=110 FAIL=0（全量收尾跑一次，tail -25；定向两项 report marks failed / driver has no polling timer 均 ok）
acceptance: 返工只修两项，未改断言：失败终态在 run_steps 里正确写 STATUS[$i]=failed，报告含 main（见日志）；driver.sh 注释去掉字面量 timeout，abort 的 TERM→KILL 兜底仍走原有有界 SECONDS 截止逻辑，无真实 sleep/轮询/定时器。
risks: 既有 P3 风险未变（abort 的 KILL 兜底假设进程组在 TERM 后可回收；未在 Kylin 真机验证）。
questions: 无
poteto: poteto-mode（bug-fix playbook）, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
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
- 2026-12-19 第二次返工 worker（dispatch `ctx_52487163967f`，20:20 派）约 20:28 再中断：`Model unavailable: opencode-go/subq-savant-1.4-free`（免费模型下线），非代码失败；未提交。旧 dispatch 已 `worker-stop`（stopped/exited/released）。
- 2026-12-19 20:47 第三次返工（dispatch `ctx_a4cefb8fbafb`，`opencode-go/hy4-flash`，`worker-show` 回读 `settings.configured.model=opencode-go/hy4-flash`）：**在原 worktree 续跑**，保留上一次未提交的半成品改动；定向只修上述两项失败，不重做全票。测试/回报照 `phases/dispatch.md` 返工口径。
- 2026-12-19 第三次返工完成（dispatch `ctx_a4cefb8fbafb`，hy4-flash）：两项失败已修，全量 PASS=110 FAIL=0，提交 `4d1832e7d` 已 push 到 `feat/03-driver-install-events`（PR #5 自动更新），断言未改。票重新进入 review。
