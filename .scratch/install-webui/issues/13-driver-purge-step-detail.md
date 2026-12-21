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

**MR:**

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

- 待收口：自 claim 未拿到轮次（锁被另一活跃 session 持有，不重复开工）；worker 13 回报 `status: done`，`MR: https://github.com/ftlgithub/nanobot/pull/14`，待下一轮 SCAN 对账接手（2026-12-21）。
