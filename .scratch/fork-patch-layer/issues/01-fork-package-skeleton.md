# 01 — 建立 `nanobot/fork/` 包骨架 + git rerere 配置

**What to build:** fork 的本地修改开始有统一的"家"——`nanobot/fork/` 包可被 `import nanobot.fork` 且不报错；`git rerere` 已启用以自动复用历史冲突解决方案。这是后续所有抽离工作的地基。

**Blocked by:** None — can start immediately

**Surface:** backend

**Design:** `.scratch/fork-patch-layer/design-contract.md @ 4112f98dc`

**模块:** `nanobot/fork/`

**测试 seam:** `python -c "import nanobot.fork"` 成功且公共导出（`parse_nav_marker`、`mask_llm_error` 等）可解析；`git config rerere.enabled` 返回 `true`；`ruff check nanobot/fork/` 无错误。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/01-fork-package-skeleton

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/15 head `5cb1bac3a`（base `sync/v0.4.2`）

- [x] 创建 `nanobot/fork/__init__.py`，导出占位公共 API（`parse_nav_marker`、`mask_llm_error` 先声明为待实现占位）
- [x] 创建空模块 `nanobot/fork/navigation.py`、`llm_error.py`、`cors.py`、`user_session.py`（可先空文件或 docstring）
- [x] `git config rerere.enabled true` 已生效（`git config rerere.enabled` 返回 true）
- [x] `python -c "import nanobot.fork"` 无报错
- [x] ruff 对 `nanobot/fork/` 无错误

## Owner 裁定

- 2026-12-21，owner（经 chief 聊天转达）：本票 **Surface=backend**、无 UI 设计（后端无 UI 设计，故无 UI 原型）。
- Design 门禁要求 `**Design:** <path> @ <sha>` 且拒绝 `n/a`：按 backend 补最小后端设计契约 `.scratch/fork-patch-layer/design-contract.md @ 4112f98dc`，票面 `**Design:**` 指向该产物；不新增 UI 设计、不改需求/验收/Blocked by。

## 交接

- 阶段：dev → review
- 结论：worker 完成，PR #15 已开（head `5cb1bac3a`，base `sync/v0.4.2`）；`nanobot/fork/__init__.py` 导出 `parse_nav_marker`/`mask_llm_error`，补 `cors.py`、`user_session.py` 骨架与 `tests/fork/test_package.py`，`rerere.enabled=true`
- 验证：tests/fork/ 37 passed、import/exports OK、ruff check nanobot/fork/ clean；全量 pytest 2 failed / 12183 passed / 9 errors 均为既有环境问题
- 遗留：`docs/fork-integration.md` 旧说明及 `get_user_map`/CORS/`FORK-HOOK` 由后续票 04–06 收口
- 线程：PR #15 reviewThreads 0、reviews 0
- 链接：https://github.com/ftlgithub/nanobot/pull/15

## Worker Report

status: done
branch: feat/01-fork-package-skeleton
mr: https://github.com/ftlgithub/nanobot/pull/15
tests: tests/fork/ 37 passed; python -c "import nanobot.fork" OK with exports parse_nav_marker/mask_llm_error; git config rerere.enabled=true; ruff check nanobot/fork/ clean; full pytest -q -n 4 --dist loadfile: 2 failed, 12183 passed, 78 skipped, 9 errors (pre-existing env: codex timeout 45 vs 90, benchmark no uv.lock, tui_wheels .gitkeep x8, third-party linkpreview tests shadow x1; after removing linkpreview tests dir test_fork_navigation_dispatch.py = 3 passed)
acceptance: [x] nanobot/fork/__init__.py re-exports parse_nav_marker + mask_llm_error; [x] navigation.py/llm_error.py already existed in base, added cors.py/user_session.py docstring skeletons; [x] git config rerere.enabled=true; [x] python -c "import nanobot.fork" succeeds; [x] ruff check nanobot/fork/ clean
risks: docs/fork-integration.md still says __init__.py has no public re-exports and cors.py/user_session.py were removed for v0.4.2; ticket 06 should reconcile docs. Design contract §1 lists get_user_map/CORS_ALLOW_ALL/cors_header as __init__ exports, left to tickets 04/05 per ticket-01 scope.
questions: none
tdd: tests/fork/test_package.py first failed with AttributeError for nanobot.fork.parse_nav_marker/mask_llm_error and ModuleNotFoundError for nanobot.fork.cors; after re-exports + skeleton modules tests/fork/ = 37 passed and import/ruff/rerere seams pass.
design-delta: 通过 — §1 __init__.py re-export parse_nav_marker/mask_llm_error, navigation.py/llm_error.py 既有实现未改, cors.py/user_session.py 按票面建空骨架（公开 API 留给票 04/05）; 通过 — §2 parse_nav_marker/mask_llm_error 契约经既有测试与包级导出验证; 未覆盖 — §2 其余 get_user_map/cors_header、§3 FORK-HOOK、§4 全量基线（属后续票/既有环境失败）; 通过 — §5 无新依赖、未改行为。
