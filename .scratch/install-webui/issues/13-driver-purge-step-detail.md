# 13: 卸载 purge 步骤详情按实际卸载选择列目录（P3）

**What to build:** 修卸载执行屏的 purge 步骤详情：现在它固定打印「程序目录：PREFIX、TTS_DIR、STT_DIR、ASR_DIR」，与用户本次实际选择无关——真机只卸载网关、保留 TTS/STT/ASR 时，详情仍列出全部四个目录，误导操作员以为会被删掉。改为按本次实际删除范围列出目录：只出现所选且已安装组件的目录，被 `--keep` 或未安装的组件不出现；`--purge-data` 且数据目录属于本栈时一并列出数据目录并标「删除」，否则标「保留」。只改步骤详情文案，不动真实删除逻辑。

**Blocked by:** None (can start immediately；04 已 done，`UNINSTALL_PURGE` 与 purge 步骤已在主线)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/13-driver-purge-step-detail

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/14 head `92b26a7be`（base `sync/v0.4.2`）

- [x] 只选网关（TTS/STT/ASR 未安装或未选）时，purge 步骤详情只出现网关的程序目录；不出现 TTS / STT / ASR 目录。
- [x] 多选时详情列出的目录集合与本次 `UNINSTALL_PURGE`（所选且已安装）一致，顺序稳定。
- [x] 被 `--keep` 保留或未安装的组件，其目录不出现在 purge 详情里。
- [x] `--purge-data` 且数据目录位于本栈安装目录内时，详情标「删除」并给出数据目录；未选择或数据目录不在本栈内时标「保留」/不声称删除。
- [x] 驱动测试覆盖「仅网关」「多组件」「`--keep` 保留」「`--purge-data` 开/关」四种详情文案；实际删除行为与 `purge_files()` 逻辑不变，全套测试绿，无新依赖。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 改卸载的实际删除范围、护栏与 `--purge` / `--purge-data` 语义（04 已收口）。
- 卸载页面与原型（08 已收口）；本票不产生 UI 变更。

## 风险

- 详情文案若与真实删除范围再次脱节，会重演本条 P3；测试要断言「详情里的目录集合 == 实际会被删的目录集合」，而不是只断言某条字符串存在。

## Review Digest
- 改动面：`packaging/install-stack-driver.sh`（新增 `driver_purge_detail()`，purge 详情由 `UNINSTALL_PURGE` 推导，gateway→tts→stt→asr 固定顺序，嵌套数据保留守卫 + 外部数据删除标注）、`packaging/tests/install-stack.test.sh`（+111/−0，`purge_detail`/`purge_matches_deleted` 助手 + 7 组用例），2 文件 +135/−1
- 风险点：详情文案与真实删除范围再次脱节（本票 P3 根因）；嵌套数据未选 `--purge-data` 时须保留 PREFIX；`--keep`/未安装组件目录不得出现
- 建议先测：仅网关/多组件乱序/`--keep`/`--purge-data` 开与关/嵌套数据保留/外部数据删除 7 组，逐组核对「详情声称目录 == 实际消失目录」；真机仅卸载网关保留 TTS/STT/ASR 时详情不列其目录
- 已知未覆盖：无 P0/P1/P2；票面验收 #4 字面「数据目录不在本栈内标保留」与 `purge_files()` 实际删除外部数据不一致，实现据实标「删除（路径）」且有测试钉住，已记入 Worker Report risks，建议后续改票措辞（不阻塞）
- 验证：隔离 worktree @ `92b26a7b` install-stack 240/0、delivery 16/0、test_http 45 OK、test_state 43/0；反证 ×3 承重（旧固定 4 目录串 → 恰 14 红；去嵌套守卫 → 恰 2 红；外部数据不标删除 → 恰 2 红，均恢复复绿）；两处 nested 判定与 `purge_files()` 逐字对齐；review `6434447544` COMMENTED、0 inline
- QA 建议：full（验收 5 条 > T0 的 1–2 条；涉及数据删除描述面；WebUI 直接展示该文案，需真机/截图复核）

## 交接

- 阶段：merge → done
- 结论：QA PASS_WITH_RISK（full，5/5）；PR #14 head `92b26a7be`，purge 步骤详情按 `UNINSTALL_PURGE` + `--purge-data` 推导；独立探针 11 场景逐项断言「详情声称删除目录 == 实际消失目录」；独立复测见下方 `## QA Evidence`
- 独立复测：隔离 worktree @ `92b26a7be` install-stack 240/0、delivery 16/0、test_http 45 OK、test_state 43/0；反证 CP-A 旧固定四目录文案→226/14、CP-B 去 nested 保留守卫→238/2 + 探针 9/11、CP-C 外部数据不标删除→238/2 + 探针 8/11，均承重
- 线程/门禁：PR #14 OPEN / MERGEABLE / CLEAN，head `92b26a7be` 与 ls-remote 一致；reviews 1 COMMENTED、inline/threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2 30dc8c188` merge-tree 无冲突
- 遗留风险：票面 #4 字面「数据目录不在本栈内时标『保留』」与真实 `purge_files()` 在 `--purge-data` 下删除外部数据不一致，实现据实标「删除（路径）」并有测试/独立探针钉住，建议后续改票措辞；未真机 Kylin 实机卸载、未 Chrome 截图（UI 文件零改动，经 server plan 透传 + state.js 模型探针）
- 链接：https://github.com/ftlgithub/nanobot/pull/14
- QA: full

## Worker Report

