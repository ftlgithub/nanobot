# 02: 驱动骨架：`--driver --action detect|validate`

**What to build:** `install-stack.sh` 支持 `--driver --action detect` 和 `--driver --action validate`：stdout 逐行输出 NDJSON（首行 `hello`、末行 `end`，中间 `items` / `components` / `field`），让 WebUI 拿到检测结果、组件可用性与字段级校验，而不解析人类文本。驱动实现放在同级新文件 `install-stack-driver.sh`，只在 `--driver` 时被 source；入口只多 flag、source 与装配。共享金样本 `packaging/webui/tests/fixtures/protocol-v1.jsonl` 供 shell 与 Python 两侧编解码测试共用。

**Blocked by:** 01

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`、`packaging/webui/tests/fixtures/protocol-v1.jsonl`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-driver-detect-validate

> 🔴
**Status:** changes-requested
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/3 head `b6b1594`（base `sync/v0.4.2`）

- [x] `--driver --action detect` 每行都是合法 JSON，首行 `hello`、末行 `end`；事件含检测项（id/label/value/state=ok|warn|blocked/reason，适用时 component）与组件可用性及原因。
- [x] `--driver --action validate` 对允许列表字段返回 `{field,ok,reason}`；非法端口、网关与 WS 相同、不可写路径、缺 TTS/ASR 目录或模型、不可用镜像时，原因与 TUI 一致。
- [x] 驱动代码只在 `--driver` 下被 source；不开驱动时 `install-stack.sh` 的 stdout/stderr、退出码与现在一致（回归测试断言）。
- [x] 驱动模式隐含非交互，不读取 TTY、不弹 whiptail、不写任何安装文件（detect/validate 只读）。
- [x] shell 侧测试读取共享金样本，不另写一套自洽的期望值。
- [x] 不新增第三方依赖。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 执行安装/卸载（03、04）。
- WebUI 服务（05）。

## Review Digest
- 改动面：`packaging/install-stack.sh`（--driver/--action 解析、驱动 source、check_field metax_image）、`packaging/install-stack-driver.sh`（新，detect/validate NDJSON）、`packaging/tests/install-stack.test.sh`（+24 断言）、`packaging/webui/tests/fixtures/protocol-v1.jsonl`（新金样本）；4 文件 +419 −1
- 风险点：NDJSON 编码（引号/控制字符）、字段原因与 TUI 一致性、驱动模式只读且非交互
- 建议先测：driver detect/validate 的 stdout 纯协议、`$HOME`/`$TMPDIR` 无写入、非驱动模式回归
- 已知未覆盖：items 的 component 实际永不产生（金样本有 `metax-image` 行）；whiptail 交互未 pty 实测（既有）
- QA 建议：full（非测试文件 2 个 160 行 > T0 的 30 行）

## 交接

- 阶段：qa → merge
- 结论：**PASS_WITH_RISK（full）6/6**，无 Blocker/P1；P3 见 `## QA Evidence`
- head：`b6b1594`（验收期间 `git ls-remote refs/pull/3/head` 一致未动）
- 门禁：PR #3 inline thread 4973864990（usage 未补 `--driver/--action`）需 Dev 回帖；本机 `gh` 未登录，thread 状态未独立核
- 证据：`## QA Evidence`（独立探针 42/42；head 套件 79/0；base 55/0）
- 链接：https://github.com/ftlgithub/nanobot/pull/3 / spec `.scratch/install-webui/spec.md`

## Worker Report

status: done
branch: feat/02-driver-detect-validate
mr: https://github.com/ftlgithub/nanobot/pull/3
tests: bash packaging/tests/install-stack.test.sh -> PASS=79 FAIL=0 (baseline 55, +24 new assertions)
acceptance: all met - detect emits hello/items/components/end NDJSON with item states and component reasons; validate emits field events whose reasons match the TUI rules (ports, equal gateway ports, paths, TTS/ASR dirs and model, vendor image); driver sourced only with --driver (missing file exits 1); driver mode is non-interactive and writes nothing; shell tests read the shared golden sample; no new third-party dependency
risks: protocol types plan/step/log/result are not emitted yet (tickets 03/04); whiptail screens remain un-pty-tested (pre-existing); the components charset rule is locale-sensitive (pre-existing, the fixture sample uses a non-letter)
questions: none
poteto: poteto-mode, architect, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a (ticket Design is n/a)

## QA Evidence

- run 1797577018 · head b6b1594 · 2026-12-18 15:29
- **结论：** PASS_WITH_RISK
- **范围：** full

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | detect NDJSON：逐行合法 JSON、hello 首/end 尾、items/components 字段与状态 | ✅ | 独立探针 P1：全行可解析、信封/键集/state 枚举/blocked 必有 reason；hello 与金样本逐字节相同、end `rc:0`；stderr 空；含制表符/引号的 port-owner 值转义后回读一致 |
| 2 | validate 字段事件 + 原因与 TUI 一致 | ✅ | 独立探针 P2：prefix/data_dir/gw_port(占用)/asr_port(占用)/tts_dir/tts_port/tts_host/asr_dir/asr_model_dir/asr_gpu 共 10 项 driver 原因与 TUI 输出逐字相同；gw==ws 与字段规则一致；metax 缺镜像与 TUI msgbox 同图同指引 |
| 3 | 仅 `--driver` 下 source；非驱动模式输出/退出码不变 | ✅ | 毒化 driver 文件：`--version`/`--check` 不触发、`--driver` 触发（对照）；base 532a3c2 vs head 的 `--version/--help/--check/非法 prefix` stdout+stderr+rc 逐字节相同 |
| 4 | 隐含非交互：不读 TTY、不弹 whiptail、不写安装文件 | ✅ | pty 无输入下 detect/validate 均 10s 内正常退出；whiptail 桩零调用；fresh HOME/TMPDIR/cwd 跑后无任何新文件 |
| 5 | shell 测试读共享金样本，不自洽 | ✅ | 删金样本一行（os item）后套件立刻红；head 套件独立复跑 PASS=79 FAIL=0，base PASS=55 FAIL=0（+24 新断言） |
| 6 | 不新增第三方依赖 | ✅ | diff 仅 4 个申报文件；driver 只用 bash 内建 + coreutils `tr`（PATH 无 jq/python 仍跑通） |

**证据：** `/Users/ftl/.orca/bots/qa-butler/evidence/qa-iw02-b6b1594/`（`qa-iw02-probe.sh` + `probe.log` 42/42、`head-suite.log` 79/0、`base-suite.log` 55/0、`brief.txt`、`pr3-b6b1594.diff`）

**遗留风险：**
- P3：detect 的 items 从不带 `component`；金样本里的 `metax-image`（component=asr）行无法由 shell 侧产生，该样例不可达（Review Digest 已列「已知未覆盖」）。
- P3：`--help` 未记录 `--driver/--action`（独立确认；对应 PR inline 4973864990，merge 前需 Dev 回帖）。
- P3：本机 `gh` 未登录，PR #3 未解决 thread 数未独立核（head 经 ls-remote 一致未动）。
- INFO：端口非法/相同端口时 CLI 层 `validate_args` 文案与字段层 `check_field` 不同（既有分层，非本 PR 引入；driver 与字段层一致）。whiptail 交互路径未 pty 实测（既有）。
