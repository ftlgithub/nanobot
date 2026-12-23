# Spec: 恢复用户↔会话隔离（nanobot 网关 + chrome-extension）

## Problem Statement

v0.3.5 的 nanobot 网关按 `user_id` 隔离 WebUI/扩展会话：每个用户只看到自己的会话（以及没有归属的 legacy 会话）。v0.4.2 升级把 fork 的用户↔会话映射当成过时代码删掉，但没有替代实现：`new_chat` 不再记录归属、`/api/sessions` 不过滤、删除会话不清理归属；chrome-extension 也同步去掉了列表请求的 `user_id` 参数。结果是同一网关、同一 workspace 下所有用户都能看到彼此的全部会话，扩展切换账号后列表也不隔离。此外 v0.4.2 新增的 `fork_chat` 会新建会话，若不继承归属，fork 出的会话同样对所有用户可见。

## Solution

在 v0.4.2 上恢复 v0.3.5 的用户↔会话隔离，接口契约保持不变：

- 网关维护 `session_key → user_id` 映射：`new_chat` 按 envelope `user_id` 建立关联；`fork_chat` 继承源会话归属（源无映射则 fork 也无映射）；删除会话时清理映射；网关启动后清理不存在的会话的陈旧映射。
- `GET /api/sessions?user_id=<id>` 按用户过滤：映射到本人的会话可见，映射到他人的会话隐藏，无映射的 legacy 会话可见；不带 `user_id` 时保持全量列表（WebUI/兼容客户端）。没有 `user_id` 的新会话保持无映射（legacy）。
- 映射存到当前实例数据目录（`<data_dir>/webui/user_session_map.json`）；首次加载时若新文件不存在，从旧 `~/.nanobot/workspace/user_session_map.json` 一次性导入，旧文件保留不动。
- chrome-extension 所有会话列表请求重新携带当前用户 `user_id`（`/api/sessions?user_id=...`），保持 `new_chat` envelope 的 `user_id`；用户切换继续 reload 扩展，并补齐直接调用列表接口的路径。
- 更新 fork 集成文档中“fork 不保留并行 user↔session 映射”的过期说明；补网关单测/HTTP 测试、扩展测试与跨仓 e2e 验收。

## User Stories

1. 作为扩展用户 A，我只看到自己创建的会话和无归属的 legacy 会话，看不到用户 B 的会话，这样我的会话列表不会混入他人数据。
2. 作为扩展用户 B，我同样只看到自己的会话，与 A 互不可见，这样多用户共用同一网关时不串号。
3. 作为扩展用户，我在 A 账号新建会话后刷新页面或换设备登录 A，仍能看到并恢复该会话，因为它已绑定到 A。
4. 作为扩展用户，我 fork 一个会话后，新会话仍只对我可见，不会因为 fork 变成所有人可见的 legacy 会话。
5. 作为扩展用户，我删除自己的会话后，其归属记录一并清理，后续列表与映射文件里不再残留该会话。
6. 作为 WebUI 用户（浏览器直接访问、不带 `user_id`），我仍能看到全部会话并正常新建/删除，行为不变。
7. 作为从 v0.3.5 升级的用户，我历史会话的归属自动从旧映射文件导入，升级后隔离立即生效，无需手工迁移。
8. 作为运维者，网关启动后会自动清理已不存在会话的陈旧映射，映射文件不会无限膨胀。
9. 作为扩展用户，我在同一浏览器切换账号后，扩展重新加载并以新用户的身份拉取会话列表，不残留上一个用户的会话。
10. 作为扩展用户，在 `user_id` 为空或未登录时，列表请求不携带空的 `user_id` 参数。
11. 作为维护者，接口契约保持 `new_chat.user_id` 与 `/api/sessions?user_id=` 不变，两仓可分别开发与发布。
12. 作为维护者，映射文件原子写入、损坏或不可写时不崩溃（按空映射/内存映射降级并可恢复），不同数据目录的网关实例互不干扰。
13. 作为维护者，`fork-integration.md` 的 hook 清单与行为契约反映新的映射模块与挂点，hook 计数断言与实际一致。
14. 作为测试人员，我能在同一网关上用两个不同 `user_id` 的客户端验证：各自 `new_chat` 后会话列表互不可见、删除后映射清理、不带 `user_id` 的 WebUI 仍看到全部。
15. 作为现场使用方，`main/` 离线包与本功能交付重出单列一张 hold 票，按发布节奏执行，不阻塞本功能合入。

