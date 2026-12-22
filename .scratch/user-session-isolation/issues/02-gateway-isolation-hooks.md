# 02: 网关会话隔离挂点（new_chat 关联 / 列表过滤 / 删除清理）

**What to build:** 把映射模块接入网关 WebUI 读写路径：WebUI 命令收到 `new_chat` 且 envelope 的 `user_id` 为非空字符串时，把新会话键关联到该用户（缺少/空/非字符串不关联，保持 legacy）；`GET /api/sessions` 解析查询参数 `user_id`，非空时只返回映射到本人与无映射（legacy）的会话、隐藏映射他人的会话，缺失或空时返回全量列表（响应结构与字段不变）；过滤只落在唯一的列表响应构造路径 `_handle_sessions_list` → `_sessions_list_payload` → `list_webui_sessions`（snapshot 与 allocated 两种渲染分支共用），确认无分页/automation 等第二条会话列表路径绕过；`new_temporary_chat` 是瞬态非持久会话，不建立映射、不写入映射文件、不进入任何 `/api/sessions` 列表（也不因 legacy 规则可见）；已认证 WebUI 的 `session.delete` mutation 成功删除持久化会话后解除该会话映射，因自动化任务阻塞而 `deleted=false` 时保留映射；从网关服务装配处按当前实例 data_dir 注入同一映射实例，使 WS 写入与 HTTP 读取共享状态。

