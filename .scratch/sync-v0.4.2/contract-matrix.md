# v0.4.2 契约对照表

- 日期：2026-12-03
- 网关：`sync/v0.4.2` @ `188d72eab`（`v0.4.2` + 51 提交），运行实例 pid 44179，version `0.4.2`
- 证据：S3-1..S3-9，隔离 home `/tmp/nanobot-sync-smoke`，provider `deepseek` / `deepseek-v4-flash`
- 结论：停止、流帧 `turn_id`、重连、会话列表已由 v0.4.2 覆盖；NAV 工具轮/非法 NAV/`message` 通道/回执仍是 fork 缺口；扩展侧 06/07/08 仍需修。

## 1. 对照矩阵

| 契约 / 缺陷 | 上游 v0.4.2 已覆盖？ | 当前 fork 已覆盖？ | 仍需修？ | 证据 |
|---|---|---|---|---|
| SW bootstrap 无 CORS 头 | 是 | — | 否 | S3-1：200，响应无 `Access-Control-Allow-Origin`，返回 token/ws_url |
| 页面 Origin 的 WS 握手 | 是 | — | 否 | S3-2：`Origin=http://192.168.12.89:9880` 连上，收到 `ready` |
| 普通流式对话 | 是 | — | 否 | S3-3：`delta` / `stream_end` / `turn_end`，回答正常 |
| NAV 最终内容单轮交付 | 否 | 是 | 扩展消费 `navigation` 帧 | S3-6：valid marker `{"action":"navigate","payload":{"route":"/buz/report"}}` → `navigation{action:"navigate",payload:{route:"/buz/report"}}`（repo 代码） |
| NAV 工具轮 / 多轮交付 | 否 | 部分（采集器 + runner 两处钩子 + 轮末出口；集成测试通过） | 网关票 01 余下 e2e | `test_runner_collects_nav_from_tool_round...`；`test_loop_emits_single_navigation...` |
| 非法 NAV 可见 | 否 | 是（校验 + `导航失败：…` 可见 + 不派发） | 否 | 三类坏输入测试；S3-6b `{"foo":"bar"}` → 无 `navigation`，原始标记可见 |
| `message` 工具通道 NAV | 否 | 是（`record_nav_from_tool` + 双通道单跳测试） | 否 | `message.py:231` + `record_nav_from_tool`；tool-only 与 tool+body 用例 |
| 导航回执闭环 | 否 | 否 | 网关票 04 + 扩展票 04 | 代码：`inbound_commands.py:343` 只有锚点；扩展 `navigate_result` 仍空转 |
| 停止复位 | 是（`turn_end{outcome:"cancelled"}` + `goal_status idle`） | — | 扩展票 06 | S3-4：`turn_end{outcome:"cancelled",turn_id:"smoke-stop"}`；日志 `Task cancelled` + `Saved cancelled turn`；S3-5：running → idle |
| 串答案 / 旧轮帧 | 是（`turn_id` + `stream_id`） | — | 扩展票 07 | S3-7：`delta` 与 `stream_end` 均带 `turn_id`、`stream_id` |
| 重连回原会话 | 部分（WS `attached` + `goal_state`；transcript 走 HTTP） | — | 扩展票 08 | S3-8：`attached` 返回 model/usage；`goal_state{active:false}`；`GET /api/sessions/{key}/webui-thread` → 200，含 `active_turn_id`、`completed_turn_ids`、`events`、`page`、`projection`、`revision`、`workspace_scope` |
| 会话列表 / workspace scope | 是（`/api/sessions` 返回 `workspace_scope`、`project_locked`、`handle`） | — | 扩展票 08/09 按 workspace 过滤 | S3-9：`GET /api/sessions` 200，6 条；无 user-map 过滤 |
| user-map 所有权 | 已删除 | 无 | 否 | `git grep user_session_map\|get_user_map` 无输出 |
| CLI app 离线目录回退 | 否 | 是（`service.py:618` 锚点） | 否（兼容性，不属票 13） | 代码：`fork-cli-apps-offline-catalog` 保留 |

## 2. Gate B / D5 结论

- **D5 拍板**：票 07 的网关补字段分支**取消**。`delta`/`stream_end` 已带 `turn_id` 与 `stream_id`；扩展按 `turn_id` 丢弃旧轮帧，`stream_id` 仅作兜底。网关侧零改动。
- **票 05 作废**：v0.4.2 的 `TurnDelivery.cancelled()`（`turn_delivery.py:416`，调用点 `loop.py:1694`）已发布 `turn_end{outcome:"cancelled"}`，S3-4 实测通过；不再新增 `fork-cancel-terminal`。
- **票 08 缩围**：不重建 user-map。重连 = `attach`（拿 `attached` + `goal_state`）+ HTTP `GET /api/sessions/{key}/webui-thread` 恢复 transcript；会话列表用 `/api/sessions`，按 `workspace_scope.project_path` 过滤。
- **票 01–04 保留**：NAV 采集器、非法 NAV、`message` 通道、回执仍是网关 fork 缺口；12 个锚点已就位，但 `fork/navigation.py` 尚未实现 `NavCollector` / `extract_nav_marker`。
- **票 06 保留**：只改扩展；不再依赖票 05。
- **票 09 基线**：改为 v0.4.2；新增取消/复位/重连断言。

## 3. 关键实现备注

- 运行时必须用 repo `.venv`（`/Users/ftl/Documents/workspace/ai-model/nanobot/.venv`）；`/tmp/nanobot-v042/.venv` 会把 `sys.path` 指向 bare v0.4.2 worktree，加载不到 `nanobot/fork/`。repo venv 的 health `version` 显示 `0.3.5` 是 editable metadata，实际代码为 v0.4.2 + 12 `FORK-HOOK`。

- `hydrate()`（`outbound_delivery.py:174`）只发 `goal_state` / `goal_status`，**不推送 transcript**；扩展 attach 后必须自己拉 `/api/sessions/{key}/webui-thread`。
- 网关重启会换 bootstrap token；冒烟脚本必须重新拉 `/webui/bootstrap`，否则 `/api/sessions` 与 thread 接口 401。
- `/api/sessions` 返回的是 workspace 范围，不是用户范围；`project_locked` 恒为 `true`，`handle` 为 session handle。
- `navigation` 帧与 `delta`/`stream_end` 的 `turn_id` 已在同一连接内验证；扩展的旧轮过滤可直接用 `turn_id`。
