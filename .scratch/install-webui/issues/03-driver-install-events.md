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

**MR:** https://github.com/ftlgithub/nanobot/pull/5 head `34adf8438`（base `sync/v0.4.2`）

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

- 阶段：rework → review
- MR：https://github.com/ftlgithub/nanobot/pull/5 head `34adf8438`（base `sync/v0.4.2`）
- 本轮返工（merge gate GATE FAIL，5 条 thread）：3 条 outdated 由 dev 回帖并 resolve（`PRRT_kwDOTbCFTc7GeM9q` 共享 `run_steps` 循环 / `M9r` 有界 KILL / `M9w` 报告 skipped 词汇）；2 条 current 已补齐仓库测试并回帖 resolve（`M9t` install 预检复用 validate 字段检查、`M9v` `trap '' TERM` KILL 兜底用例），PR #5 全部 5 条 thread `isResolved=true`。
- 测试：`bash packaging/tests/install-stack.test.sh` → PASS=127 FAIL=0（worker 全量；反证删 install 预检 → FAIL=10、禁 KILL 兜底 → FAIL=2）
- 改动面：worker 仅改 `packaging/tests/install-stack.test.sh`（+71）；production 预检/KILL 代码 `4d1832e7d` 已有，无行为改动。
- 遗留：既有环境/交互路径风险未变（Kylin 真机/GPU/docker、TUI 交互式 skip/abort、tts/asr 组合 result 地址、`protocol-v1.jsonl` install 事件覆盖）；既有 `abort-mid-step` no-leftover 的 `ps|grep -q` SIGPIPE 竞态未改旧断言（新用例已读取完整 ps 输出规避）。
- 链接：`## Worker Report` / `## Rework Log` / `## QA Evidence` / PR #5 / spec `.scratch/install-webui/spec.md`
- QA: full

## Worker Report

status: done
branch: feat/03-driver-install-events head 34adf8438
mr: https://github.com/ftlgithub/nanobot/pull/5
tests: bash packaging/tests/install-stack.test.sh → PASS=127 FAIL=0（全量跑完，无残留进程）；反证（临时副本）：删 install 预检行 → PASS=38 FAIL=10（bad enums/nopm2/tts-host 全部被新用例抓住），禁 driver_kill_step 的 KILL → PASS=47 FAIL=2（TERM-ignored no leftover/group gone）
acceptance: thread 1（PRRT_kwDOTbCFTc7GeM9t）：install 预检复用 check_field 的代码已在 4d1832e7d（driver_action_install 调 driver_check_fields 0），本轮补齐仓库测试——--resident bogus --lan maybe、无 pm2 时 --resident bogus（不被静默改成 manual）、--components tts --tts-host 8.8.8.8 均 rc=1、仅 hello→end、无 plan/step/log/result、零写入且 stderr 指明字段；thread 2（PRRT_kwDOTbCFTc7GeM9v）：新增 trap '' TERM 桩步骤用例（touch 标记确认已进步骤后发 abort），断言有界（≤10s）返回 rc=1、aborted 事件、不发后续步、无 sleep 272 残留且无该 prefix 进程组残留；实现无挂起缺陷，未改 production 代码，本轮改动仅 packaging/tests/install-stack.test.sh
risks: 两条 current review thread 仍需 dev 回帖 resolve；既有 abort-mid-step 的 no leftover 断言在 set -o pipefail 下仍有 ps|grep -q 的 SIGPIPE 竞态（新用例已改为读取完整 ps 输出规避，未改旧断言）；TUI 交互 skip/abort 路径、tts/asr 组合 result 地址、Kylin 真机/GPU/docker 未验证（沿用前轮）；既有 suite 全量耗时约 6.5 分钟（skip 用例走 gateway 健康检查超时）
questions: 无
poteto: poteto-mode, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a

## QA Evidence

- run 1797687310 · head 4d1832e7d · 2026-12-19 21:48 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（非测试 2 文件 +154/−127 > T0；Review Digest 建议 full）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | `hello → plan → step/log → result → end`，每行合法 JSON | ✅ | 独立 NDJSON 校验器：happy / retry / skip 全过；预检失败为 hello → end（P1/P3/P4/P11） |
| 2 | `already_ready` 不执行；`failed` 等待 stdin | ✅ | 重跑 `install.sh` 调用数不增；failed 后 2s 仍阻塞且无后续步；报告 already_ready 记 skipped（P2/P3/P12） |
| 3 | `retry` 只重跑当前步；`skip` 继续；`abort` TERM→KILL | ✅ | main running×2 / config×1；skip 后 config done；prompt/运行中/TERM 忽略型 abort 均 ≤15s 终止且无残留（P3–P7；cpA 禁 KILL 1 红） |
| 4 | `result` 含退出码/报告/日志/服务地址/恰三项扩展值/转写 JSON | ✅ | result 逐字段解析；extension_values 恰 3 键；transcript 可解析（P8） |
| 5 | 桩测试：无越界 PM2、TUI 不变、无定时器、无新依赖 | ✅ | PM2 无变更命令；`--version`/`--check`/`--yes` 输出与 base 一致；driver 无 sleep/read -t；仅新增 mkfifo（P1/P9/P10/P13） |

