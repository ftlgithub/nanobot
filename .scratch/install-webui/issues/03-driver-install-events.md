# 03: 驱动执行：`--action install`

**What to build:** `install-stack.sh --driver --action install` 在一组参数下执行安装，并把过程变成可消费的事件流：安装计划、每一步的状态与耗时、日志行、最终结果。stdin 接收 `retry` / `skip` / `abort` 命令，使 WebUI 的失败操作与 TUI 等价。步骤状态区分 `already_ready`（检测已就绪、未执行）与 `skipped`（失败后用户选择跳过），并分别有 `failed`、`aborted`。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-driver-install-events

> 🟢
**Status:** done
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
- 改动面：增量 `4d1832e7d`→`34adf8438` 仅 `packaging/tests/install-stack.test.sh` +71/−0（production 未动）；PR #5 全量 3 文件 +651/−58
- 范围：补 2 条 current thread 回归测试——TERM 忽略型 abort 的 KILL 兜底（6 断言）+ install 预检 bad enums/no-pm2/bad tts-host（11 断言）；5 thread 全 resolved
- 验证：隔离 worktree head `34adf8438` 全量 PASS=127 FAIL=0；反证 ×2 全承重（删预检→FAIL=10、禁 KILL→FAIL=2），还原复绿
- 风险点：KILL 兜底与 install 预检原无用例（本轮已补并反证钉住）
- 已知未覆盖：Kylin 真机/GPU/docker、TUI 交互 skip/abort、tts/asr 组合 result 地址、protocol-v1.jsonl install 事件（沿用前轮）
- QA 建议：full（前轮 production +154/−127 > T0，本轮测试 +71）

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，5/5）；本轮为测试增量返工，上轮 2 条 P3（仓库缺 install 预检/KILL 兜底用例、5 条 review thread 未 resolve）已闭环
- head：`34adf8438`（PR #5，base `sync/v0.4.2`；增量仅 `packaging/tests/install-stack.test.sh` +71/−0，production 未动）
- 独立复测：隔离 worktree head 全量 PASS=127 FAIL=0；独立探针 53/53；新用例定向 20/0；反证 ×2：删 install 预检→11/11 新预检断言红，禁 KILL→2 断言红（TERM-ignored no leftover / group gone）
- 硬校验：PR #5 head `34adf8438`、`MERGEABLE/CLEAN`、5/5 review threads resolved（GH GraphQL 独立回读）；diff 仅 3 文件 +651/−58（无票面/scope creep）
- 遗留风险：见 `## QA Evidence`，无未解决 P0/P1
- 链接：`## Worker Report` / PR #5 / 证据 `evidence/qa-iw03-34adf8438/`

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

- run 1797692392 · head 34adf8438 · 2026-12-19 23:09 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR 非测试 2 文件 +154/−127 > T0；本轮增量仅测试 `packaging/tests/install-stack.test.sh` +71/−0，production 未动）
- MR 元数据：PR #5 head `34adf8438`（`ls-remote refs/pull/5/head` 一致）、`MERGEABLE/CLEAN`、5/5 review threads resolved（GH GraphQL 独立回读）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | `hello → plan → step/log → result → end`，每行合法 JSON | ✅ | 独立 NDJSON 校验：happy / retry / skip 全过；预检失败为 hello → end（probe P1/P3/P4/P11） |
| 2 | `already_ready` 不执行；`failed` 等待 stdin | ✅ | 重跑 `install.sh` 调用数不增；failed 后 2s 仍阻塞且无后续步；报告 already_ready 记 skipped（P2/P3/P12） |
| 3 | `retry` 只重跑当前步；`skip` 继续；`abort` TERM→KILL | ✅ | main running×2 / config×1；skip 后 config done；prompt/运行中/TERM 忽略型 abort 均 ≤15s 终止且无残留（P3–P7；新用例 `abort TERM-ignored` 6 断言全过） |
| 4 | `result` 含退出码/报告/日志/服务地址/恰三项扩展值/转写 JSON | ✅ | result 逐字段解析；extension_values 恰 3 键；transcript 可解析（P8） |
| 5 | 桩测试：无越界 PM2、TUI 不变、无定时器、无新依赖 | ✅ | PM2 无变更命令；`--version`/`--check`/`--yes` 输出与 base 一致；driver 无 sleep/read -t；仅新增 mkfifo（P1/P9/P10/P13） |

