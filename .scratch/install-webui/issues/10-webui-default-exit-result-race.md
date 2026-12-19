# 10: 修复默认无 `--keep-alive` 时的结果屏竞态

**What to build:** 修复 07 QA 发现的 P2：未加 `--keep-alive` 时任务结束服务自动退出，浏览器偶发停在「安装完成」结果屏，点「下载报告」「查看完整日志」报错（服务已退出）；按 spec Test Plan，此时应显示「安装向导已关闭」。根因方向：`packaging/webui/app/app.js` 的 `pollOnce` 在服务关闭前拿到 succeeded 终态后 `stopPolling()`，未继续感知服务生命周期。修复后默认退出与服务保持两种路径都要稳定。

**Blocked by:** 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/10-webui-default-exit-result-race

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 未加 `--keep-alive` 时任务结束服务退出后，页面稳定显示「安装向导已关闭」，不停留在结果屏，也不保留对已退出服务的操作入口（下载报告/完整日志/复制/退出服务）。
- [ ] `pollOnce` / 轮询在拿到终态后仍能正确感知服务退出并切换关闭页（不靠偶发时序）；重复多轮稳定通过。
- [ ] `--keep-alive` 下结果屏功能不回归（退出码/服务地址/扩展值/转写 JSON、复制、下载报告、完整日志、退出服务）。
- [ ] 补可重复回归测试覆盖默认无 `--keep-alive` 的退出路径；相关前端/HTTP 测试全绿，无新增依赖/外链/内联脚本。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 07 的其它结果页/执行屏功能改动（已 ready-to-merge）。
- 卸载任务（08）与安装脚本步骤逻辑。

## 风险

- 只改前端竞态/关闭页判定，不改服务端退出协议与安装驱动；需保留 `--keep-alive` 行为。
- QA 证据：`~/.orca/bots/qa-butler/evidence/qa-iw07-07dcb7909/ui-probe.log`、`08b-default-stale-result-broken-actions.png`（07 head `07dcb7909`）。