status: done
branch: feat/13-driver-purge-step-detail (head 92b26a7be)
mr: https://github.com/ftlgithub/nanobot/pull/14
tests: bash packaging/tests/install-stack.test.sh PASS=240 FAIL=0; bash packaging/tests/delivery.test.sh PASS=16 FAIL=0; python3 -m unittest packaging/webui/tests/test_http.py Ran 45 tests OK; node --test packaging/webui/tests/test_state.mjs 43 pass / 0 fail
acceptance: [x] 只选网关时 purge 详情只出现网关程序目录、不出现 TTS/STT/ASR 目录；[x] 多选时目录集合与 UNINSTALL_PURGE 一致且顺序稳定（gateway→tts→stt→asr）；[x] --keep 保留或未安装组件目录不出现；[x] --purge-data 且数据目录在安装目录内时标「删除」并给出路径，未选择标「保留」；[x] 驱动测试覆盖仅网关/多组件/--keep/--purge-data 开关并断言详情路径==实际消失目录，purge_files() 未改，全套测试绿、无新依赖
risks: 数据目录在 PREFIX 外且 --purge-data 时 purge_files() 实际会删除该目录，详情据实标「删除」并给路径（与票面「数据目录不在本栈内时标保留」的字面表述不同，以真实删除范围为准并有测试断言）；仅网关且数据目录在安装目录内、未选 --purge-data 时实际保留安装目录与数据，详情显示「程序目录：保留；数据目录：保留」（与 WebUI uninstallProgramDirs 模型一致）
questions: none
poteto: poteto-mode, bug-fix, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a


## QA Evidence

- run 1797823416 · head `92b26a7be` · 2026-12-21 11:30 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #14 2 文件 +135/−1：`packaging/install-stack-driver.sh` +24/−1、`packaging/tests/install-stack.test.sh` +111/−0；`qa-tier.sh suggest` T1 `review_suggest_not_smoke(full)` → 交接 `QA: full` 只升不降取 full，3600s 预算，收口 elapsed ~500s 未超）
- MR：https://github.com/ftlgithub/nanobot/pull/14 `OPEN` / `MERGEABLE` / `CLEAN`，head `92b26a7be` 与 REST/ls-remote 一致；reviews 1 COMMENTED、inline/threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2 30dc8c188` merge-tree 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 只选网关时 purge 详情只出现网关程序目录，不出现 TTS/STT/ASR 目录 | ✅ | 独立探针 `probe-head.log` 场景 gateway-nested-purge-data：`程序目录：<PREFIX>；数据目录：删除（<PREFIX>/data）`，且实际仅 PREFIX/data 消失；无 TTS/STT/ASR 路径；gateway-nested-no-purge-data 全保留时显示「程序目录：保留；数据目录：保留」 |
| 2 | 多选时目录集合与 `UNINSTALL_PURGE`（所选且已安装）一致、顺序稳定 | ✅ | 探针 multi-out-of-order（`--components stt,tts,gateway,asr`）详情顺序固定 PREFIX→TTS→STT→ASR，恰等于实际消失目录；`tts,asr` 无网关、`stt` 单组件、`keep gateway` 等组合集合均一致 |
| 3 | `--keep` 保留或未安装组件目录不出现在 purge 详情 | ✅ | 探针 keep-tts-missing-asr 详情仅 PREFIX、STT、data，TTS 目录保留且未出现，缺失 ASR 未出现；keep-gateway-external-purge-data 仅 TTS+external data，PREFIX 保留；dev `purge detail keep ...` 6 条全绿 |
| 4 | `--purge-data` 且数据目录在安装目录内时标删除并给路径；未选或数据目录不在本栈内时标保留/不声称删除 | ✅（按真实删除口径） | nested + purge-data：`删除（PREFIX/data）` 且实际删除；未选 purge-data：`保留` 且 data 留存；nested 但未选 gateway：`保留` 且 nested data 实际留存；**字面「不在本栈内标保留」未按字面实现**：external data + purge-data 时 `purge_files()` 实际删除该目录，详情据实标 `删除（external）`（探针 3 场景 + dev outside data 用例验证，详见遗留风险） |
| 5 | 驱动测试覆盖四类详情文案；实际删除行为与 `purge_files()` 不变，全套测试绿、无新依赖 | ✅ | 隔离 worktree head：install-stack 240/0（含新增 7 组/21 断言，`purge_detail`/`purge_matches_deleted`）、delivery 16/0、test_http 45 OK、test_state 43/0、`bash -n` 通过；diff 仅 2 文件且 `purge_files()`/`install-stack.sh` 零改动；无新依赖 |

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw13-92b26a7be/`（`SUMMARY.md`、`install-stack-head.log` 240/0、`delivery-head.log` 16/0、`http-head.log` 45 OK、`state-head.log` 43/0、`probe-head.log` 11/11 `qa13_probe.py`、`cpA.log` 226/14、`cpB.log` 238/2 + `probe-cpB.log` 9/11、`cpC.log` 238/2 + `probe-cpC.log` 8/11、`ui-state-probe.log`、`pr14.json`/`pr14-threads.json`/`pr14.diff`）；隔离 worktree `/Users/ftl/.qa-nanobot-iw13-92b26a7be` @ `92b26a7be`（反证 cpA/B/C 同名 worktree）
**遗留风险：** 票面 #4 字面「数据目录不在本栈内标『保留』」与真实 `purge_files()` 删除外部数据不一致，实现据实标「删除（路径）」（避免误导操作员，独立探针已验详情==实际消失目录），建议后续改票/spec 措辞；未真机 Kylin 实机卸载；未起 Chrome 截图（UI 文件零改动，server `_apply_plan` 透传 detail + `state.js` `stepModels` 模型探针验证执行屏展示）。

## Outcome

MR !14 merged by merge-butler at f9ce596f (target sync/v0.4.2); tests: install-stack 242/0, delivery 19/0, python3.11 http 45 OK, node state 43/0; MR note issuecomment-7900729157
