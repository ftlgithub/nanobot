# 13: 卸载 purge 步骤详情按实际卸载选择列目录（P3）

**What to build:** 修卸载执行屏的 purge 步骤详情：现在它固定打印「程序目录：PREFIX、TTS_DIR、STT_DIR、ASR_DIR」，与用户本次实际选择无关——真机只卸载网关、保留 TTS/STT/ASR 时，详情仍列出全部四个目录，误导操作员以为会被删掉。改为按本次实际删除范围列出目录：只出现所选且已安装组件的目录，被 `--keep` 或未安装的组件不出现；`--purge-data` 且数据目录属于本栈时一并列出数据目录并标「删除」，否则标「保留」。只改步骤详情文案，不动真实删除逻辑。

**Blocked by:** None (can start immediately；04 已 done，`UNINSTALL_PURGE` 与 purge 步骤已在主线)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/13-driver-purge-step-detail

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/14 head `92b26a7be`（base `sync/v0.4.2`）

- [ ] 只选网关（TTS/STT/ASR 未安装或未选）时，purge 步骤详情只出现网关的程序目录；不出现 TTS / STT / ASR 目录。
- [ ] 多选时详情列出的目录集合与本次 `UNINSTALL_PURGE`（所选且已安装）一致，顺序稳定。
- [ ] 被 `--keep` 保留或未安装的组件，其目录不出现在 purge 详情里。
- [ ] `--purge-data` 且数据目录位于本栈安装目录内时，详情标「删除」并给出数据目录；未选择或数据目录不在本栈内时标「保留」/不声称删除。
- [ ] 驱动测试覆盖「仅网关」「多组件」「`--keep` 保留」「`--purge-data` 开/关」四种详情文案；实际删除行为与 `purge_files()` 逻辑不变，全套测试绿，无新依赖。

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

- 阶段：review → qa
- 结论：review APPROVE（建议），无 Blocker、无建议修；PR #14 head `92b26a7b`（base `sync/v0.4.2`），review `6434447544` COMMENTED、0 inline 线程，review-gate 0 unresolved pass
- 改动面：2 文件 +135/−1；只改 purge 步骤详情文案与驱动测试，未动 `purge_files()`/真实删除逻辑、UI 与原型、无新依赖、无票面文件、无 scope creep
- 验证：隔离 worktree @ `92b26a7b` install-stack 240/0、delivery 16/0、test_http 45 OK、test_state 43/0（与 worker 回报一致）；反证 ×3 承重：详情回退旧固定串恰 14 红、去嵌套数据保留守卫恰 2 红、外部数据不标删除恰 2 红，均恢复复绿
- 线程：PR #14 reviews 1 COMMENTED / comments 0 / unresolved threads 0 / CI checks 0（head 复测留 merge-butler）
- 风险：无 P0/P1/P2；票面 #4 字面「数据目录不在本栈内标保留」与 `purge_files()` 实际删除外部数据不一致，实现据实标「删除（路径）」有测试钉住、已记入 Worker Report risks，建议后续改票措辞（不阻塞本 MR）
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
