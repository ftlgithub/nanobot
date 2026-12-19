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

**MR:** https://github.com/ftlgithub/nanobot/pull/9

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

## 交接

- 阶段：dev → review
- 结论：worker 回报 done，PR #9 已开（base `sync/v0.4.2`，head `474a541f3`）
- 改动面：`packaging/webui/app/app.js`（+24/−7）、`packaging/webui/tests/test_state.mjs`（+272/−3），均在票面模块内
- 验证：node 27/27、HTTP 34/34（Python 3.12/3.11）、Chrome headless 探针 40/40（默认退出 4/4 轮、`--keep-alive` 不回归）
- 线程：PR #9 review threads 0 / comments 0 / reviews 0
- 风险：07 QA 原探针固定 4.2s 快照与退出时序竞态；改为等服务退出后断言关闭页后 4/4 轮稳定
- 链接：https://github.com/ftlgithub/nanobot/pull/9

## Worker Report

status: done
branch: feat/10-webui-default-exit-result-race
mr: https://github.com/ftlgithub/nanobot/pull/9 (base sync/v0.4.2)
tests: node --test packaging/webui/tests/test_state.mjs 27/27 pass; python3.12 -m unittest discover -s packaging/webui/tests -p 'test_*.py' 34/34 OK; python3.11 同命令 34/34 OK; Chrome headless QA 浏览器探针 40/40 pass
acceptance: 4/4 通过 - 默认无 --keep-alive 服务退出后稳定显示「安装向导已关闭」且无结果屏操作入口/残留错误；终态后持续轮询感知服务退出（3 轮重复回归）；--keep-alive 结果屏功能不回归；补可重复回归测试且无新增依赖/外链/内联脚本
risks: 07 QA 原探针在固定 4.2s 快照页面后才等待服务退出（实测服务退出约 4.24-4.31s），页面在服务退出后约 110ms 内切到关闭页；改为等服务退出后断言关闭页的探针 4/4 轮稳定通过。--keep-alive 结果屏保留 250ms 生命周期轮询，点退出服务后停止。
questions: none
poteto: poteto-mode, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: §1 复用映射 通过（关闭页沿用既有 .card/.h2/.hint，结果屏未改动）；§2 新增清单 通过（0 新组件/0 token/0 依赖）；§3 视觉变更点 通过（未改视觉）；§4 状态覆盖 通过（服务退出→安装向导已关闭，无 stale actions）；§5 响应式与离线 通过（无改动，自包含扫描通过）
