# 04: fork 集成文档更新与网关侧跨用户 e2e 回归

**What to build:** 更新 `docs/fork-integration.md`：删除“fork 不保留并行 user↔session 映射”的过期说明，补上映射模块与新增挂点（new_chat 关联、列表过滤、删除清理、fork 继承、启动 GC），修正 hook 清单/计数与实际 `FORK-HOOK:` 数量不一致，并在行为契约写清隔离规则（无映射 legacy 可见、本人可见、他人隐藏、无 user_id 全量、`user_id` 非安全边界、`new_temporary_chat` 瞬态会话不进列表/不建映射、过滤只在 `/api/sessions` 列表构造单一路径生效且无分页/automation 旁路、启动 GC 在归档导入与 recovery 扫描之后取导入后持久会话键集、迁移与 GC 语义）；`GLOSSARY.md` 若缺会话归属相关术语则补一条。同时新增网关侧跨用户 e2e 回归：在临时 data_dir 启动真实网关，用两个不同 `user_id` 的 WS 客户端各自 `new_chat`、拉取列表验证互不可见（彼此只见自己与 legacy）、fork 继承、删除后映射清理、临时会话不可见且不建映射，再以不带 `user_id` 的 WebUI 客户端验证仍看到全部；并加文档断言测试保证 hook 数量与实际一致。

**Blocked by:** 02 — 网关会话隔离挂点；03 — fork_chat 继承归属与网关启动陈旧映射清理

**Surface:** backend

**Design:** n/a

**模块:** `docs/fork-integration.md`、`GLOSSARY.md`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有网关 WebUI 冒烟 e2e（真实 HTTP/WS 端口 + 临时 config/data_dir，参考 `tests/webui/test_gateway_webui_smoke.py`）与文档/仓库静态断言（`git grep FORK-HOOK` 计数）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-docs-and-gateway-e2e

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 文档不再出现“fork does not keep a parallel user↔session map / user_session_map no longer exists”之类过期表述；行为契约写明 legacy 可见规则、query/envelope `user_id` 非安全边界、`new_temporary_chat` 瞬态会话不进列表/不建映射、过滤仅在 `/api/sessions` 列表构造单一路径生效（无分页/automation 旁路）、旧映射一次性迁移与旧文件保留、启动 GC 在归档导入与 recovery 扫描之后以导入后持久会话键集为准。
- [ ] hook 清单包含新增挂点且计数断言与实际 `git grep "FORK-HOOK:" -- nanobot` 数量一致（修复当前 13 与 12 不一致）；文档断言测试在数量不符时给出可行动失败信息。
- [ ] 网关 e2e：两个不同 `user_id` 的 WS 客户端连同一网关各自 `new_chat` 后，`/api/sessions?user_id=A` 只见 A 的会话与 legacy、不见 B 的；B 对称。
- [ ] 网关 e2e：`fork_chat` 从 A 的会话派生的新会话只对 A 可见；从无映射会话派生的会话双方都可见（legacy）。
- [ ] 网关 e2e：A 删除自己的会话后映射清理（列表与映射文件无该键）；不带 `user_id` 的 WebUI 请求仍返回全部会话。
- [ ] 网关 e2e：带 `user_id` 的客户端 `new_temporary_chat` 后收到 `temporary=true`，映射文件无该临时键，带/不带 `user_id` 的 `/api/sessions` 均不返回该临时会话。
- [ ] 网关 e2e 交叉核验列表过滤单一路径：`/api/sessions`（带/不带 `user_id`）过滤结果一致来自 `_sessions_list_payload`，无分页/automation 等路径返回未过滤会话列表。
- [ ] e2e 全部在临时 data_dir/HOME 运行，不读写真实 `~/.nanobot`；相关 pytest（新 e2e + `tests/webui/` 既有）全绿。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- chrome-extension 侧的跨仓 e2e 与扩展测试（见 chrome-extension `.scratch/user-session-isolation/issues/`）。
- 交付包重出与 `main/` 离线包重建（05，hold）。
- 新增 ADR（architect 另开 item 撰写 ADR-0003「用户会话归属映射 + legacy 可见性 + 非安全边界」，Proposed，不阻塞本票）。

## 风险

- 文档计数断言要基于仓库 `FORK-HOOK:` 实际出现次数，避免把说明文字中的字样算进去；修复时同步主列表与 Rebase checklist 两处数字。
- e2e 必须隔离临时数据目录，防止测试把映射写进开发者真实的 `~/.nanobot/webui/user_session_map.json`。
