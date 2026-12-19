# 04: 卸载步骤化与删除护栏：`--action uninstall`

**What to build:** 卸载走与安装相同的步骤引擎：`install-stack.sh --driver --action uninstall` 先给出检测到的本栈组件清单，再按用户选择逐项执行 `uninstall_<comp>` 和可选的 `purge` 步骤，输出与安装同 schema 的步骤事件和结果（已删除 / 保留 / 失败）。删除目标只来自检测结果、默认值或本次安装会话，客户端只能传组件枚举与布尔选项，不能传路径。`remove_dir` 的拒绝清单扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身。

**Blocked by:** 03

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-driver-uninstall-guard

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/7 head `3121d1509`（base `sync/v0.4.2`）

- [x] `--action uninstall` 的组件清单事件来自实际检测（gateway / tts / stt / asr）；未安装的组件报 `already_ready`。
- [x] 选中的组件逐项产生步骤事件；结果区分已删除、保留、失败；同名但不属于本栈的 PM2 应用被拒绝并保留，计入失败。
- [x] `--keep`、`--purge`、`--purge-data` 语义与 TUI 一致；`purge` 是独立步骤，可单独看到状态。
- [x] 客户端传路径参数时服务端不接受或忽略；删除目标只来自检测值 / 默认值 / 本次会话记录。
- [x] `remove_dir` 拒绝 `/ /etc /usr /var /opt /root /home /tmp` 本身与 `$HOME`、空值；桩测试逐项覆盖。
- [x] TUI 卸载路径的行为与文案不回归。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载页面（08）。
- 删除非本栈应用或执行全局 PM2 命令。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，6/6）→ ready-to-merge
- head：`3121d1509`（PR #7，base 自 `40c238636`；3 文件 +329/−21，非测试 2 文件 +171 行）
- 独立复测：`ticket-brief.sh` 隔离 worktree 全量 `bash packaging/tests/install-stack.test.sh` exit 0 → PASS=182 FAIL=0；独立探针 98/98（协议/检测/逐项步骤/foreign/skip/retry/purge/keep/路径忽略/护栏/TUI base 对照 6 场景 + pty 2 场景）；反证 10/10 承重
- 硬校验：PR #7 head `3121d1509`（`ls-remote refs/pull/7/head` 一致）、OPEN、review comments 0、CI checks 0（REST API 独立回读；本机 gh CLI 缺失）
- 遗留风险：见 `## QA Evidence`，无未解决 P0/P1
- 链接：https://github.com/ftlgithub/nanobot/pull/7 / spec `.scratch/install-webui/spec.md` / 证据 `~/.orca/bots/qa-butler/evidence/qa-iw04-3121d1509/`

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

## QA Evidence

- run 1797697436 · head 3121d1509 · 2026-12-20 00:46 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（非测试 2 文件 +171 行 ≫ T0；交接 `QA: full`）
- MR 元数据：PR #7 head `3121d1509`（`ls-remote refs/pull/7/head` 一致）、OPEN、review comments 0、CI check runs 0（GitHub REST 独立回读；本机 `gh` CLI 缺失，brief 该源失败已用 REST 补齐）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 组件清单来自实际检测；未安装报 `already_ready` | ✅ | 探针 P1：empty 4×`ok:false/already_ready`、partial 仅 tts 检出、all 4×`ok:true`；未安装步骤只发 `already_ready` |
| 2 | 选中组件逐项步骤事件；结果区分已删除/保留/失败；同名非本栈 PM2 拒绝并计失败 | ✅ | P2：4 步各 `pending→running→done`、plan 顺序/title/detail；foreign 拒绝文案 + 不删 + 步 `failed` + `failed:["uninstall_gateway"]` + rc1；skip/retry、foreign+purge 停后续步 |
| 3 | `--keep`/`--purge`/`--purge-data` 与 TUI 一致；`purge` 独立步骤 | ✅ | P3：keep 不出步且保留目录/应用；purge 独立 `pending/running/done`；purge-data-only 无 purge 不动目录；拒绝 HOME 时 purge 步 failed 且 rc1；R7 TUI 6 场景 base/head 输出与副作用逐字节一致 |
| 4 | 客户端路径参数不接受/忽略；删除目标只来自检测/默认/会话 | ✅ | P4：传 `--prefix/--data-dir/--tts-dir/--asr-dir/--asr-model-dir`+端口/常驻/LAN 后 evil 目录全存活、默认 `$HOME/dct-ai` 与会话 env `TTS_DIR` 被删；`--prefix=/etc` 与未知 `--stt-dir` 均 rc2 无输出 |
| 5 | `remove_dir` 拒绝 8 个系统路径本身 + `$HOME` + 空值；桩测试逐项覆盖 | ✅ | P5：mock `rm` 下 18 变体（8 路径、`$HOME`、空、尾 `/`、`//`、`/.`、HOME 尾斜杠）全 rc1「拒绝删除」且 rm 调用 0；正例子目录删除 rc0；dev 套件 182/0 含 10 项逐路径桩 |
| 6 | TUI 卸载路径行为与文案不回归 | ✅ | R7：非交互 default/keep/foreign/purge/purge-data/alone 6 场景 stdout+rc+PM2 日志+目录状态与 base 完全一致；pty 文本交互 default 与 purge(y/n) 2 场景输出+rc 一致；`--version`/help（除 `--action` 行）/detect/validate/裸 `--action` 一致 |

