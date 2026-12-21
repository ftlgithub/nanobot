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

- [ ] 创建 `nanobot/fork/__init__.py`，导出占位公共 API（`parse_nav_marker`、`mask_llm_error` 先声明为待实现占位）
- [ ] 创建空模块 `nanobot/fork/navigation.py`、`llm_error.py`、`cors.py`、`user_session.py`（可先空文件或 docstring）
- [ ] `git config rerere.enabled true` 已生效（`git config rerere.enabled` 返回 true）
- [ ] `python -c "import nanobot.fork"` 无报错
- [ ] ruff 对 `nanobot/fork/` 无错误

## Owner 裁定

- 2026-12-21，owner（经 chief 聊天转达）：本票 **Surface=backend**、无 UI 设计（后端无 UI 设计，故无 UI 原型）。
- Design 门禁要求 `**Design:** <path> @ <sha>` 且拒绝 `n/a`：按 backend 补最小后端设计契约 `.scratch/fork-patch-layer/design-contract.md @ 4112f98dc`，票面 `**Design:**` 指向该产物；不新增 UI 设计、不改需求/验收/Blocked by。

## 交接

- 阶段：spec → human
- 结论：转 `needs-decision`。退回原因：Design 门禁——票面与 `.scratch/fork-patch-layer/spec.md` 均缺 `**Surface:**` / `**Design:**`（提交 ec4d40291）。
- 分诊：无模糊验收词、`Blocked by: None` 正确、范围未跨独立验收行为，不属可自动补的三类；票面无 `## Owner 裁定` 段，不适用「已裁定待 Spec 补产物」例外。
- 需要谁定：请 owner 在票面写 `## Owner 裁定`，裁定本票 Surface（`backend` 或 `ui`）与 Design（`backend` → `n/a`；`ui` → 指定已冻结设计产物 `<path> @ <sha>` 并批准）。
- 后续：裁定后由 Spec 补票面与 spec 的 Surface/Design，过 Design 门禁后回 `ready-for-agent`。
