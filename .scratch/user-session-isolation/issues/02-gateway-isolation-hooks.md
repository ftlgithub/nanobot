# 02: 网关会话隔离挂点（new_chat 关联 / 列表过滤 / 删除清理）

**What to build:** 把映射模块接入网关 WebUI 读写路径：WebUI 命令收到 `new_chat` 且 envelope 的 `user_id` 为非空字符串时，把新会话键关联到该用户（缺少/空/非字符串不关联，保持 legacy）；`GET /api/sessions` 解析查询参数 `user_id`，非空时只返回映射到本人与无映射（legacy）的会话、隐藏映射他人的会话，缺失或空时返回全量列表（响应结构与字段不变）；过滤只落在唯一的列表响应构造路径 `_handle_sessions_list` → `_sessions_list_payload` → `list_webui_sessions`（snapshot 与 allocated 两种渲染分支共用），确认无分页/automation 等第二条会话列表路径绕过；`new_temporary_chat` 是瞬态非持久会话，不建立映射、不写入映射文件、不进入任何 `/api/sessions` 列表（也不因 legacy 规则可见）；已认证 WebUI 的 `session.delete` mutation 成功删除持久化会话后解除该会话映射，因自动化任务阻塞而 `deleted=false` 时保留映射；从网关服务装配处按当前实例 data_dir 注入同一映射实例，使 WS 写入与 HTTP 读取共享状态。