**补充验证（本轮重构 + 返工点）：**
- install 预检：`--resident bad --lan maybe` 与 `--tts-host 8.8.8.8` → rc=1、仅 hello+end、stderr 指明字段、零写入（P11；cpB 去预检 6 红）。
- 报告 STATUS 词汇：skip → `main：failed` + 失败项；rerun → `main/config：skipped` + 失败项「无」（P12；cpC 2 红）。
- KILL 兜底：TERM 忽略型步骤 2s 宽限后被 KILL，≤15s 退出且无 `sleep 271` 残留（P7；cpA 禁 KILL 1 红）。
- TUI `--yes` 输出与 base 逐行一致（归一化路径/时间戳后 diff 为空），报告步骤行一致（P13）。

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw03-4d1832e7d/`（probe.log 53/53、qa-iw03-probe.sh、cpA–C.log、brief.txt 全量 110/0、threads-summary.txt）

**遗留风险：**
- P3 PR #5 5 条 review thread 均未 resolve（3 outdated；2 非 outdated：`install-stack-driver.sh:396` 预检、`install-stack.test.sh:695` KILL 用例）；仓库测试仍缺 `trap '' TERM` 桩步骤用例（独立探针 P7 已覆盖），merge 门禁会打回，需 dev 回帖/补用例闭环。
- P3 `--help` 新增 `--action install` 说明（唯一 TUI 可见 diff）。
- P3 预检失败只发 `hello → end`（无 plan/result）；abort 落在两步之间时后续未启动步的 `aborted` 口径同前轮。
- P3 TUI 交互式 skip/abort 改走共享 `run_steps` 的结果汇总与报告（原 TUI 交互 skip 停后续步、abort 即时 exit）；`--yes`/无 TTY 输出不变，交互路径未自动化。
- P3 tts/asr 组合的 result 地址、共享金样本 `protocol-v1.jsonl` 的 install 事件未覆盖；未在 Kylin 真机/GPU/docker 验证。

## Rework Log

- 2026-12-19 返工 worker（dispatch `ctx_4c1da7d9c080`）连续两次 `ECONNRESET`（模型 API 连接被重置），未回报即中断；nudge 续跑一次仍失败，worker 已 `worker-stop`。worktree `03-driver-install-events` 留有未提交改动（测试 `PASS=108 FAIL=2`：`report marks failed`、注释含 timeout 触发 `no polling timer`）。票回到 `changes-requested`，下一轮续跑。
- 2026-12-19 第二次返工 worker（dispatch `ctx_52487163967f`，20:20 派）约 20:28 再中断：`Model unavailable: opencode-go/subq-savant-1.4-free`（免费模型下线），非代码失败；未提交。旧 dispatch 已 `worker-stop`（stopped/exited/released）。
- 2026-12-19 20:47 第三次返工（dispatch `ctx_a4cefb8fbafb`，`opencode-go/hy4-flash`，`worker-show` 回读 `settings.configured.model=opencode-go/hy4-flash`）：**在原 worktree 续跑**，保留上一次未提交的半成品改动；定向只修上述两项失败，不重做全票。测试/回报照 `phases/dispatch.md` 返工口径。
- 2026-12-19 第三次返工完成（dispatch `ctx_a4cefb8fbafb`，hy4-flash）：两项失败已修，全量 PASS=110 FAIL=0，提交 `4d1832e7d` 已 push 到 `feat/03-driver-install-events`（PR #5 自动更新），断言未改。票重新进入 review。
- 2026-12-19 merge gate GATE FAIL（github PR #5 `issuecomment-7868270144`，5 条未 resolve threads，head `4d1832e7d`）→ `changes-requested`：3 条 outdated（共享 `run_steps` 循环 / 有界 KILL / 报告 skipped 词汇，前轮已修，dev 回帖 resolve）；2 条 current 代码类（`install-stack-driver.sh:396` install 预检复用 validate 字段检查；`install-stack.test.sh:695` 补 `trap '' TERM` KILL 兜底用例）。
- 2026-12-19 返工派工：worker `ctx_7397c3b4d312`（`opencode-go/deepseek-v4.1-flash`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/03-driver-install-events`，定向只修上述 2 条 current code threads；允许改动面 `packaging/install-stack-driver.sh`、`packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`；PR #5 自动更新，不新建 MR。
- 2026-12-19 第四次返工完成（dispatch `ctx_7397c3b4d312`，deepseek-v4.1-flash）：production 预检/KILL 代码 `4d1832e7d` 已有，worker 仅补 `packaging/tests/install-stack.test.sh`（+71）并 push `34adf8438`（PR #5 自动更新）；全量 PASS=127 FAIL=0，反证删预检 FAIL=10 / 禁 KILL FAIL=2。5 条 review thread 全部回帖并 resolve，票端口 pass 置 `in-review`。
