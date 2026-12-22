# 03: fork_chat 继承归属与网关启动陈旧映射清理

**What to build:** 补齐两处归属生命周期：WebUI `fork_chat` 成功创建新会话后读取源会话 owner，若源会话有映射则把新会话关联到同一 `user_id`，源无映射则新会话也不映射（不按请求者绑定）；网关启动 GC 必须落在 `nanobot/cli/gateway_runtime.py` 启动 `run()` 中 `await recovery.scan()` 之后，并先调用 `ensure_webui_session_archives(session_manager.state)`（完成 WebUI 归档导入并返回 archived_keys）再执行；有效键集合取此时 `session_manager.state` 中全部持久会话键（含已归档会话、含旧映射数据导入后的现存会话，不含瞬态临时会话），清理映射里的陈旧项并持久化；不得使用启动前/归档导入前快照，GC 出现异常只记录告警、不阻止网关启动。

**Blocked by:** 01 — 用户↔会话映射模块；02 — 网关会话隔离挂点

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/forking.py`、`nanobot/webui/inbound_commands.py`、`nanobot/cli/gateway_runtime.py`、`nanobot/webui/gateway_services.py`、`tests/webui/test_forking.py`、`tests/webui/test_user_session_isolation.py`

**测试 seam:** 现有 `fork_chat` 处理器测试（`tests/webui/test_forking.py`）与映射模块 GC 单测 + 网关启动流程调用点集成（临时 data_dir 预置陈旧映射与真实会话）

**Worktree:**

> 🔵
**Status:** ready-for-agent

**MR:**

- [ ] 源会话映射到 `user-a` 时，由 `user-a` 或 `user-b` 发起 `fork_chat`：新会话映射到 `user-a`，`/api/sessions?user_id=user-a` 可见、`user-b` 不可见。
- [ ] 源会话无映射时 `fork_chat` 的新会话保持无映射（legacy），不因请求者带 `user_id` 而绑定到请求者。
- [ ] fork 后源会话归属不变；删除 fork 出的新会话只清理新会话映射，不影响源会话映射。
- [ ] GC 落点正确：在 `nanobot/cli/gateway_runtime.py` `run()` 的 `await recovery.scan()` 之后调用 `ensure_webui_session_archives(session_manager.state)` 完成归档导入，再以此时 `session_manager.state` 全部持久会话键（有效集取自导入/恢复后的现存键，不含瞬态临时会话）调用映射 GC；不得使用启动前/归档前快照。
- [ ] 预置一个已归档会话映射、一个普通现存会话映射、一个已不存在的陈旧键后启动：已归档会话与现存会话的映射都保留（未因启动前快照误删归档会话），只有陈旧键被清理并持久化到映射文件。
- [ ] GC 失败（映射文件不可写/模块异常）只记录告警，不阻止网关启动与其它启动步骤。
- [ ] 新增/更新 `tests/webui/test_forking.py` 与 `tests/webui/test_user_session_isolation.py` 用例，既有 fork 与 WebUI 测试全绿。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 映射模块本身的存储/迁移/过滤实现（01）。
- `new_chat` 关联、列表过滤、删除清理挂点（02）。
- 文档更新与网关侧跨用户 e2e（04）；交付重出（05，hold）。

## 风险

- fork 继承必须发生在会话创建成功之后、且不得改变现有 `attached`/`session_updated` 事件顺序与失败路径（源无效/fork 失败时不写映射）。
- 启动 GC 必须排在 `ensure_webui_session_archives(session_manager.state)`（归档导入）与 `recovery.scan()` 之后，有效键取导入/恢复后 `session_manager.state` 的全部持久会话键（含已归档会话）；若用启动前快照会误删已归档会话映射。GC 必须对异常 fail-open（保留映射、只告警），不阻止启动。
- `new_temporary_chat` 的瞬态会话不在持久会话库中，不得被写入映射也不参与 GC 有效键集合（与 02 的临时会话测试协同）。