**Blocked by:** 01 — 用户↔会话映射模块

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/gateway_services.py`、`nanobot/webui/ws_http.py`、`nanobot/webui/inbound_commands.py`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有 WebUI 网关 HTTP/WS 测试接缝（控制器/真实 WS 端口发 `new_chat` 与 `session.delete` mutation、`GET /api/sessions` 带/不带 `user_id`，临时 data_dir）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-gateway-isolation-hooks

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/20（head `03fdd1144`，base `sync/v0.4.2`）

- [ ] `new_chat` envelope 带 `user_id=user-a` 成功 `attached` 后，该新会话映射到 `user-a`：`/api/sessions?user_id=user-a` 可见，`/api/sessions?user_id=user-b` 不可见。
- [ ] `new_chat` envelope 缺 `user_id`、空串或非字符串时不建立映射：新会话按 legacy 对所有带 `user_id` 的请求可见，`/api/sessions?user_id=user-a` 能看到它。
- [ ] 同一网关下已有映射 `S_a → user-a`、`S_b → user-b`、`S_legacy` 无映射：`GET /api/sessions?user_id=user-a` 返回 `S_a` 与 `S_legacy` 不返回 `S_b`；`user_id=user-b` 对称；不带 `user_id` 或空 `user_id` 返回全部三条；列表响应字段与结构不变。
- [ ] 删除映射到 `user-a` 的会话成功（mutation `deleted=true`）后，映射被解除：`user-a` 与 `user-b` 的列表都不再包含该会话，映射文件/后续查询无残留。
- [ ] 删除被自动化任务阻塞（`deleted=false`，`blocked_by_automations=true`）时映射保留。
- [ ] 带 `user_id` 的连接发送 `new_temporary_chat` 收到 `attached`（`temporary=true`）后：不建立映射、不写映射文件；该临时会话不出现在 `/api/sessions`（带或不带 `user_id` 均不可见），不因 legacy 规则被其他 `user_id` 看到。
- [ ] 列表过滤单一路径核验：过滤只在 `_handle_sessions_list` → `_sessions_list_payload` → `list_webui_sessions` 这一条生效（snapshot 与 allocated 两种渲染分支均正确过滤）；代码扫描/测试确认没有分页、automation 等第二条会话列表路径绕过过滤或返回未过滤列表。
- [ ] 映射实例按当前实例 config 所在 data_dir 创建，与 01 模块同路径缓存一致：同一网关的 WS 新会话能被紧接着的 HTTP 列表请求按 `user_id` 过滤；不同 data_dir 的处理器互不共享映射。
- [ ] 新增 `tests/webui/test_user_session_isolation.py` 覆盖以上场景，既有 WebUI 测试（`tests/webui/`）全绿，无新增第三方依赖。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- `fork_chat` 继承归属与网关启动陈旧映射 GC（03）。
- 文档更新、网关侧跨用户 e2e 与文档计数断言（04）；`main/` 离线包与交付重出（05，hold）。
- 服务端认证身份或按 session key 的内容级鉴权（见 spec Out of Scope）。

## 风险

- 列表过滤只影响 `/api/sessions` 的 `sessions` 数组，不能改变现有排序、分页/缓存语义与响应字段；过滤落在唯一的 `_sessions_list_payload` 构造路径（snapshot/allocated 两条渲染分支共用），落地时确认没有分页/automation 等第二条列表路径漏滤。
- `new_temporary_chat` 只注册瞬态非持久会话（`register_transient`，`policy.persist=false`）：不得为它写映射，也不得把它带进持久会话库或列表；测试要钉住临时会话在带/不带 `user_id` 列表都不可见。
- 映射写入与删除需与 01 模块同实例，避免出现「WS 写了内存、HTTP 读另一个实例」的假阳性。
- `user_id` 是客户端提供、非安全边界；保留 v0.3.5 的 legacy 可见规则，不为收紧可见性隐式过滤未映射会话。


## Review Digest

- 改动面：gateway_services.py +6、inbound_commands.py +3、ws_http.py +20/−5、test_user_session_isolation.py +422（4 文件 +451/−5，全落声明模块内，无票面文件，无新依赖）
- 结论：APPROVE（建议），无 Blocker；GitHub PR #20 review `6453186569` COMMENTED @ `03fdd1144`，0 inline / 0 未解决线程（review-gate pass），无 CI
- 风险点：映射按实例 data_dir 注入共享实例；过滤只在唯一 `_sessions_list_payload` 构造点（snapshot/allocated 两分支）；`user_id` 客户端提供非安全边界，保留 legacy 可见
- 建议先测：`new_chat` 关联与六类非字符串输入、S_a/S_b/S_legacy 三向过滤与响应字段不变、无/空 user_id 全量、删除成功解除/阻塞保留、临时会话不可见、不同 data_dir 隔离
- 已知未覆盖：`new_chat` 早于落库写映射留陈旧键（待 03 GC）、草稿态删除即解映射（Nit，不阻塞）；真实跨用户 e2e 留待 04
- 复测：隔离 worktree @ head focused 15/15、webui 1081/1 skip、ruff 干净；反证 ×3 承重（去 filter→6 红；去 associate→8 红；去 dissociate→2 红）
- QA 建议：full（非测试 29 行/3 文件 > T0 ≤2 文件；会话隔离敏感面；无 CI）

## 交接

- 阶段：review → qa
- 结论：APPROVE（建议）；9/9 验收逐条证据核对，0 Blocker / 0 Should-fix，0 未解决线程（review-gate pass），PR #20 head `03fdd1144` 与票面一致
- 证据：PR #20 review `6453186569` COMMENTED；隔离 worktree focused 15/15、webui 1081/1 skip；反证 ×3 承重（filter 6 红 / associate 8 红 / dissociate 2 红）
- 风险点：会话隔离可见性（映射实例需 WS/HTTP 共享、单列表路径过滤）、`user_id` 非安全边界；无 CI（merge-butler head 复测）
- 建议先测：三向过滤 + 响应结构不变、六类非字符串 user_id 走 legacy、删除成功/阻塞两态、临时会话不可见、不同 data_dir 隔离
- 已知未覆盖：陈旧映射键待 03 GC、草稿态删除即解映射（Nit，不阻塞）；跨用户真机 e2e 留待 04
- head：`03fdd1144`（PR #20，base `sync/v0.4.2`）
- 链接：https://github.com/ftlgithub/nanobot/pull/20 / spec `.scratch/user-session-isolation/spec.md`
- QA: full

## Worker Report

status: done — implemented ticket 02 gateway hooks; PR open awaiting review
branch: feat/02-gateway-isolation-hooks (pushed to origin at 03fdd1144)
mr: https://github.com/ftlgithub/nanobot/pull/20 (base sync/v0.4.2)
tests: tests/webui/ 1081 passed, 1 skipped; new tests/webui/test_user_session_isolation.py 15 passed; full pytest -n4 --dist loadfile 11398 passed, 116 skipped, 8 failed, 8 errors (all pre-existing/environmental: missing telegram/slack_sdk/matrix deps, codex timing assertion, uv.lock absent for benchmark, tracked tui .gitkeep wheel check, feishu test passes in isolation); ruff and basedpyright clean on touched files
acceptance: all ticket checklist items covered in tests/webui/test_user_session_isolation.py — WS new_chat maps only non-empty string user_id to current instance data_dir and filters list visibility; missing/empty/non-string user_id stays legacy; S_a/S_b/S_legacy filtering with unchanged response shape and no/empty user_id full list; successful session.delete clears mapping and lists, automation-blocked delete retains mapping; new_temporary_chat stays transient/unmapped/unlisted; allocated and snapshot render branches both filter; different data_dirs isolate mappings
risks: tests that build gateways without config_path now instantiate UserSessionMap for the default ~/.nanobot data_dir (no writes unless a string user_id new_chat or mapped delete occurs); draft-only mapped chat delete (deleted=true) also clears its mapping
questions: none
tdd: red→green per behavior via public gateway HTTP/WS seams — new_chat map test failed with missing map file then passed after assembly injection + associate; filter tests failed returning all three sessions then passed after _sessions_list_payload filter; delete cleanup failed retaining key then passed after dissociate; unpersisted mapped draft delete failed retaining key then passed after deleted-flag dissociate; temporary-chat and data_dir-isolation tests added as regression guards
design-delta: Design is n/a per ticket; implemented only listed modules (gateway_services.py, ws_http.py, inbound_commands.py, new tests/webui/test_user_session_isolation.py), no new dependencies, no fork_chat/GC/docs changes
