# 04: fork 集成文档更新与网关侧跨用户 e2e 回归

**What to build:** 更新 `docs/fork-integration.md`：删除“fork 不保留并行 user↔session 映射”的过期说明，补上映射模块与新增挂点（new_chat 关联、列表过滤、删除清理、fork 继承、启动 GC），修正 hook 清单/计数与实际 `FORK-HOOK:` 数量不一致，并在行为契约写清隔离规则（无映射 legacy 可见、本人可见、他人隐藏、无 user_id 全量、`user_id` 非安全边界、`new_temporary_chat` 瞬态会话不进列表/不建映射、过滤只在 `/api/sessions` 列表构造单一路径生效且无分页/automation 旁路、启动 GC 在归档导入与 recovery 扫描之后取导入后持久会话键集、迁移与 GC 语义）；`GLOSSARY.md` 若缺会话归属相关术语则补一条。同时新增网关侧跨用户 e2e 回归：在临时 data_dir 启动真实网关，用两个不同 `user_id` 的 WS 客户端各自 `new_chat`、拉取列表验证互不可见（彼此只见自己与 legacy）、fork 继承、删除后映射清理、临时会话不可见且不建映射，再以不带 `user_id` 的 WebUI 客户端验证仍看到全部；并加文档断言测试保证 hook 数量与实际一致。

**Blocked by:** 02 — 网关会话隔离挂点；03 — fork_chat 继承归属与网关启动陈旧映射清理

**Surface:** backend

**Design:** n/a

**模块:** `docs/fork-integration.md`、`GLOSSARY.md`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有网关 WebUI 冒烟 e2e（真实 HTTP/WS 端口 + 临时 config/data_dir，参考 `tests/webui/test_gateway_webui_smoke.py`）与文档/仓库静态断言（`git grep FORK-HOOK` 计数）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-docs-and-gateway-e2e

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/24 (head 936ca3339, base sync/v0.4.2；7 文件 +472/−8)

- [x] 文档不再出现“fork does not keep a parallel user↔session map / user_session_map no longer exists”之类过期表述；行为契约写明 legacy 可见规则、query/envelope `user_id` 非安全边界、`new_temporary_chat` 瞬态会话不进列表/不建映射、过滤仅在 `/api/sessions` 列表构造单一路径生效（无分页/automation 旁路）、旧映射一次性迁移与旧文件保留、启动 GC 在归档导入与 recovery 扫描之后以导入后持久会话键集为准。
- [x] hook 清单包含新增挂点且计数断言与实际 `git grep "FORK-HOOK:" -- nanobot` 数量一致（修复当前 13 与 12 不一致）；文档断言测试在数量不符时给出可行动失败信息。
- [x] 网关 e2e：两个不同 `user_id` 的 WS 客户端连同一网关各自 `new_chat` 后，`/api/sessions?user_id=A` 只见 A 的会话与 legacy、不见 B 的；B 对称。
- [x] 网关 e2e：`fork_chat` 从 A 的会话派生的新会话只对 A 可见；从无映射会话派生的会话双方都可见（legacy）。
- [x] 网关 e2e：A 删除自己的会话后映射清理（列表与映射文件无该键）；不带 `user_id` 的 WebUI 请求仍返回全部会话。
- [x] 网关 e2e：带 `user_id` 的客户端 `new_temporary_chat` 后收到 `temporary=true`，映射文件无该临时键，带/不带 `user_id` 的 `/api/sessions` 均不返回该临时会话。
- [x] 网关 e2e 交叉核验列表过滤单一路径：`/api/sessions`（带/不带 `user_id`）过滤结果一致来自 `_sessions_list_payload`，无分页/automation 等路径返回未过滤会话列表。
- [x] e2e 全部在临时 data_dir/HOME 运行，不读写真实 `~/.nanobot`；相关 pytest（新 e2e + `tests/webui/` 既有）全绿。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- chrome-extension 侧的跨仓 e2e 与扩展测试（见 chrome-extension `.scratch/user-session-isolation/issues/`）。
- 交付包重出与 `main/` 离线包重建（05，hold）。
- 新增 ADR（architect 另开 item 撰写 ADR-0003「用户会话归属映射 + legacy 可见性 + 非安全边界」，Proposed，不阻塞本票）。

## 风险

- 文档计数断言要基于仓库 `FORK-HOOK:` 实际出现次数，避免把说明文字中的字样算进去；修复时同步主列表与 Rebase checklist 两处数字。
- e2e 必须隔离临时数据目录，防止测试把映射写进开发者真实的 `~/.nanobot/webui/user_session_map.json`。

