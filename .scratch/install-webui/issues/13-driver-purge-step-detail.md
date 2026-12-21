# 13: 卸载 purge 步骤详情按实际卸载选择列目录（P3）

**What to build:** 修卸载执行屏的 purge 步骤详情：现在它固定打印「程序目录：PREFIX、TTS_DIR、STT_DIR、ASR_DIR」，与用户本次实际选择无关——真机只卸载网关、保留 TTS/STT/ASR 时，详情仍列出全部四个目录，误导操作员以为会被删掉。改为按本次实际删除范围列出目录：只出现所选且已安装组件的目录，被 `--keep` 或未安装的组件不出现；`--purge-data` 且数据目录属于本栈时一并列出数据目录并标「删除」，否则标「保留」。只改步骤详情文案，不动真实删除逻辑。

**Blocked by:** None (can start immediately；04 已 done，`UNINSTALL_PURGE` 与 purge 步骤已在主线)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/13-driver-purge-step-detail

> 🟡
**Status:** in-progress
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

## 交接

- 已收口（SCAN 对账）：worker 13（dispatch `ctx_58f89017355e`）回报 `status: done`，branch `feat/13-driver-purge-step-detail`，PR #14 已开（head `92b26a7be`，base `sync/v0.4.2`）。原待收口记录：自 claim 未拿到轮次（锁被另一活跃 session 持有），下一轮 SCAN 对账接手。
- 测试：install-stack PASS=240 FAIL=0；delivery PASS=16 FAIL=0；webui test_http 45 OK；test_state 43 pass。
- review threads：PR #14 无 review、无未 resolve thread。
- 说明（交 review 判定）：数据目录在 PREFIX 外且 `--purge-data` 时 `purge_files()` 实际会删除该目录，详情据实标「删除」并给路径（与票面验收字面「数据目录不在本栈内时标保留」不同），已记入 Worker Report risks。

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
