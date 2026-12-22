# 03: fork_chat 继承归属与网关启动陈旧映射清理

**What to build:** 补齐两处归属生命周期：WebUI `fork_chat` 成功创建新会话后读取源会话 owner，若源会话有映射则把新会话关联到同一 `user_id`，源无映射则新会话也不映射（不按请求者绑定）；网关启动 GC 必须落在 `nanobot/cli/gateway_runtime.py` 启动 `run()` 中 `await recovery.scan()` 之后，并先调用 `ensure_webui_session_archives(session_manager.state)`（完成 WebUI 归档导入并返回 archived_keys）再执行；有效键集合取此时 `session_manager.state` 中全部持久会话键（含已归档会话、含旧映射数据导入后的现存会话，不含瞬态临时会话），清理映射里的陈旧项并持久化；不得使用启动前/归档导入前快照，GC 出现异常只记录告警、不阻止网关启动。

**Blocked by:** 01 — 用户↔会话映射模块；02 — 网关会话隔离挂点

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/forking.py`、`nanobot/webui/inbound_commands.py`、`nanobot/cli/gateway_runtime.py`、`nanobot/webui/gateway_services.py`、`tests/webui/test_forking.py`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有 `fork_chat` 处理器测试（`tests/webui/test_forking.py`）与映射模块 GC 单测 + 网关启动流程调用点集成（临时 data_dir 预置陈旧映射与真实会话）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/03-fork-inherit-and-startup-gc

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/21 (head 2f4c9b8e6, base sync/v0.4.2 @ 874896220；返工已把 base 合入本分支，解掉 `test_user_session_isolation.py` add/add 冲突)

- [x] 源会话映射到 `user-a` 时，由 `user-a` 或 `user-b` 发起 `fork_chat`：新会话映射到 `user-a`，`/api/sessions?user_id=user-a` 可见、`user-b` 不可见。
- [x] 源会话无映射时 `fork_chat` 的新会话保持无映射（legacy），不因请求者带 `user_id` 而绑定到请求者。
- [x] fork 后源会话归属不变；删除 fork 出的新会话只清理新会话映射，不影响源会话映射。
- [x] GC 落点正确：在 `nanobot/cli/gateway_runtime.py` `run()` 的 `await recovery.scan()` 之后调用 `ensure_webui_session_archives(session_manager.state)` 完成归档导入，再以此时 `session_manager.state` 全部持久会话键（有效集取自导入/恢复后的现存键，不含瞬态临时会话）调用映射 GC；不得使用启动前/归档前快照。
- [x] 预置一个已归档会话映射、一个普通现存会话映射、一个已不存在的陈旧键后启动：已归档会话与现存会话的映射都保留（未因启动前快照误删归档会话），只有陈旧键被清理并持久化到映射文件。
- [x] GC 失败（映射文件不可写/模块异常）只记录告警，不阻止网关启动与其它启动步骤。
- [x] 新增/更新 `tests/webui/test_forking.py` 与 `tests/webui/test_user_session_isolation.py` 用例，既有 fork 与 WebUI 测试全绿。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 映射模块本身的存储/迁移/过滤实现（01）。
- `new_chat` 关联、列表过滤、删除清理挂点（02）。
- 文档更新与网关侧跨用户 e2e（04）；交付重出（05，hold）。

## 风险

- fork 继承必须发生在会话创建成功之后、且不得改变现有 `attached`/`session_updated` 事件顺序与失败路径（源无效/fork 失败时不写映射）。
- 启动 GC 必须排在 `ensure_webui_session_archives(session_manager.state)`（归档导入）与 `recovery.scan()` 之后，有效键取导入/恢复后 `session_manager.state` 的全部持久会话键（含已归档会话）；若用启动前快照会误删已归档会话映射。GC 必须对异常 fail-open（保留映射、只告警），不阻止启动。
- `new_temporary_chat` 的瞬态会话不在持久会话库中，不得被写入映射也不参与 GC 有效键集合（与 02 的临时会话测试协同）。

## Review Digest
- 改动面：forking.py:105-109 源 owner 继承、gateway_services.py:189-206 prune_user_session_map、gateway_runtime.py:929 启动调用；PR #21 head `2f4c9b8e6`（base `874896220`，5 文件 +290/−1，生产 3 文件 +32）
- 建议结论：APPROVE（建议），增量复评 review `6454165147` COMMENTED @ `2f4c9b8e6`（上轮 `6453486401` @ `9ca7d8a37`）；7/7 验收逐条通过，无 Blocker
- 增量核验：5 个 PR 文件在 `9ca7d8a37..2f4c9b8e6` 零差异，仅合入 base 解 add/add 冲突；两侧测试全留（10+5=15 无丢失）
- 风险点：fork 映射写入在 try/except 外（01 已知 Nit，启动 GC 兜底）；启动 GC 调用点无仓内集成断言
- 反证：沿用上轮（去继承→2 红、去 gc→1 红，恢复复绿）；归档导入先于取键顺序未由用例钉住（防御性写法）
- 建议先测：跨用户 fork 可见性、归档/现存映射保留与陈旧键清理、映射不可写时启动不阻断
- 已知未覆盖：gateway_runtime.py:929 调用点无集成断言
- 复测：隔离 worktree focused 31/31、`pytest tests/webui tests/fork -q` 1143 passed/1 skipped；QA 建议 full（非测试 3 文件 +32 行 > T0，敏感面；无 CI，merge-butler head 复测）

## QA Evidence

- run 1797922051 · head `2f4c9b8e6`（返工解冲突后）· 2026-12-22 14:48 · 上轮 run 1797916642 @ `9ca7d8a37`

**结论：** PASS_WITH_RISK（delta 复验；上轮 full 7/7 PASS）
**范围：** full（`qa-tier.sh suggest` → T1（review_suggest=full、非测试 3 文件 32 行、ci_unknown）；交接 `- QA: full` + review 建议 full → 只升不降取 full；3600s 预算 elapsed 308s，未升档）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 源属 `user-a`，`user-a`/`user-b` fork → 新会话映射 `user-a`；`user-a` 可见、`user-b` 不可见 | ✅ | probe A1–A6（head）：请求者 `user-b` 时 fork owner=`user-a`，映射 `{src:user-a,fork:user-a}`，`filter_sessions` `user-a`=2 / `user-b`=0；仓内 `test_fork_chat_inherits_source_owner_not_requester` |
| 2 | 源无映射时 fork 保持无映射，不按请求者绑定 | ✅ | probe B1/B2：`user_id=user-a` 请求、fork owner=None、双方可见；`test_fork_chat_from_unmapped_source_ignores_requester` |
| 3 | fork 后源归属不变；删 fork 只清新会话映射 | ✅ | probe A4；仓内 `test_delete_forked_chat_clears_only_fork_mapping`；fork 失败不写映射（probe C，`test_fork_chat_failure_writes_no_mapping`） |
| 4 | GC 在 `run()` 的 `await recovery.scan()` 之后，先 `ensure_webui_session_archives(session_manager.state)` 再取当前 state 键；不用启动前快照 | ✅ | AST F1–F8：`recovery.scan()` L928 → `prune_user_session_map` L930（同在 run() try 内）；prune 体 L202 `ensure_webui_session_archives` → L203 `list_sessions` → L204 `gc`；probe D1 实测调用顺序，D4 启动后再加会话仍保留 |
| 5 | 预置归档+现存+陈旧键 → 归档/现存保留、只清陈旧并落盘 | ✅ | probe D2/D3：映射变 `{archived, live}→user-a`、`archived_keys==[archived]`；`test_startup_gc_prunes_stale_mappings_after_archive_import` |
| 6 | GC 失败只告警、不阻断启动 | ✅ | probe E1–E6（`list_sessions` 抛错 / 归档损坏 / 映射目录只读：不抛出、告警一次、映射不变）；`test_startup_gc_failure_keeps_map_and_does_not_block` |
| 7 | 新增/更新两个测试文件，既有 fork 与 WebUI 测试全绿 | ✅ | 聚焦 31 passed（head 与合并树）；`pytest tests/webui tests/fork -q` 1143 passed / 1 skipped（head 与合并树）；`tests/cli/test_commands.py`+`test_gateway_runtime.py` 173 passed / 1 skipped；ruff 全过 |

**返工 delta 核验（本轮重点）：** `git diff 9ca7d8a37..pr/21 -- nanobot/ tests/webui` **为空** —— 生产 3 文件与两个测试文件逐字节等同已 PASS 的头；PR vs base 仍 5 文件 `+290/−1`。add/add 冲突按「两侧全留」解：`test_user_session_isolation.py` 10→15（+5，0 丢失）、`test_forking.py` 5→8（+3，0 丢失）。`git merge-tree origin/sync/v0.4.2 pr/21` 无冲突；真实合并 `3be2b0d29`（tree `a3a441c8e` 与 merge-tree 一致）后全量套件 + probe 全绿 → 当前 base `146a79aeb` 下可直接单并、不再 stacked。

**补充核验：** GC 与 WebUI API 用同一映射实例（probe G1）；瞬态会话不进有效集，指向它的映射会被清（X2）；空映射启动不创建映射文件（X1）。

**证据**（`~/.orca/bots/qa-butler/evidence/nanobot-03-2f4c9b8e6/`）：`SUMMARY.md`、`focused-head.log`、`webui-fork-head.log`、`webui-fork-merge.log`、`cli-head.log`、`probe-head.log`、`probe-merge.log`（各 30/30）、`probe-exploratory.log`（2/2）、`probe-exploratory.py`、`pr-delta.txt`、`testcase-preservation.txt`；上轮 full 证据 `../nanobot-03/`。

**PR 核对：** `git ls-remote` 的 `refs/pull/21/head` 与分支头均为 `2f4c9b8e61…`，与票面一致；本机 `gh` 未登录、仓库无 CI，`mergeable` 以 merge-tree + 真实合并 + 合并树全绿替代；未独立回读 review thread（上轮 review `6454165147` 无未解决线程，本轮 delta 无代码改动）。

**遗留风险（非阻塞，沿用上轮）：** fork 的 `associate` 未包 try/except（01 已知 Nit，`_save_locked` 已吞 OSError，极端编码异常会在 fork 提交后外抛）；启动 GC 调用点无仓内集成断言（本次以 AST + probe 覆盖）；归档导入早于取键的顺序未由仓内用例钉住（probe D1 已钉住）；无 CI。

## 交接
- 返工（2026-12-22 13:58）：GATE FAIL `mr-mergeable`（add/add 冲突）→ 把 `origin/sync/v0.4.2 @ 874896220` 合入分支，冲突仅 `tests/webui/test_user_session_isolation.py` 两侧追加用例，按两侧全留解；head `2f4c9b8e6`
- QA 复验（2026-12-22 14:48，run 1797922051）：返工 delta `git diff 9ca7d8a37..pr/21 -- nanobot/ tests/webui` 为空（行为未变）；聚焦 31/31、`pytest tests/webui tests/fork -q` 1143 passed / 1 skipped、cli 173 passed / 1 skipped、独立 probe 30/30（head 与合并树）、探索性 2/2、ruff 全过 → **PASS_WITH_RISK full 7/7**
- 阶段：merge → done
- 测试：隔离 worktree `/Users/ftl/.qa-nanobot-usi03-2f4c9b8e6` @ `2f4c9b8e6`；合并验证 `git merge-tree origin/sync/v0.4.2 pr/21` 无冲突，真实合并 `3be2b0d29`（tree `a3a441c8e`）全量套件 + probe 全绿
- 合并顺序：独立 PR；base 已前进到 `origin/sync/v0.4.2 146a79aeb`（head 不是 base 祖先，但合并无冲突、合并树全绿），可直接单并
- 关注点：7/7 验收通过；不阻塞项见 Review Digest / QA Evidence 遗留风险（启动 GC 调用点无仓内集成断言、fork associate 异常未包裹、归档导入顺序未钉住）
- 证据：`~/.orca/bots/qa-butler/evidence/nanobot-03-2f4c9b8e6/SUMMARY.md`（本轮）、`evidence/nanobot-03/SUMMARY.md`（上轮 full）
- QA: full

## Worker Report

status: done — implemented ticket 03 (fork ownership inheritance + startup stale-map GC); PR #21 open, awaiting review and merge
branch: feat/03-fork-inherit-and-startup-gc (head 9ca7d8a37; stacked on ticket 02 branch / PR #20)
mr: https://github.com/ftlgithub/nanobot/pull/21 (base sync/v0.4.2)
tests: pytest tests/webui tests/fork -q -> 1143 passed, 1 skipped; focused test_forking.py + test_user_session_isolation.py -> 31 passed; tests/cli/test_commands.py + test_gateway_runtime.py + test_update_profiles.py -> 189 passed, 1 skipped; full pytest -q -n 4 --dist loadfile -> 11541 passed, 111 skipped, 6 failed, 8 errors, all reproducing on the untouched 02 worktree (missing telegram/slack/matrix deps, codex HTTP metadata timing, uv.lock absent for benchmark, tracked TUI wheel fixture errors); ruff clean on touched files
acceptance: fork inherits source owner for user-a/user-b requesters and unmapped source stays legacy; source ownership unchanged; deleting only the fork clears only its mapping; GC is invoked after recovery.scan and runs ensure_webui_session_archives before taking session_manager.state.list_sessions keys, keeping archived and live sessions and pruning/persisting the stale key; GC failure logs a warning and raises nothing
risks: PR #21 is stacked on unmerged PR #20, so its diff shows 02's four files until #20 merges; the GC step runs for every gateway (no map file is created when the map is empty); the fork mapping write is not wrapped, so an exotic UnicodeEncodeError from associate would surface after the fork commit (known 01 Nit)
questions: none
tdd: red->green per behavior — new test_forking.py cases failed because the fork key had no mapping (and initially imported the real legacy map, fixed with an isolated home fixture); isolation GC cases failed on missing prune_user_session_map import; after implementing inheritance in forking.handle_webui_fork_chat, the prune_user_session_map startup helper, and the run() call after recovery.scan, 31 focused tests passed and ruff was clean
design-delta: n/a (ticket Design: n/a)

## Outcome

MR !21 merged by merge-butler at 98b9c7b; tests: bash packaging/tests/install-stack.test.sh PASS