## Surface

backend

- 网关侧是 WebUI HTTP/WS 接口与持久化映射；chrome-extension 侧只改列表请求参数、缓存透传与刷新逻辑，不新增界面、布局或样式。两仓都跳过 PROTOTYPE。

## Design System

- mode: existing
- source: n/a（backend，无界面改动；扩展沿用现有会话选择器与 DOM）
- constraints: 不新增设计 token/组件；不改 WebUI 与扩展的视觉与交互布局；不引入第三方依赖（扩展仅 Node 内置测试运行器）。

## UX Decision Brief

n/a（backend；扩展无可见 UI 变化）

## Design

n/a

## Test Plan

- Given 会话 `S1` 映射到 `user-a`、`S2` 映射到 `user-b`、`S3` 无映射 / When `GET /api/sessions?user_id=user-a` / Then 返回 `S1` 与 `S3`，不返回 `S2`；`user_id=user-b` 返回 `S2` 与 `S3`。
- Given 同上 / When `GET /api/sessions`（不带 `user_id`） / Then 返回 `S1`、`S2`、`S3` 全部（WebUI 兼容）。
- Given 客户端发送 `new_chat` 且 envelope 携带 `user_id=user-a` / When 收到 `attached` / Then 该新会话已映射到 `user-a`；`/api/sessions?user_id=user-b` 看不到它；envelope 缺 `user_id` 或为空时新会话保持无映射（legacy）。
- Given 会话 `S1` 映射到 `user-a` / When 通过已认证 WebUI mutation 删除 `S1` 成功 / Then 映射中不再有 `S1`；删除被自动化任务阻塞（`deleted=false`）时映射保留。
- Given `S2` 映射到 `user-a` / When 用户 `user-b` 或 `user-a` 发起 `fork_chat` 从 `S2` 派生新会话 / Then 新会话映射到 `user-a`；从无映射会话 fork 时新会话无映射。
- Given 映射文件中有已不存在于当前数据目录会话库的键 / When 网关启动（在 WebUI 归档导入与 recovery 扫描之后） / Then 启动 GC 移除这些陈旧键，现存会话（含已归档会话）的映射保留；GC 失败不影响网关启动。
- Given 已归档会话在映射中有条目、另有陈旧键 / When 网关启动完成 WebUI 归档导入与恢复扫描后触发 GC / Then 已归档会话映射保留（有效集用导入后现存持久会话键集，不用启动前快照），只清理真正不存在的键。
- Given 客户端发送 `new_temporary_chat` 且 envelope 携带 `user_id=user-a` / When 收到 `attached`（`temporary=true`） / Then 不创建映射（映射文件中无该临时会话键），该临时会话不进入任何 `/api/sessions` 列表（带/不带 `user_id` 均不可见），也不因 legacy 规则对其他用户可见。
- Given `/api/sessions` 列表响应构造 / When 依次请求带/不带 `user_id` 的列表 / Then 过滤只在唯一的列表响应构造路径生效（快照与分配句柄两种渲染分支一致），无分页/automation 等第二条会话列表路径绕过过滤。
- Given 新映射文件不存在且旧 `~/.nanobot/workspace/user_session_map.json` 存在 / When 网关首次加载映射 / Then 新文件被创建并导入旧文件中的有效 `会话键 → user_id` 条目，旧文件内容与位置不变；新文件已存在后再次启动不重复导入（已删除的映射不会复活）。
- Given 新旧映射文件均为非法 JSON 或不可写 / When 加载/写入映射 / Then 网关不崩溃（按空映射或内存映射降级），日志给出可读告警，后续写入可恢复持久化。
- Given 两个网关实例使用不同 `config.json`（不同 data_dir） / When 分别读写映射 / Then 各自映射文件独立，互不覆盖。
- Given 扩展 `SessionApi.listSessions('user-a')` / When 发起请求 / Then URL 为 `/api/sessions?user_id=user-a` 且 `user_id` 经过 URL 编码；不传或传空串时请求 `/api/sessions`（无查询参数）。
- Given 扩展 `SessionCache.fetchSessions('user-a')` / When 拉取列表 / Then 把 `'user-a'` 透传给列表 API；既有缓存/回退行为不变。
- Given 扩展检测到当前登录用户 / When 启动、恢复活跃会话、定时同步、切换会话列表时调用列表接口 / Then 所有调用都携带当前 `user_id`；`new_chat` envelope 仍携带 `user_id`。
- Given 扩展当前用户从 A 切换到 B / When 用户监控检测到变化 / Then 扩展 reload 并以 B 的 `user_id` 重新拉取列表，不显示 A 的会话。
- Given 跨仓 e2e（真实网关 + 两个不同 `user_id` 的 WS 客户端 + 无 `user_id` 的 WebUI 客户端） / When 两个用户各自 `new_chat` 并拉取列表、删除其中一个会话、再以无 `user_id` 拉取 / Then 两个用户列表互不可见（仅见各自会话与 legacy）、删除后映射清理、无 `user_id` 仍看到全部。
- Given 文档 / When 阅读 `docs/fork-integration.md` / Then 不再声称 fork 不保留 user↔session 映射，hook 清单包含映射的新增挂点，hook 计数与 `git grep "FORK-HOOK:" -- nanobot` 的实际数量一致，行为契约描述新的隔离规则。
- **结构断言**：
  - 映射的读写/迁移/GC/过滤逻辑集中在 `nanobot/fork/` 下的单一模块，网关挂点只做薄调用（静态扫描/单测断言不得在 WebUI 内另建第二份映射存储或过滤规则）。
  - 扩展所有会话列表请求都经同一个会话 API 方法并携带当前用户 `user_id`（单测断言调用参数与请求 URL）。
  - 文档中的 hook 数量断言与仓库实际 `FORK-HOOK:` 数量一致。