**Blocked by:** 01 — 用户↔会话映射模块

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/gateway_services.py`、`nanobot/webui/ws_http.py`、`nanobot/webui/inbound_commands.py`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有 WebUI 网关 HTTP/WS 测试接缝（控制器/真实 WS 端口发 `new_chat` 与 `session.delete` mutation、`GET /api/sessions` 带/不带 `user_id`，临时 data_dir）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-gateway-isolation-hooks

> 🟢
**Status:** done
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


## Review Digest

- 改动面：gateway_services.py +6、inbound_commands.py +3、ws_http.py +20/−5、test_user_session_isolation.py +422（4 文件 +451/−5，全落声明模块内，无票面文件，无新依赖）
- 结论：APPROVE（建议），无 Blocker；GitHub PR #20 review `6453186569` COMMENTED @ `03fdd1144`，0 inline / 0 未解决线程（review-gate pass），无 CI
- 风险点：映射按实例 data_dir 注入共享实例；过滤只在唯一 `_sessions_list_payload` 构造点（snapshot/allocated 两分支）；`user_id` 客户端提供非安全边界，保留 legacy 可见
- 建议先测：`new_chat` 关联与六类非字符串输入、S_a/S_b/S_legacy 三向过滤与响应字段不变、无/空 user_id 全量、删除成功解除/阻塞保留、临时会话不可见、不同 data_dir 隔离
- 已知未覆盖：`new_chat` 早于落库写映射留陈旧键（待 03 GC）、草稿态删除即解映射（Nit，不阻塞）；真实跨用户 e2e 留待 04
- 复测：隔离 worktree @ head focused 15/15、webui 1081/1 skip、ruff 干净；反证 ×3 承重（去 filter→6 红；去 associate→8 红；去 dissociate→2 红）
- QA 建议：full（非测试 29 行/3 文件 > T0 ≤2 文件；会话隔离敏感面；无 CI）

## QA Evidence

- run 1797916096 · head `03fdd1144` · 2026-12-22 13:16

**结论：** PASS
**范围：** full（`qa-tier.sh suggest` → T1；review 建议 full、交接 `- QA: full`、非测试 34 行/3 文件 > T0 阈值、iid 20 抽样、无 CI；只升不降取 full。3600s 预算，elapsed ≈ 500s 未升档）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | `new_chat(user-a)` → 映射到 `user-a`，owner 可见、他人不可见 | ✅ | probe「user_id=user-a associates session in instance data_dir」「user-a sees own + legacy, not user-b」 |
| 2 | 缺/空/非字符串 `user_id` 不建立映射，按 legacy 对所有人可见 | ✅ | probe 六类输入（`None`/`123`/`True`/`["user-a"]`/`{"id":"user-a"}`/`""`）映射文件逐字节不变 + 空查询返回全量 |
| 3 | `S_a`/`S_b`/`S_legacy` 三向过滤；无/空 `user_id` 全量；结构与字段不变 | ✅ | probe 三向过滤 4 例 + `''`/`?user_id=`/`?`/`?user_id=&x=1` 全量 + 过滤行与未过滤行逐字节相同（顺序按最近更新，断言用映射表推导而非创建顺序） |
| 4 | 删除成功（`deleted=true`）后映射解除、无残留 | ✅ | probe「map file after delete keeps only other mapping」「deleted session is gone from the unfiltered list」「after delete, user-a/user-b 各自只见自己 + legacy」；CP-C 反证红 |
| 5 | 删除被自动化阻塞时映射保留 | ✅ | probe「automation-blocked delete keeps mapping」（`deleted=false` / `blocked_by_automations=true` / map 不变）+「blocked session still visible to owner only」 |
| 6 | `new_temporary_chat` 不映射、不写文件、任何 `user_id` 列表都不可见 | ✅ | probe「temporary chat does not enter mapping」+ 三条列表（空 / `user-c` / `user-d`）均不含临时会话且与映射推导一致 |
| 7 | 过滤只在唯一列表路径（snapshot 与 allocated 共用），无第二条绕过路径 | ✅ | probe 静态核验：`list_webui_sessions(` 1 处、`filter_sessions(` 1 处、`_sessions_list_payload(` 2 处、`/api/sessions` 列表路由 1 处；CP-A 反证 8 红（去掉过滤后各 user 互相可见） |
| 8 | 按实例 data_dir 注入同一映射实例，WS 写入被 HTTP 立即读到；不同 data_dir 隔离 | ✅ | probe「gateway wires the instance data_dir map」「different data_dir gets different map instance」「other instance never sees first instance sessions」「map reloads from disk after restart」+ WS `new_chat` 后紧接 HTTP 列表按 `user_id` 过滤 |
| 9 | 新测试文件覆盖场景；`tests/webui/` 全绿；无新依赖 | ✅ | focused `tests/webui/test_user_session_isolation.py` 15 passed；`pytest tests/webui` 1081 passed / 1 skipped（head 87s、试并 66s）；`git diff --stat` 仅 4 文件，无 pyproject/lock 改动 |

**证据**（`~/.orca/bots/qa-butler/evidence/qa-nb-usi02-03fdd1144/`）：`SUMMARY.md`、`probe.py`（真实 `build_gateway_services` + `WebSocketChannel._dispatch_envelope` + HTTP 路由 + 真实 bearer token，合成数据）、`probe-head.json` / `probe-head.log`（37/37）、`probe-merge.json` / `probe-merge.log`（37/37）、`cp{A,B,C}.out` + `probe-cp{A,B,C}.json`（反证：过滤失效 8 红 / 关掉 associate 10 红 / 不 dissociate 1 红）。隔离 worktree `~/.qa-nanobot-usi02-03fdd1144` @ head、`~/.qa-nanobot-usi02-base` @ merge-base `31b2973b5`、`~/.qa-nanobot-usi02-merge` @ 试并 `739ad8415`。

**试并：** `origin/sync/v0.4.2 70e4a6ec4` → `739ad8415`，无冲突；合并后 `pytest tests/webui` 1081 passed / 1 skipped、probe 37/37。

**PR 核对：** #20 OPEN / 非 draft / head `03fdd1144a43` 与 `ls-remote` 一致 / 0 未解决 review thread；`mergeable` 收口时仍为 UNKNOWN（GitHub 计算中），以本地试并替代。

**遗留风险：** `user_id` 由客户端提供、非安全边界（spec 已声明），未映射会话按 legacy 对所有 `user_id` 可见；`new_chat` 先写映射后落库可能留陈旧键（03 GC）；草稿态删除也解映射（Nit）；无 CI（merge-butler head/合并后复跑）；本机无 ruff/basedpyright，未复跑 lint。

## 交接

- 阶段：merge → done
- 结论：PASS（full）9/9；独立探针 37/37（head 与试并同绿）、反证 ×3 承重（过滤 8 红 / associate 10 红 / dissociate 1 红）、focused 15/15、`tests/webui` 1081 passed / 1 skipped
- 证据：head `03fdd1144`；详见上方 `## QA Evidence` 与 `evidence/qa-nb-usi02-03fdd1144/SUMMARY.md`
- 风险点：`user_id` 非安全边界 + legacy 可见；陈旧映射键待 03 GC；草稿删除解映射（Nit）；无 CI；本机无 ruff
- 建议先测：合并后复跑 `pytest tests/webui`（重点 `tests/webui/test_user_session_isolation.py`）；跨用户真机 e2e 归 04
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

## Outcome

MR !20 merged by merge-butler at e083326; tests: bash packaging/tests/install-stack.test.sh PASS