**本轮验证（head `34adf8438`）：**
- 增量 `4d1832e7d`→`34adf8438` 仅 `packaging/tests/install-stack.test.sh` +71/−0；`ticket-brief.sh` 隔离 worktree 全量 `bash packaging/tests/install-stack.test.sh` exit 0 → PASS=127 FAIL=0。
- 独立探针（自有桩环境）53/53：NDJSON 协议、already_ready、retry/skip/abort（含 TERM 忽略型）、result 字段、TUI 与 base 一致、install 预检、报告 STATUS 词汇。
- 新用例定向复跑（仓库新测试原样提取）：head PASS=20 FAIL=0；反证 cp1 禁用 install 预检 `driver_check_fields` → 11/11 新预检断言红（bad enums / 无 pm2 不被改 manual / bad tts-host）；cp2 禁用 `kill -KILL` → 2 断言红（TERM-ignored no leftover / group gone）。两组新测试均承重。

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw03-34adf8438/`（brief 全量 127/0、probe.log 53/53、qa-iw03-probe.sh、targeted-head/cp1/cp2.log、qa-gate-targeted.sh、threads json）

**遗留风险：**
- P3 `--help` 新增 `--action install`（`detect|validate|install`），为唯一 TUI 可见 diff。
- P3 预检失败只发 `hello → end`（无 plan/result）；abort 落在两步之间时后续未启动步的 `aborted` 口径同前轮。
- P3 TUI 交互式 skip/abort 改走共享 `run_steps` 的结果汇总与报告；`--yes`/无 TTY 输出与 base 一致，交互路径未自动化。
- P3 tts/asr 组合的 result 地址、共享金样本 `protocol-v1.jsonl` 的 install 事件未覆盖；未在 Kylin 真机/GPU/docker 验证；无 CI pipeline。
- P3 既有 `abort-mid-step` 旧断言的 `ps|grep -q` SIGPIPE 竞态未改（新用例已读完整 ps 输出规避）。

## Rework Log

- 2026-12-19 返工 worker（dispatch `ctx_4c1da7d9c080`）连续两次 `ECONNRESET`（模型 API 连接被重置），未回报即中断；nudge 续跑一次仍失败，worker 已 `worker-stop`。worktree `03-driver-install-events` 留有未提交改动（测试 `PASS=108 FAIL=2`：`report marks failed`、注释含 timeout 触发 `no polling timer`）。票回到 `changes-requested`，下一轮续跑。
- 2026-12-19 第二次返工 worker（dispatch `ctx_52487163967f`，20:20 派）约 20:28 再中断：`Model unavailable: opencode-go/subq-savant-1.4-free`（免费模型下线），非代码失败；未提交。旧 dispatch 已 `worker-stop`（stopped/exited/released）。
- 2026-12-19 20:47 第三次返工（dispatch `ctx_a4cefb8fbafb`，`opencode-go/hy4-flash`，`worker-show` 回读 `settings.configured.model=opencode-go/hy4-flash`）：**在原 worktree 续跑**，保留上一次未提交的半成品改动；定向只修上述两项失败，不重做全票。测试/回报照 `phases/dispatch.md` 返工口径。
- 2026-12-19 第三次返工完成（dispatch `ctx_a4cefb8fbafb`，hy4-flash）：两项失败已修，全量 PASS=110 FAIL=0，提交 `4d1832e7d` 已 push 到 `feat/03-driver-install-events`（PR #5 自动更新），断言未改。票重新进入 review。
- 2026-12-19 merge gate GATE FAIL（github PR #5 `issuecomment-7868270144`，5 条未 resolve threads，head `4d1832e7d`）→ `changes-requested`：3 条 outdated（共享 `run_steps` 循环 / 有界 KILL / 报告 skipped 词汇，前轮已修，dev 回帖 resolve）；2 条 current 代码类（`install-stack-driver.sh:396` install 预检复用 validate 字段检查；`install-stack.test.sh:695` 补 `trap '' TERM` KILL 兜底用例）。
- 2026-12-19 返工派工：worker `ctx_7397c3b4d312`（`opencode-go/deepseek-v4.1-flash`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/03-driver-install-events`，定向只修上述 2 条 current code threads；允许改动面 `packaging/install-stack-driver.sh`、`packaging/install-stack.sh`、`packaging/tests/install-stack.test.sh`；PR #5 自动更新，不新建 MR。
- 2026-12-19 第四次返工完成（dispatch `ctx_7397c3b4d312`，deepseek-v4.1-flash）：production 预检/KILL 代码 `4d1832e7d` 已有，worker 仅补 `packaging/tests/install-stack.test.sh`（+71）并 push `34adf8438`（PR #5 自动更新）；全量 PASS=127 FAIL=0，反证删预检 FAIL=10 / 禁 KILL FAIL=2。5 条 review thread 全部回帖并 resolve，票端口 pass 置 `in-review`。

## Outcome

MR !5 merged by merge-butler at 76f24d989 (head 34adf8438) into sync/v0.4.2; tests: bash packaging/tests/install-stack.test.sh PASS=127 FAIL=0 at head and merge commit; gate OK 5/5 threads