## Implementation Decisions

- **映射存储**：`<data_dir>/webui/user_session_map.json`，内容为 JSON 对象 `{"<session_key>": "<user_id>", ...}`（键形如 `websocket:<uuid>`）；`data_dir` 取当前实例 `config.json` 的父目录（与 v0.4.2 会话库/WebUI 状态同根，支持 `--config`/`--home` 多实例隔离）；按解析后的文件路径缓存实例（同进程同 data_dir 共用，不同 data_dir 互不干扰）。
- **旧数据迁移（owner 2026-12-22）**：首次加载时若新文件不存在，读取旧 `~/.nanobot/workspace/user_session_map.json`（v0.3.5 硬编码路径，取 `get_home_path()/workspace/`），把字符串键值对导入并原子写入新文件；旧文件保留不动；旧文件缺失或损坏则跳过（日志告警），按空映射继续；新文件一旦存在不再读取旧文件。
- **持久化健壮性**：进程内锁 + 同目录临时文件 + `os.replace` 原子写，文件权限 0600；写入失败只记录告警并保留内存映射，不阻塞鉴权/请求；新建文件损坏按空映射加载并告警，不主动覆盖直到下一次写入。
- **过滤规则（owner 2026-12-22，保持 v0.3.5）**：仅当请求带非空 `user_id` 时过滤会话列表——无映射（legacy）可见、映射到本人可见、映射到他人隐藏；`user_id` 为空或缺失时返回全量（WebUI/兼容客户端）；响应结构与字段不变，仅按映射过滤 `sessions` 数组。过滤只落在唯一的 `/api/sessions` 列表响应构造路径（快照与分配句柄两条渲染分支共用同一 payload 构造）；不存在分页或 automation 等第二条会话列表路径（票验收静态核验）。
- **关联挂点**：`new_chat` 成功采纳 workspace scope 后，若 envelope 的 `user_id` 为非空字符串，则把新会话键关联到该 `user_id`；缺失/空/非字符串不建立映射（保持 legacy）。`fork_chat` 成功创建新会话后读取源会话 owner：源有映射则新会话继承同一 `user_id`，源无映射则新会话也无映射（不按请求者绑定）。`new_temporary_chat` 是瞬态非持久会话：不建立映射、不写映射文件、不进入 `/api/sessions` 列表（因此也不因 legacy 规则可见），不参与启动 GC 的有效键集合。
- **删除清理**：已认证 WebUI `session.delete` mutation 成功删除持久化会话后移除对应映射；因自动化任务阻塞而 `deleted=false` 时不清理。
- **陈旧映射 GC**：网关启动流程在 WebUI 归档导入（`ensure_webui_session_archives`）与恢复扫描（`recovery.scan`）完成之后执行 GC，有效键集合取此时当前 data_dir 会话库中全部持久会话键（含已归档会话、含旧数据导入后的现存会话，不含瞬态临时会话），清理映射中的不存在键并持久化；不得使用启动前/归档导入前快照（否则会误删已归档会话映射）；GC 异常记录告警、不阻止启动。
- **身份边界**：`user_id` 仍由客户端在 query/envelope 提供；它只做会话列表分区，不是安全边界（持有 API token 者可伪造或直接按 key 访问会话），与 v0.3.5 一致；服务端认证身份替代 `user_id` 另立需求。
- **扩展侧**：列表 API 方法接受可选 `userId`，非空时拼 `/api/sessions?user_id=<encodeURIComponent(userId)>`，空时省略查询参数；会话缓存 `fetchSessions(userId)` 透传而不忽略；所有列表调用点（初始化、恢复活跃会话、定时同步、会话选择器）传入当前用户；`new_chat` envelope 继续带 `user_id`；用户变化继续 reload 扩展；`setUserId` 同时更新会话 UI 与同步用户。
- **跨仓契约**：保持 `new_chat.user_id` 与 `/api/sessions?user_id=` 参数名与字段不变；nanobot 网关先合入，扩展契约已冻结可用桩并行开发，跨仓 e2e 最后验证。
- **文档**：更新 `docs/fork-integration.md`：删除“fork does not keep a parallel user↔session map”的过期说明，补映射模块与挂点、修正 hook 数量/清单不一致，行为契约写清 legacy 规则、`user_id` 非安全边界、`new_temporary_chat` 瞬态会话不进列表/不建映射、过滤仅作用于 `/api/sessions` 列表构造单一路径（无分页/automation 旁路）；`GLOSSARY.md` 如涉及会话归属术语同步补条目。
- **架构命中**：required —— 新建 fork 映射模块与持久化文件、改变 `GET /api/sessions` 与 `new_chat`/`fork_chat`/删除的公共行为、跨 nanobot 与 chrome-extension 两仓、新增多个 FORK-HOOK 调用点；architect-butler 轻审结论（item 120）：可开工、无 Blocker、票序无需重排；4 条 Should-fix 已落（ADR 编号、启动 GC 落点、`new_temporary_chat`、列表过滤单一路径核验）。ADR 编号为 **ADR-0003**「用户会话归属映射 + legacy 可见性 + 非安全边界」（Proposed，architect 另开 item 撰写；与 ADR-0002 的 WebUI 鉴权/信任边界不同，不阻塞开工）。