**本轮验证（head `3121d1509`）：**
- `ticket-brief.sh` 独立 worktree 全量 `bash packaging/tests/install-stack.test.sh` → exit 0，PASS=182 FAIL=0；`brief_rc=1` 仅因本机无 `gh`。
- 独立探针 98/98（自有桩与 NDJSON 校验 `qa_proto.py`，不复用 dev 测试断言）；反证 10/10 承重：CP-A 缩护栏→2 红、CP-B 去掉未安装跳过→3 红、CP-C 改 `already_ready` 原因→2 红、CP-D 去 foreign 拒绝→18 红、CP-E 不恢复默认路径→4 红、CP-F 去 purge 步→12 红、CP-G purge-data 隐含 purge→2 红、CP-H 改 TUI 文案→6 红、CP-I skip 不记 failed→2 红、CP-J 去 purge 拒绝传播→3 红。

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw04-3121d1509/`（brief.txt、qa-iw04-probe.sh、qa_proto.py、probe.log 98/0、qa-iw04-counterproof.sh、counterproof-summary.txt、counterproof/A–J.log、pr7.diff）；worktree `.qa-nanobot-iw04-3121d1509`、base `.qa-nanobot-iw04-base`。

**遗留风险：**
- P3 `--components gateway` 子集选择时未选组件不产生步骤事件也不在 `result.kept`（探针 obs：全装仅 `kept=[] failed=[]`，tts/stt/asr 原样保留）；若票 08 WebUI 用 `--components` 传勾选集，「保留」需自行补全或改传 `--keep`，建议后续小票统一语义。
- P3 `--components gateway,tts,gateway` 重复项未拒绝，plan/step 重复 `uninstall_gateway`（与 issue 05 服务端重复项拒绝口径不一致）；`--help` 的 `--components` 枚举仍写安装枚举（交接已列 Nit）。
- P3 `remove_dir` 仅归一尾 `/` 与 `/.`，`..`/`./` 未归一（交接 Nit）；`remove_pm2_app` 前缀匹配 `case "$path" in "$a"*` 会把同前缀兄弟目录（如 `$PREFIX-other`）误判为本栈（base 既有、本票未改，建议后续小票修）。
- P3 未在 Kylin 真机/GPU/docker 验证；whiptail checklist 交互未实测（文本回退 pty 已与 base 一致）；PR 无 CI checks；GraphQL `isResolved` 未独立核（REST review comments 为 0）。

## Outcome

MR !7 merged by merge-butler at e764adce7 (head 3121d1509, base sync/v0.4.2). Tests: bash packaging/tests/install-stack.test.sh PASS=182 FAIL=0 on head in clean worktree and PASS=182 FAIL=0 on merge commit e764adce7 in clean worktree. GATE OK. 6/6 acceptance boxes checked. No unresolved review threads.
