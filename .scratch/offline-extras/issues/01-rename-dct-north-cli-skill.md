# 01 — skill 改名对齐：`dct-north-cli` → `cli-app-dct-north-cli`

**What to build:** 开发机上该 CLI skill 的名称与产品约定（`_skill_name()` 产出的 `cli-app-*`）对齐，从而与已有的 `cli-app-chart`、`cli-app-cli-anything-asset-historical-data` 一致；extras 打包将以此新名为准。

**Blocked by:** None — can start immediately

**Surface:** backend

**Design:** `.scratch/offline-extras/design-contract.md @ 4112f98dc`

**模块:** n/a（开发机 workspace skill 目录改名；仓库内无对应模块，extras 资产已在 `packaging/extras/assets/skills/`）

**测试 seam:** `SkillsLoader(workspace).list_skills()` 含 `cli-app-dct-north-cli` 且无 `dct-north-cli` 重复条目；`run_cli_app(name="dct-north-cli")` 仍可调用（app 名不变）。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/01-rename-dct-north-cli-skill

> 🟡
**Status:** in-progress
**Assignee:** @me

- [ ] 目录改名：`<workspace>/skills/dct-north-cli/` → `<workspace>/skills/cli-app-dct-north-cli/`
- [ ] 同步改 SKILL.md 的 `name:` 字段为 `cli-app-dct-north-cli`
- [ ] `SkillsLoader(workspace).list_skills()` 显示 `cli-app-dct-north-cli`，且**无重复条目**、无残留 `dct-north-cli`
- [ ] 确认无引用断裂：全库无 `$dct-north-cli` 形式引用；`run_cli_app(name="dct-north-cli")` 仍正常（app 名不变，仅 skill 名变）
- [ ] 注意：gitlab 仓库 `cloud-ops/dct-north-cli` **不改**（仓库未打包/暴露 SKILL.md 给 nanobot，改名对其无影响）

## Owner 裁定

- 2026-12-21，owner（经 chief 聊天转达）：本票 **Surface=backend**、无 UI 设计（后端无 UI 设计，故无 UI 原型）。
- Design 门禁要求 `**Design:** <path> @ <sha>` 且拒绝 `n/a`：按 backend 补最小后端设计契约 `.scratch/offline-extras/design-contract.md @ 4112f98dc`，票面 `**Design:**` 指向该产物；不新增 UI 设计、不改需求/验收/Blocked by。

## 交接

- 阶段：spec → human
- 结论：转 `needs-decision`。退回原因：Design 门禁——票面与 `.scratch/offline-extras/spec.md` 均无 `**Surface:**` / `**Design:**`（提交 9cc432f4d）。
- 分诊：无模糊验收词（目录改名、`SkillsLoader.list_skills()` 输出、`run_cli_app` 调用均为可观测判定）、`Blocked by: None` 正确、范围为单一改名行为，不属可自动补的三类；票面无 `## Owner 裁定` 段，不适用「已裁定待 Spec 补产物」例外。
- 需要谁定：请 owner 在票面写 `## Owner 裁定`，裁定本票 Surface（建议 `backend`）与 Design（`backend` → `n/a`；`ui` → 指定已冻结设计产物 `<path> @ <sha>` 并批准）。
- 后续：裁定后由 Spec 补票面与 `.scratch/offline-extras/spec.md` 的 Surface/Design 章节，过 Design 门禁后回 `ready-for-agent`。