## Out of Scope

- 用服务端认证身份（token→user）替代 query/envelope `user_id`。
- 按 session key 直接访问会话内容（thread/context/media 等）的用户级鉴权；本期只恢复 v0.3.5 的列表级隔离。
- 会话内容加密、审计日志、租户级配额或 workspace_scope 改造。
- 扩展侧任何可见 UI（当前用户标识、切换提示、设置项）。
- 重建 `main/` 离线包与重出交付目录（单列一张 hold 票，按发布节奏执行）。
- 迁移会话内容/历史消息（只迁移归属映射，旧会话键保持同形即可匹配）。

## Further Notes

- **GRILL 决策（owner 2026-12-22 经 chief 确认，9 题全部按推荐）**：
  1. legacy 可见性保持 v0.3.5：无映射对带 `user_id` 请求可见、映射本人可见、映射他人隐藏、无 `user_id` 全量。
  2. 保持 query/envelope `user_id`；不是安全边界；认证身份另立需求。
  3. 新存 `<data_dir>/webui/user_session_map.json`，首次加载新文件不存在时从旧 `~/.nanobot/workspace/user_session_map.json` 一次性导入，旧文件保留。
  4. 删除即清 + 启动后按当前 data_dir 会话键清理陈旧项。
  5. `fork_chat` 继承源会话 `user_id`；源无映射则 fork 无映射。
  6. 扩展保留用户变化 reload，并补齐所有列表调用带 `user_id`。
  7. 契约 spec 放 nanobot `.scratch/user-session-isolation/spec.md`，两仓各自 `.scratch/user-session-isolation/issues/`；nanobot 先合、扩展可并行、e2e 最后。
  8. 本期只合代码+文档，`main/` 离线包重建与交付重出单列一张 hold 票。
  9. 扩展不需要可见 UI，Surface=backend，跳过原型。