## Review Digest
- 改动面：`docs/fork-integration.md`、`GLOSSARY.md`、`tests/webui/test_user_session_isolation.py` + 6 行 `FORK-HOOK:` 标记注释；PR #24 head `936ca3339`（7 文件 +472/−8）
- 建议结论：APPROVE（建议），review `6454951423` COMMENTED @ `936ca3339`；8/8 验收逐条通过、无 Blocker、0 未解决线程、MERGEABLE/CLEAN、无 CI
- 风险点：迁移源文档写作 `~/.nanobot/workspace/...` 而实现用 `get_home_path()`；`_e2e_free_port()` 存在理论 TOCTOU；6 行生产侧标记注释超出声明模块（接受）
- 建议先测：真实网关两用户隔离与 legacy 可见、fork 继承、删除清映射、瞬态会话、归档后启动 GC、hook 计数断言
- 已知未覆盖：生产侧 6 行标记注释无独立断言（由 hook 计数断言间接覆盖）；doc 断言依赖 git checkout
- 复测：独立 worktree `pytest tests/webui/test_user_session_isolation.py -q` → 27 passed / 12.37s；反证 ×2 承重（去 hook 标记→计数恰 1 红；去过滤→隔离+单路径恰 2 红，恢复复绿）
- QA 建议：full（非测试 6 文件，文档契约与真实网关 e2e）

## QA Evidence

- run 1797924316 · head `936ca3339` · 2026-12-22 15:45 · PR #24

**结论：** PASS_WITH_RISK
**范围：** full（`qa-tier.sh suggest` → T1（review_suggest=full、非测试 6 文件 46 行超阈值）；交接 `- QA: full` 只升不降取 full；3600s 预算 elapsed 376s，未升档）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 文档清过期表述；行为契约写明 legacy 可见、`user_id` 非安全边界、瞬态会话、单一过滤路径、迁移/GC 语义 | ✅ | 探针 G3 无过期表述；`docs/fork-integration.md:116-140` 逐条 vs 代码（new_chat 仅非空 str、fork 取源 owner、delete 仅 `deleted`、filter 单路、temp 不映射、GC 顺序、边界声明）；`GLOSSARY.md` 新增「会话归属（网关）」 |
| 2 | hook 清单含新挂点且计数与实际一致（修复 13/12），失败信息可行动 | ✅ | G1/G2：文档两处 18 = 实际 `git grep FORK-HOOK:` 18；5 个新 hook 逐一对上文件/锚点；CP-A 删 1 行标记 → 文档断言恰 1 红，信息含 `declares [18, 18] ... counts 17` 与修正指引 |
| 3 | 两用户 WS `new_chat` 后互不可见、各见 legacy | ✅ | 独立探针 A1–A7（真实网关、真 WS/HTTP）；仓内 `test_real_gateway_isolates_two_users_and_lists_everything_without_user_id` |
| 4 | `fork_chat` 继承源 owner；无映射源 fork 仍 legacy | ✅ | 探针 B1–B3：B 从 A 的会话 fork → 归 A、B 不可见；legacy 源 fork 双方可见且无映射；`test_real_gateway_fork_inherits_source_owner_not_requester` |
| 5 | 删除后映射清理，不带 `user_id` 的 WebUI 仍返回全部 | ✅ | 探针 C1–C4：`deleted=true`、映射无该键、owner 列表消失、全量列表仍完整；`test_real_gateway_delete_clears_mapping_and_keeps_webui_list_complete` |
| 6 | 带 `user_id` 的瞬态会话 `temporary=true`、不建映射、两种列表均不返回 | ✅ | 探针 D1–D4；`test_real_gateway_temporary_chat_is_unlisted_and_unmapped` |
| 7 | 过滤只在 `/api/sessions` 列表构造单一路径，无分页/automation 旁路 | ✅ | F1–F3：`ws_http.py` 的 `list_webui_sessions(`/`filter_sessions(` 各 1 处且后者在 `_sessions_list_payload` 内，snapshot/allocated 两分支共用；A5 `limit` 同集；`test_session_list_filter_has_a_single_wired_path` |
| 8 | e2e 全在临时 data_dir/HOME，不碰真实 `~/.nanobot`；相关 pytest 全绿 | ✅ | 探针与仓内 e2e 均临时 HOME/config/sessions；真实 `~/.nanobot/webui/user_session_map.json` mtime 12:13 未变、无新文件；聚焦 27 passed、`tests/webui`+`tests/fork` 1150 passed/1 skipped；合并树 `f3dd61101` 27 passed |

