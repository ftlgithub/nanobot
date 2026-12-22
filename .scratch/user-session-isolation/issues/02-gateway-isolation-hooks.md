# 02: 网关会话隔离挂点（new_chat 关联 / 列表过滤 / 删除清理）

**What to build:** 把映射模块接入网关 WebUI 读写路径：WebUI 命令收到 `new_chat` 且 envelope 的 `user_id` 为非空字符串时，把新会话键关联到该用户（缺少/空/非字符串不关联，保持 legacy）；`GET /api/sessions` 解析查询参数 `user_id`，非空时只返回映射到本人与无映射（legacy）的会话、隐藏映射他人的会话，缺失或空时返回全量列表（响应结构与字段不变）；过滤只落在唯一的列表响应构造路径 `_handle_sessions_list` → `_sessions_list_payload` → `list_webui_sessions`（snapshot 与 allocated 两种渲染分支共用），确认无分页/automation 等第二条会话列表路径绕过；`new_temporary_chat` 是瞬态非持久会话，不建立映射、不写入映射文件、不进入任何 `/api/sessions` 列表（也不因 legacy 规则可见）；已认证 WebUI 的 `session.delete` mutation 成功删除持久化会话后解除该会话映射，因自动化任务阻塞而 `deleted=false` 时保留映射；从网关服务装配处按当前实例 data_dir 注入同一映射实例，使 WS 写入与 HTTP 读取共享状态。

**Blocked by:** 01 — 用户↔会话映射模块

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/gateway_services.py`、`nanobot/webui/ws_http.py`、`nanobot/webui/inbound_commands.py`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有 WebUI 网关 HTTP/WS 测试接缝（控制器/真实 WS 端口发 `new_chat` 与 `session.delete` mutation、`GET /api/sessions` 带/不带 `user_id`，临时 data_dir）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-gateway-isolation-hooks

> 🟣
**Status:** in-review
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/20（head `03fdd1144`，base `sync/v0.4.2`）

- [x] `new_chat` envelope 带 `user_id=user-a` 成功 `attached` 后，该新会话映射到 `user-a`：`/api/sessions?user_id=user-a` 可见，`/api/sessions?user_id=user-b` 不可见。
- [x] `new_chat` envelope 缺 `user_id`、空串或非字符串时不建立映射：新会话按 legacy 对所有带 `user_id` 的请求可见，`/api/sessions?user_id=user-a` 能看到它。
- [x] 同一网关下已有映射 `S_a → user-a`、`S_b → user-b`、`S_legacy` 无映射：`GET /api/sessions?user_id=user-a` 返回 `S_a` 与 `S_legacy` 不返回 `S_b`；`user_id=user-b` 对称；不带 `user_id` 或空 `user_id` 返回全部三条；列表响应字段与结构不变。
- [x] 删除映射到 `user-a` 的会话成功（mutation `deleted=true`）后，映射被解除：`user-a` 与 `user-b` 的列表都不再包含该会话，映射文件/后续查询无残留。
- [x] 删除被自动化任务阻塞（`deleted=false`，`blocked_by_automations=true`）时映射保留。
- [x] 带 `user_id` 的连接发送 `new_temporary_chat` 收到 `attached`（`temporary=true`）后：不建立映射、不写映射文件；该临时会话不出现在 `/api/sessions`（带或不带 `user_id` 均不可见），不因 legacy 规则被其他 `user_id` 看到。
- [x] 列表过滤单一路径核验：过滤只在 `_handle_sessions_list` → `_sessions_list_payload` → `list_webui_sessions` 这一条生效（snapshot 与 allocated 两种渲染分支均正确过滤）；代码扫描/测试确认没有分页、automation 等第二条会话列表路径绕过过滤或返回未过滤列表。
- [x] 映射实例按当前实例 config 所在 data_dir 创建，与 01 模块同路径缓存一致：同一网关的 WS 新会话能被紧接着的 HTTP 列表请求按 `user_id` 过滤；不同 data_dir 的处理器互不共享映射。
- [x] 新增 `tests/webui/test_user_session_isolation.py` 覆盖以上场景，既有 WebUI 测试（`tests/webui/`）全绿，无新增第三方依赖。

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


## 交接

- 阶段：worker done → in-review（MONITOR 收口）
- 结论：网关会话隔离挂点已推送 `feat/02-gateway-isolation-hooks`；新增 `tests/webui/test_user_session_isolation.py` 15 passed、`tests/webui/` 1081 passed 1 skipped、ruff/basedpyright 通过；全量失败项均为既有环境基线
- head：`03fdd1144`（PR #20，base `sync/v0.4.2`）
- MR：https://github.com/ftlgithub/nanobot/pull/20
- 线程：PR #20 OPEN / MERGEABLE，review threads 0
- 给 review-butler：网关 `new_chat` 关联、共享 `_sessions_list_payload` 过滤（snapshot/allocated 两分支）、`session.delete` 成功解除/阻塞保留、`new_temporary_chat` 不映射不可见、按实例 data_dir 注入同一 `UserSessionMap` 实例；风险见 Worker Report `risks:`
- 链接：https://github.com/ftlgithub/nanobot/pull/20 / spec `.scratch/user-session-isolation/spec.md`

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

## 交接

- 阶段：review
- 结论：worker 完成实现（PR #20 head `03fdd1144`，base `sync/v0.4.2`），待 Review；9/9 验收项由新增 `tests/webui/test_user_session_isolation.py` 覆盖（15 passed），只动票面声明模块
- 校验：report-check rc=0（body status done、tdd/design-delta 齐全）；PR `OPEN` / `MERGEABLE` / `CLEAN`、review threads 0、head 与 ls-remote 一致；无 CI checks
- 测试：`tests/webui/` 1081 passed / 1 skipped；新增隔离测试 15 passed；全量 `pytest -n4 --dist loadfile` 11398 passed / 116 skipped / 8 failed / 8 errors（均既存环境基线：缺 telegram/slack_sdk/matrix 可选依赖、codex 计时断言、benchmark 无 uv.lock、tui .gitkeep wheel 检查、feishu 单独跑通过）；ruff/basedpyright 触及文件干净
- 遗留风险：未配置 `config_path` 的既有测试构造网关时会为默认 `~/.nanobot` data_dir 实例化 `UserSessionMap`（非字符串 `user_id` 的 `new_chat` 或映射过的删除才会写文件）；草稿态已映射会话 `deleted=true` 时也会解除映射
- 链接：https://github.com/ftlgithub/nanobot/pull/20 / spec `.scratch/user-session-isolation/spec.md`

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