- **旧映射事实**：v0.3.5 映射硬编码在 `~/.nanobot/workspace/user_session_map.json`（本机现存 58 条，值为 admin/administrator 与测试用户）；v0.4.2 数据目录是 `config.json` 父目录（默认 `~/.nanobot`，安装默认 `$PREFIX/data`），会话库在 `<data_dir>/sessions/<workspace-id>/sessions.sqlite3`，会话键同为 `websocket:<uuid>`，可直接按 key 迁移。
- **跨仓依赖顺序**：nanobot 票 01（映射模块）→ 02（网关挂点）→ 03（fork 继承 + 启动 GC）→ 04（文档 + 网关 e2e）；chrome-extension 票 01（API/缓存带 user_id）→ 02（全调用点与用户切换）可先用桩与 nanobot 并行；chrome-extension 03（跨仓 e2e）依赖 nanobot 04 与扩展 02。nanobot 05（交付重出）为 hold，按发布节奏执行。
- **为什么 01/02 互相独立**：两仓的契约只有 `new_chat.user_id` 与 `/api/sessions?user_id=` 两个名字且已冻结，扩展可用桩验证请求形状与缓存透传，不必等网关合并；真正的互不可见行为由跨仓 e2e 票兜底。
- **已知取舍**：legacy 无映射会话对所有带 `user_id` 的请求可见是 v0.3.5 的兼容行为；旧会话能否恢复隔离取决于迁移文件里是否已有对应键。`user_id` 可伪造，单点网关 token 仍是实际鉴权边界。
- **交付**：`packaging/build-delivery.sh` 只刷新脚本/WebUI/文档并保留 `main/` 预构建包；交付重出单列 hold 票，不在本 feature 的 ready 队列里阻塞开发。

## 交接记录

- feature-slug：`user-session-isolation`
- spec：`nanobot .scratch/user-session-isolation/spec.md`（跨仓契约源）；tickets 分别位于 `nanobot .scratch/user-session-isolation/issues/` 与 `chrome-extension .scratch/user-session-isolation/issues/`
- nanobot 就绪票：01（映射模块，无阻塞）→ 02（网关挂点，← 01）→ 03（fork 继承 + 启动 GC，← 01+02）→ 04（文档 + 网关 e2e，← 02+03）；05（交付重出）为 hold，不进 ready 队列
- chrome-extension 就绪票：01（API/缓存带 user_id，无阻塞，跨仓契约已冻结）→ 02（全调用点与用户切换，← 01）→ 03（跨仓 e2e，← nanobot 04 + 本仓 02）
- 阻塞清单：无未决产品/架构决策；architect 轻审（item 120）结论可开工、无 Blocker，4 条 Should-fix 已落（ADR-0003 编号、GC 落点、`new_temporary_chat`、列表过滤单一路径核验）；ADR-0003 由 architect 另开 item 撰写（Proposed，不阻塞）；交付重出（nanobot 05）按发布节奏单列 hold
- 架构命中：required；architect-butler 轻审完成（item 120）；已按 item 123 解除两仓 7 票 hold 恢复 ready-for-agent
- 追加票 06（2026-12-23）：`06-extras-installed-json-version.md`，extras `installed.json` 版本写死 `0.1.2` 与资产源 `0.1.1` 不一致（05 交付重出的遗留缺陷，owner 定「发布前修」）；无阻塞、`ready-for-agent`，含 extras 包与交付产物重出（intake：`intake/20261223-0947-extras-installed-json-version.md`，ack 同名 `.ack`）
- 追加票 07（2026-12-23，发布后跟进）：`07-delivery-docs-sha-assertion.md`，`delivery.test.sh` 未把《测试交付说明》表内三个主包 sha256 钉到 `main/SHA256SUMS`（06 收口时 docs 写旧主包 sha 仍 36/0 通过）；无阻塞、`ready-for-agent`，反证要求把 `ac6af7ca…` 换回 stale `98e8d4e1…` 必须变红