**补充核验：** 启动 GC 实测保留现存+归档映射、清陈旧键（探针 E1–E4）；旧映射一次性迁移、旧文件字节不变、已有新文件不再回灌（H1–H3）；`git merge-tree origin/sync/v0.4.2 pr/24` 无冲突（tree `c700e9142`），真实合并 `f3dd61101` 后聚焦全绿、hook 仍 18。CP-B 短路 `if user_id:` → 本票测试 12 failed/15 passed、独立探针 27/31（A1/A2/A5/B2），恢复后全绿。

**证据：** `~/.orca/bots/qa-butler/evidence/nanobot-usi04-936ca3339/`（`SUMMARY.md`、`probe_usi04.py`、`probe-head.log` 31/31、`probe-cpB.log`、`focused-head.log`、`webui-fork-head.log`、`focused-merge.log`、`cpA-hookcount.log`、`tier-suggest.txt`、`budget-*.txt`、`pr24-docs-prod.diff`）。

**遗留风险（非阻塞 P3）：** ① 迁移源文档写作 `~/.nanobot/workspace/...`，实现用当前实例 home（`get_home_path()`），自定义 `--home` 实例实际读 `<home>/workspace/...`；② `_e2e_free_port()` 理论 TOCTOU（测试侧）；③ 文档断言 shell 调 `git grep`，需 git checkout 内运行；④ 生产侧 6 行 `FORK-HOOK:` 标记注释超出票面模块清单（仅注释、无行为）；⑤ 仓库无 CI（checks 0），mergeable 以 merge-tree + 真实合并替代。

## 交接
- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/24（head `936ca3339`，base `sync/v0.4.2`）；OPEN / MERGEABLE / CLEAN，review threads 0，checks 0（无 CI）
- QA：**PASS_WITH_RISK（full）8/8**；独立探针 31/31（真实网关两用户/ fork /删除/瞬态/GC/迁移/单路径/hook 计数）、聚焦 27 passed、`tests/webui`+`tests/fork` 1150 passed/1 skipped、合并树 27 passed
- 反证：删 1 行 `FORK-HOOK:` → 计数断言恰 1 红；短路列表过滤 → 本票测试 12 红 + 探针 4 红；均恢复复绿
- 遗留风险：见 `## QA Evidence` 的 P3 五条（文档迁移路径措辞、测试端口 TOCTOU、doc 断言依赖 git、6 行标记注释越界、无 CI）
- 证据：`~/.orca/bots/qa-butler/evidence/nanobot-usi04-936ca3339/SUMMARY.md`

## Worker Report

status: done — docs contract/inventory updated, real-gateway cross-user e2e + hook-count assertion added; PR #24 open against sync/v0.4.2
branch: feat/04-docs-and-gateway-e2e (head 936ca3339)
mr: https://github.com/ftlgithub/nanobot/pull/24
tests: focused 45 passed/1 skipped (isolation+forking+gateway webui smoke); tests/webui+tests/fork 1150 passed/1 skipped; full pytest 11413 passed/8 failed/8 errors, all pre-existing/environmental (same sets reproduce on base 04199021f: missing telegram/slack/matrix deps, tui wheel .gitkeep artifact, timing/order-sensitive tests)
acceptance: all 8 checklist items met — doc contract and stale text removed, 18-hook inventory/count assertion, two-user WS isolation with legacy, fork inheritance, delete cleanup plus unfiltered WebUI list, transient chat, single filter path, temporary data_dir/HOME
risks: five one-line FORK-HOOK marker comments were added in nanobot/webui/{inbound_commands,ws_http,forking}.py and nanobot/cli/gateway_runtime.py (outside the doc/test module list) so the hook inventory is true; the doc assertion shells out to git grep, so it needs a git checkout
questions: none
tdd: doc test failed first with "declares [13, 12] hooks ... counts 13" then passed at 18; every new real-gateway e2e failed with its wiring temporarily disabled (new_chat associate, list filter, delete dissociate, fork inherit, startup GC) and passed after restore; fork-inherit and startup-GC cases are the ticket-03 dependency
design-delta: Design is n/a; ticket checklist passes 8/8

## Outcome

MR !24 merged by merge-butler at 2c6c487; tests: bash packaging/tests/install-stack.test.sh PASS
