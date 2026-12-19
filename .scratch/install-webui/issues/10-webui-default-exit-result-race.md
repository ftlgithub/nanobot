# 10: 修复默认无 `--keep-alive` 时的结果屏竞态

**What to build:** 修复 07 QA 发现的 P2：未加 `--keep-alive` 时任务结束服务自动退出，浏览器偶发停在「安装完成」结果屏，点「下载报告」「查看完整日志」报错（服务已退出）；按 spec Test Plan，此时应显示「安装向导已关闭」。根因方向：`packaging/webui/app/app.js` 的 `pollOnce` 在服务关闭前拿到 succeeded 终态后 `stopPolling()`，未继续感知服务生命周期。修复后默认退出与服务保持两种路径都要稳定。

**Blocked by:** 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/10-webui-default-exit-result-race

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/9

- [x] 未加 `--keep-alive` 时任务结束服务退出后，页面稳定显示「安装向导已关闭」，不停留在结果屏，也不保留对已退出服务的操作入口（下载报告/完整日志/复制/退出服务）。
- [x] `pollOnce` / 轮询在拿到终态后仍能正确感知服务退出并切换关闭页（不靠偶发时序）；重复多轮稳定通过。
- [x] `--keep-alive` 下结果屏功能不回归（退出码/服务地址/扩展值/转写 JSON、复制、下载报告、完整日志、退出服务）。
- [x] 补可重复回归测试覆盖默认无 `--keep-alive` 的退出路径；相关前端/HTTP 测试全绿，无新增依赖/外链/内联脚本。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 07 的其它结果页/执行屏功能改动（已 ready-to-merge）。
- 卸载任务（08）与安装脚本步骤逻辑。

## 风险

- 只改前端竞态/关闭页判定，不改服务端退出协议与安装驱动；需保留 `--keep-alive` 行为。
- QA 证据：`~/.orca/bots/qa-butler/evidence/qa-iw07-07dcb7909/ui-probe.log`、`08b-default-stale-result-broken-actions.png`（07 head `07dcb7909`）。

## Review Digest
- 改动面：`packaging/webui/app/app.js`（+24/−7：终态后持续轮询 + 关闭页清错 + 下载报告 fetch 失败转关闭页）、`packaging/webui/tests/test_state.mjs`（+272/−3：4 条生命周期/DOM 接线用例）
- 风险点：结果屏竞态、服务退出感知（status 0）、`--keep-alive` 不回归
- 建议先测：默认无 `--keep-alive` 服务退出 → 关闭页「安装向导已关闭」且无按钮/摘要/错误；刷新直达结果屏后退出；结果屏点下载报告（服务已退出）；`--keep-alive` 完整日志不被轮询重渲染、退出服务正常关闭
- 已知未覆盖：`app.js:129` 的 `clearError()` 无测试钉住（删掉仍 27/27）；未覆盖「先弹动作错误横幅、随后轮询感知退出」的 stale-error 路径（Nit，不阻塞）
- 验证：node 27/27；python 3.12/3.11 各 34/34；反证 ×3 承重 + `clearError` 0 红；试并 base 零冲突；review `6425318281` COMMENTED、0 inline
- QA 建议：full（非测试 1 文件 31 行 > T0 的 ≤30 行；行为性竞态修复）

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，4/4）→ ready-to-merge
- head：`474a541f3`（PR #9，base `sync/v0.4.2`；2 文件 +296/−10，非测试 1 文件 31 行；交接 `QA: full`）
- 独立复测：隔离 worktree `node --test test_state.mjs` 27/27；`unittest` 34/34（py3.11/3.12；py3.9 既有 hostile-JSON 1 红）；真实服务+自有桩 driver 的 Chrome headless UI 探针 20/20（默认无 `--keep-alive` 5 轮全稳定关闭；`--keep-alive` 结果屏全功能；死服务点下载报告/陈旧错误横幅/刷新直达结果后退出均转关闭页）；反证 4 针承重（CP-A 2 红 + 探针 2/6 卡结果屏；CP-B 红 + 探针红；CP-C dev 0 红 + 探针红；CP-D 红 + 探针红）
- 硬校验：PR #9 `OPEN / MERGEABLE / CLEAN`，head `474a541f3`，review threads 0 / comments 0 / reviews 1 COMMENTED / checks 0（GitHub GraphQL+REST 独立回读）；`git ls-remote` head 一致；改动仅 `app.js`+`test_state.mjs`，无新依赖/外链/内联脚本
- 遗留风险：见 `## QA Evidence`，无 P0/P1/P2；P3=dev 单测缺 `clearError` 钉子 / 本机 py3.9 既有 hostile-JSON 差异 / 未在真机真实驱动与非 headless 浏览器验
- 链接：https://github.com/ftlgithub/nanobot/pull/9 / spec `.scratch/install-webui/spec.md` / 证据 `~/.orca/bots/qa-butler/evidence/qa-iw10-474a541f3/`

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

