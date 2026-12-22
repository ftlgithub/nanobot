# 0003 用户↔会话归属映射 + legacy 可见性 + 非安全边界

- 状态：Proposed（2026-12-22）
- 日期：2026-12-22
- 范围：`nanobot/fork/user_session.py`（新）、`nanobot/webui/ws_http.py`、`nanobot/webui/inbound_commands.py`、`nanobot/webui/gateway_services.py`、`nanobot/cli/gateway_runtime.py`、`chrome-extension/dct-nanobot/content/`

## 背景

v0.3.5 的 nanobot 网关按 `user_id` 隔离 WebUI/扩展会话：fork 维护一份 `user_id ↔ session_key` 映射，列表按用户过滤、删除清理归属。v0.4.2 升级把这份映射当过时代码删除，但没有替代实现——`new_chat` 不再记录归属、`GET /api/sessions` 不过滤、删除会话不清理归属，`session_list_index` + `workspace_scope` 只按项目/访问模式索引、不按用户。结果是同一网关、同一 workspace 下所有用户彼此可见全部会话，`fork_chat` 新建的会话也对所有人可见，扩展切换账号后列表不隔离。多用户共用网关即串号。

## 决策

1. 恢复 `user_id ↔ session_key` 归属映射，存 `<data_dir>/webui/user_session_map.json`（JSON 对象 `{"<session_key>": "<user_id>"}`，权限 0600）；`data_dir` 取当前实例 `config.json` 父目录（支持 `--config`/`--home` 多实例隔离）。
2. 首次加载新文件不存在时，从旧 `~/.nanobot/workspace/user_session_map.json`（v0.3.5 硬编码路径）一次性导入有效字符串键值对并原子写新文件，旧文件保留不动；新文件一旦存在不再读旧文件（已删除的归属不会复活）。写入用进程内锁 + 同目录临时文件 + `os.replace` 原子替换，失败只告警并保留内存映射；损坏按空映射降级。
3. 生命周期：`new_chat` envelope 的 `user_id` 为非空字符串才关联（缺失/空/非字符串保持 legacy）；`fork_chat` 继承源会话归属（源无映射则新会话无映射，不按请求者绑定）；`session.delete` 成功（`deleted=true`）后清理，被自动化任务阻塞（`deleted=false`）时保留；网关启动在历史/归档导入与恢复扫描之后，以现存会话键集清理陈旧映射（异常只告警、不阻止启动）。
4. 列表过滤保持 v0.3.5 legacy 规则：`GET /api/sessions?user_id=` 非空时「无映射（legacy）可见、映射到本人可见、映射到他人隐藏」；`user_id` 缺失或空返回全量（WebUI/兼容客户端）；响应结构与字段不变，仅过滤 `sessions` 数组。
5. 身份仍由客户端在 query/envelope 提供 `user_id`，**明确不是安全边界**：持有 API token 者可伪造或按 session key 直接访问；服务端认证身份（token→user）另立需求。本 ADR 与 ADR-0002（WebUI 一次性 token 鉴权）是两回事——这里只是单 workspace 内的列表分区语义，不是鉴权。

## 被否方案

| 方案 | 否掉的原因 |
|---|---|
| 用服务端认证身份（token→user）替代 query/envelope `user_id` | 本期只恢复 v0.3.5 隔离；认证身份是新需求，牵动 token 体系与扩展，超出范围 |
| 收紧 legacy 规则（无映射对带 `user_id` 的请求也隐藏） | WebUI 与旧客户端不带 `user_id` 建会话，收紧会让它们升级后列表消失，破坏兼容 |
| 把 `user_id` 当安全边界做内容级鉴权 | 单点 API token 才是实际鉴权边界；按可伪造的 `user_id` 做鉴权是假安全感，且要改会话内容访问路径 |
| 按 session key 直接做内容级鉴权 | Out of Scope；本期只恢复列表级隔离 |

## 后果

- 扩展与带 `user_id` 的客户端恢复会话隔离；WebUI 与不带 `user_id` 的客户端行为不变（全量）。
- 映射文件 0600、内容为 JSON 字符串键值，无路径穿越/注入面；旧文件保留便于回滚。
- 迁移一次性：新文件一旦创建不再读旧文件，已删除归属不复活。
- 任何不带 `user_id` 的客户端新建的会话，对所有带 `user_id` 的请求可见——这是 legacy 兼容的固有边界，内容级隔离仍 Out of Scope。

## 风险

- GC 误删：启动 GC 必须落在历史/归档导入（`gateway_runtime.py` 的 `ensure_webui_session_archives`）与恢复扫描之后，用「导入后现存会话键集」为有效集；顺序错会误删已归档会话的映射。
- `new_temporary_chat` 等非持久会话入口若不在列表则无需映射，否则会以 legacy 对所有 `user_id` 可见。
- `user_id` 可伪造，单点网关 token 是实际鉴权边界；将来引入服务端认证身份需新 ADR 推翻本条的 query/envelope 语义。