## QA Evidence

- run 1797702474 · head `474a541f3` · 2026-12-20 01:58 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #9 2 文件 +296/−10；非测试 1 文件 31 行；交接 `QA: full`）
- MR：https://github.com/ftlgithub/nanobot/pull/9 `OPEN / MERGEABLE / CLEAN`，head `474a541f3`，base `sync/v0.4.2`；review threads 0 / comments 0 / reviews 1 COMMENTED / checks 0（GraphQL 独立回读；`git ls-remote` head 一致）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 默认无 `--keep-alive` 任务结束服务退出后稳定显示「安装向导已关闭」，不停留结果屏、无操作入口 | ✅ | Chrome headless 真实服务+自有桩：5/5 轮 rc0、driver 回收、关闭页稳定无按钮/摘要/错误（其中 2 轮先见「安装完成」再切关闭页）；`01-default-exit-closed.png` |
| 2 | `pollOnce`/轮询拿到终态后仍感知服务退出，不靠偶发时序；多轮稳定 | ✅ | 默认退出 5 轮全过；刷新直达结果屏后仍轮询并在退出时切关闭页（`06-refresh-result-closed.png`）；死服务点「下载报告」直接转关闭页且无错误横幅（`04-stale-report-click-closed.png`）；陈旧错误横幅在关闭页清除（`05-stale-error-cleared.png`） |
| 3 | `--keep-alive` 结果屏功能不回归（退出码/地址/扩展值/转写 JSON、复制、下载、完整日志、退出服务） | ✅ | 20/20 探针：退出码 0/4 服务地址/3 扩展值/转写 JSON 转义；复制写 clipboard 精确值；下载报告字节=服务器文件；完整日志 78 行含恶意文本为纯文本且轮询不重渲染；退出服务→关闭页+rc0+driver 回收（`02-result.png`/`03-result-full-log.png`） |
| 4 | 补可重复回归测试；相关前端/HTTP 测试全绿；无新增依赖/外链/内联脚本 | ✅ | `node --test test_state.mjs` 27/27；`unittest` 34/34（py3.12/3.11）；diff 仅 `app.js`+`test_state.mjs`，无新 import/依赖/外链/内联脚本；反证 4 针承重（见下） |

### 反证（定向回退后）
- CP-A 终态分支 `schedulePoll()`→`stopPolling()`：dev 2 红（test 23/26）；独立探针 2/6 轮卡在结果屏（server rc0 已退、按钮仍在）`cpA-node.log`/`cpA-probe.log`
- CP-B `downloadReport` fetch catch 改 `showError`：dev test 25 红；独立探针捕获瞬时「下载报告失败」横幅 `cpB-node.log`/`cpB-probe.log`
- CP-C `showFatal` 删 `clearError()`：dev 27/27 不红（证实 Review Nit）；独立探针捕获关闭页残留错误横幅 `cpC-node.log`/`cpC-probe.log`
- CP-D `loadState` 去结果屏轮询：dev test 24 红；独立探针刷新结果屏后不轮询、不关闭 `cpD-node.log`/`cpD-probe.log`

### 遗留风险 / 未覆盖
- **P3**：dev 单测未钉 `showFatal` 的 `clearError()`（CP-C dev 0 红）；独立浏览器探针已覆盖并通过。
- **P3**：本机系统 `python3` 3.9.6 跑 `unittest` 有 1 条既有 hostile-JSON 用例红（`bad_field`≠`bad_json`），py3.11/3.12 全绿，非本票改动。
- 未在 Kylin 真机/真实 `install-stack.sh` 驱动、非 headless 浏览器/真实弱网验（真机验收归 09）；本机无 `gh`，PR 元数据/线程用 GitHub GraphQL/REST 独立回读。

### 证据
- `~/.orca/bots/qa-butler/evidence/qa-iw10-474a541f3/`：`ui-probe.log`+`ui-probe-results.json`（20/20）、`state-node.log`（27/27）、`unittest-python3.12.log`/`unittest-python3.11.log`（34/34）、`qa10_ui_probe.mjs`/`qa_stub.py`、截图 `01`–`06`、反证 `cpA`–`cpD` 日志、`pr9-graphql.json`/`pr9.diff`
- 隔离 worktree `.qa-nanobot-iw10-474a541f3`（head `474a541f3`）

## Outcome

MR !9 merged at 6c9eff16 into sync/v0.4.2; tests on clean worktree at head 474a541f and merge commit: node --test packaging/webui/tests/test_state.mjs 27/27 PASS; python3.11 -m unittest discover -s packaging/webui/tests -p test_*.py 34/34 OK. GATE OK; MR note issuecomment-7872071323.
