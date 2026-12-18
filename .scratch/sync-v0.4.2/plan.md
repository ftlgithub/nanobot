---
status: ready
owner: DCT
target: v0.4.2
source_baseline: v0.3.5 (1bb712d3)
---

# 计划：同步上游 v0.4.2，重切票 13，再实施

## 背景

本地 `main` = `v0.3.5` + 54 个本地提交（fork 补丁层、离线打包、语音文档）。上游已发布 `v0.4.2`（`0dc8679ed`，2026-11-21），从 `v0.3.5` 起领先 **953 个提交 / 2,369 个文件 / +292,849 −89,563 行**；`upstream/main` 又比 `v0.4.2` 多 141 个未发版提交。差距属于跨两个 minor 的架构级重构，直接追 main 风险更高，本计划固定以 **v0.4.2** 为目标。

关键判断：票 05（取消终止事件）上游已实现；票 07/08 与上游 stale reconnect / interrupted-turn 修复重叠；票 01–04 的 NAV 能力上游完全没有，仍需 fork 实现，但锚点全部要按 0.4.2 重算。

## 已完成（阶段 1）

- 可回滚部署点：分支 `release/0.3.5-dct`、标签 `v0.3.5-dct.1`，均指向 `b2db7de15`（0.3.5 运行时基线）。
- 两笔打包提交已落在 `main`：`f8f864927`（installer + nbctl）、`421ee62b7`（bundle assembler）。
- `main`、`release/0.3.5-dct`、`v0.3.5-dct.1` 已推送 gitlab 与 origin，双远端 `ls-remote` 核对一致。
- origin 的 SSH 通道不可用（`198.18.0.40:22 Connection closed`），本次走 HTTPS + `gh` 凭据；后续推送需继续用 HTTPS，或修好 SSH。

## 阶段 2：同步到 v0.4.2

### 2.1 建立同步分支

```bash
git switch -c sync/v0.4.2 main
```

- 工作区只需保留未跟踪的 `.agent/`、`.omo/`、docx；被跟踪的树必须是干净的。
- `main` 与两个远端保持当前提交，作为回滚参照，不在原分支上直接 rebase。

### 2.2 重放 54 个本地提交

```bash
git rebase --onto v0.4.2 v0.3.5 sync/v0.4.2
```

- 54 个提交全部线性（无 merge），`rerere.enabled=true` 已开，重复冲突会自动复用解法。
- `packaging/` 是纯本地目录（v0.3.5 与 v0.4.2 都不存在），重放时为纯新增，不会与上游冲突。
- `.scratch/*` 在 `main` 跟踪 34 个文件，`v0.3.5` / `v0.4.2` 都是 0 个；rebase 会重放本地提交把它们带回来，**不会消失**。本文件未跟踪，不受影响；若要清理旧 `.scratch`，需单独提交删除，不能指望 rebase。

### 2.3 按 v0.4.2 重建锚点（不要沿用旧 main 的清单）

> 本节行号均以 `v0.4.2`（`0dc8679ed`）为准，2026-12-03 用 `git show v0.4.2:<path>` 核对。
> 旧 `main` 的 15 个锚点里，8 个落在 v0.4.2 已删除/重构的代码上；先做“作废/迁移”判定，再贴钩子。

**先处理阻塞项（不做这一步，网关起不来）：**

- `nanobot/fork/user_session.py` 依赖 `nanobot.webui.user_session_map.get_instance`，该模块在 v0.4.2 **不存在**（`git cat-file -e v0.4.2:nanobot/webui/user_session_map.py` 失败）。
- `nanobot/fork/__init__.py:10` 的 `from nanobot.fork.user_session import get_instance as get_user_map` 会让 `import nanobot.fork` 直接 `ModuleNotFoundError`。
- 处理：删除 `fork/user_session.py`，把 `fork/__init__.py` 的导出清空/改为不依赖上游 user map；同时删掉 `webui/inbound_commands.py`、`webui/ws_http.py` 里对 `get_user_map` 的 import 与调用（见下表“作废”行）。

**锚点表（v0.4.2）：**

| 文件（v0.4.2 行数） | 现有锚点 | 处置 | 新落点 |
|---|---|---|---|
| `nanobot/webui/ws_http.py` (1663) | 7：`fork-cors-constant` + 4×`fork-cors-bootstrap` + `fork-user-map-filter` + `fork-user-map-dissociate` | **全部作废**：`http_utils.py` 已无 `cors_origin` 参数，bootstrap 不再发 CORS 头；`user_session_map` 已删除 | 无（可选保留 1 个新钩子，见 2.3.1） |
| `nanobot/agent/loop.py` (2667) | 3：`fork-nav-stream`、`fork-err-mask`、`fork-nav-persist` | 重锚 + 新增 1 | `fork-nav-stream` → 1339–1349（`pending_stream_content` / `max_iterations` 流式分支）；`fork-err-mask` → 2286 之后（`ctx.stop_reason` 已赋值）；`fork-nav-persist` → 1991 `_assemble_outbound`；**新增** `fork-nav-bind` → 1230–1232 的 `turn_scope_stack.callback(...)` 旁 |
| `nanobot/agent/runner.py` (1572) | 0 | 新增 2 | `fork-nav-collect` → 555（`build_assistant_message` 之前，工具轮）；666（`clean = hook.finalize_content(...)` 之后，最终回答）。708/1391 是空响应重试与中断分支，若也产出最终回答，用同一函数补点，保证每个出口都剥离 |
| `nanobot/webui/inbound_commands.py` (1342) | 1：`fork-user-map-associate` | **作废** associate；新增 `fork-nav-ack` | `fork-nav-ack` → `dispatch` 336 顶部 |
| `nanobot/channels/websocket/runtime.py` (1154) | 1：`fork-nav-dispatch` | **移走**：v0.4.2 的 `send*` 只委托 `self._outbound`，帧构造在 `webui/outbound_delivery.py` | runtime 行改为 0 |
| `nanobot/webui/outbound_delivery.py` (677) | 0 | 新增 1 | `fork-nav-dispatch` → `_send_message` 488（发 `message` 前发 `navigation`）；`_message_payload` 447 只负责文本 |
| `nanobot/channels/manager.py` (1249) | 2：`fork-nav-send` | 重锚 | `_send_once` 1059：`StreamEndEvent` 分支 1078 加一处；在 1080 的 `not isinstance(StreamedResponseEvent)` 之前新增 `StreamedResponseEvent` 分支加第二处 |
| `nanobot/agent/tools/message.py` (260) | 0 | 新增 1 | `fork-nav-tool` → `OutboundMessage(` 230 之前 |
| `nanobot/agent/turn_delivery.py` (520) | 0 | 无需钩子 | `_turn_outcome` **仍存在**（82）；`cancelled()` 新增（416）。票 05 作废 |
| `nanobot/webui/outbound_wire.py` (358) | 0 | 无需钩子 | `encode_turn_end` 在 325 |
| `nanobot/apps/cli/service.py` (1495) | 1：`fork-cli-apps-offline-catalog` | 重锚并补回本地回退 | `get_app()` 616：v0.4.2 只查 catalog、404 就抛；钩子需恢复 `try/except` + `self._load_installed()` 回退整块 |
| `nanobot/fork/__init__.py` / `fork/user_session.py` | — | **删除/改指** | 见上方阻塞项 |

**数量对账：** v0.4.2 上预计 **12 个锚点**（loop 4 + runner 2 + message 1 + inbound 1 + manager 2 + outbound_delivery 1 + cli 1；`fork/__init__.py` 只是正文提到 `# FORK-HOOK`，不算锚点）。若保留 2.3.1 的可选 CORS 钩子则为 13。旧文档的“16 个”与“1 个在 `fork/__init__.py`”都不成立，必须按 `git grep "FORK-HOOK:"` 重写。

### 2.3.1 CORS 钩子判定（结论：删除，不影响导航）

**结论：5 个 CORS 钩子全部删除；当前导航功能不受影响。** 唯一会失去的是“扩展被重载后、内容脚本孤儿状态下直接 fetch bootstrap”的兜底路径，不属于正常导航链路。

证据链：

1. **CORS 钩子只给 `/webui/bootstrap` 的响应加 `Access-Control-Allow-Origin: *`**，不改认证。`fork/cors.py` 只有 `CORS_ALLOW_ALL="*"` 和 `cors_header()`；`ws_http.py` 的 4 处 `cors_origin=CORS_ALLOW_ALL` 全在 bootstrap 的 401/403/429/成功响应上。
2. **扩展正常路径不经过 CORS**：`content/websocket.js` 的 `NanobotBootstrapper.bootstrap()` 先走 `chrome.runtime.sendMessage({type:'BOOTSTRAP'})`，由 `background/service-worker.js` 的 `handleBootstrap()` 用 SW `fetch` 请求 `http://<gateway>/webui/bootstrap`。manifest 有 `host_permissions: ["http://*/*", ...]`，SW fetch 不受页面 CORS 限制。
3. **认证也不依赖 CORS**：v0.4.2 的 `is_local_browser_request()`（`http_utils.py:303`）只检查 TCP peer 是否 loopback、`Host` 是否 loopback、转发头是否 loopback；SW 请求到 `127.0.0.1` 全部满足，因此即使没有 `token_issue_secret` 也能拿到 token。
4. **导航本身不走 HTTP**：导航是 WS `navigation` 帧 → content script `handleNavigationCommand()` → `location.href`。v0.4.2 的 WS 握手（`ws_http.py:_authorize_websocket_session` 776）只校验 token，不校验 `Origin`；`websocket_requires_token` 默认 True，扩展从 bootstrap 拿 token 后照常连接。
5. **v0.4.2 已移除该能力**：`http_utils.http_response()` 不再接受 `cors_origin`，`ws_http.py` 也不再 import `nanobot.fork.cors`。硬保留需要改上游 `http_utils`，与“上游文件只留一行钩子”的约束冲突。

**可选保留（不推荐，除非产品要求孤儿扩展兜底）：** 在 `nanobot/webui/http_utils.py:http_response()` 加 1 个新钩子 `fork-cors-bootstrap-response`，仅对 bootstrap 响应补 `Access-Control-Allow-Origin: *`。这会重新引入上游已删除的行为，且需要单独回归“扩展重载后不刷新页面仍能 bootstrap”；不做也不影响导航。

**验收口径（删除后必须过）：** 加载扩展 → 打开平台页 → 面板完成 bootstrap → WS 连接 → 说“打开视频监测” → 页面实际跳转。这条通过即证明导航未受 CORS 删除影响。

### 2.4 更新 fork 文档与符号对照

- `docs/fork-integration.md`：
  - 删除 `fork-cors-*`（5 个）与 `fork-user-map-*`（3 个）两节，以及 `fork/cors.py`、`fork/user_session.py` 的模块表行。
  - 修正 `fork-nav-dispatch` 的落点为 `nanobot/webui/outbound_delivery.py`（不是 `channels/websocket/runtime.py`）。
  - 新增 `fork-nav-bind`、`fork-nav-collect`（2 处）、`fork-nav-tool`、`fork-nav-ack`。
  - 更新所有行号：`_assemble_outbound` 1991、`encode_turn_end` 325、`TurnDelivery.cancelled()` 416（调用点 `loop.py:1678`）、`_turn_outcome` 仍存在（82，不要写“已删除”）。
  - 行为契约删掉 CORS/user-map 两条，补一条“bootstrap 在无 CORS 头的 SW 路径下可用，导航走 WS 不依赖 CORS”。
- `git grep -n "FORK-HOOK:"` 与文档逐条对齐；v0.4.2 上数量应为 **12**（不含可选 CORS 钩子），不再写 16。
- 同步修正扩展仓库 `.scratch/nav-stop-session/plan.md` 里“delta/stream_end 已带 turn_id”的错误前提（v0.4.2 仍未带，见阶段 3）。

### 检查点 A

- `pytest tests/agent tests/fork -q` 通过（按仓库现有环境运行）。
- `ruff check nanobot/` 与 `uv run --no-sync basedpyright` 通过。
- `cd webui && bun run test` 通过。
- 锚点清单与代码一致，无残留旧行号引用。

## 阶段 3：契约验证（决定票 05/07/08 去留）

起 0.4.2 网关，用扩展做一次 WS 冒烟，逐项核对：

- `turn_end.outcome="cancelled"` 在 `/stop` 后可见，且带正确 `turn_id`。
- `goal_status` 的 running/idle 序列不再吞掉终止信号。
- `turn_id`/`chat_id` 在入站命令与出站帧之间映射正确。
- `navigation` 帧（`_navigation` metadata）仍能到达扩展。
- **CORS 删除后的 bootstrap 链路**：扩展 SW `BOOTSTRAP` → `/webui/bootstrap` 成功拿到 token（无 `Access-Control-Allow-Origin` 也能读），WS 连接成功，导航帧实际触发页面跳转。
- **WS 握手不因页面 Origin 被拒**：从平台页（`http://192.168.12.89:9880`）发起、带 token 的 WS 能连上。
- **`delta` / `stream_end` 仍不带 `turn_id`**（v0.4.2 `outbound_delivery.py:561/574` 只有 `stream_id`）；据此决定票 07 是给流帧补 `turn_id`，还是扩展改用 `stream_id` 关联。
- 重连后 `session_updated` / `attached` 行为，以及服务端会话恢复是否覆盖扩展的 24h 本地缓存策略。
- **`user_session_map` 删除后的替代**：确认 `session_list_index` / `workspace scope` 是否已经承担“按用户过滤会话”；若没有，票 08 的“谁负责恢复”要重新定义，而不是照搬旧 map。

产出：一份“上游已覆盖 / 仍需扩展侧修”的对照表。

### 检查点 B

- 三条缺陷路径（NAV 多轮交付、停止复位、重连恢复）各有明确的“已修/待修”结论。
- 扩展与 0.4.2 网关能完成一次完整对话、一次 `/stop`、一次断线重连。

## 阶段 4：按 0.4.2 重切票（不写功能代码）

| 票 | 处置 |
|---|---|
| 01 NAV 工具轮交付 | 保留；按 0.4.2 重锚（runner 落定 + loop 终局采集 + message 工具） |
| 02 无效导航可见 | 保留，依赖 01 |
| 03 message 工具通道 | 保留，依赖 01 |
| 04 导航回执 | 保留（跨网关/扩展两仓库），依赖 01 |
| 05 取消终止事件 | **作废**：上游 `delivery.cancelled()` 已实现 |
| 06 停止复位 + 已取消态 | 缩围为扩展侧：不置处理态、不覆盖 `_activeTurnId`、不触发队列；消费 `cancelled` |
| 07 丢弃旧轮帧 | 验证后重评：v0.4.2 的 `delta`/`stream_end` **仍不带 `turn_id`**（`outbound_delivery.py:561/574` 只有 `stream_id`）。若上游没有在别处解决串答案，仍需网关给流帧补 `turn_id`，或扩展改用 `stream_id` 关联；不能默认“只剩扩展侧” |
| 08 重连恢复会话 | 重评：`user_session_map` 已删除，会话列表改由 `session_list_index` + workspace scope 管理；先确认谁负责“按用户/按工作区”恢复，再定扩展缓存策略 |
| 09 e2e 验收 | 基线改为 0.4.2，新增取消/复位/重连断言 |

同时更新扩展仓库 `.scratch/nav-stop-session/` 的 `spec.md`、`plan.md`：锚点、Sync constraint、frontier。

### 检查点 C

- 票间阻塞边自洽，frontier 明确（预计 01 / 06 / 08）。
- 无票引用已删除代码或旧行号。

## 阶段 5：实施与回归

1. 01 → 并行 02/03/04；06 → 07；08 独立并行；09 收尾。
2. 每票完成跑对应测试：网关 `pytest tests/agent tests/fork`；扩展 `node --test content/test/`。
3. 全量 e2e（wanka `agent-e2e`）：导航、停止、重连三域；重点看“已取消”可见、旧答案不串轮、重连回到原会话。
4. 代码评审后合并到 `main`。

### 检查点 D

- e2e 报告通过，票 13 的验收故事全部有证据。
- 无类型/测试回归。

## 阶段 6：版本与打包（验证之后，原阶段 2 第 5 项后置）

**结论：可以后置，而且应该后置。**

理由：

- 验证只需要源码和运行环境，不需要 tarball；先把代码契约跑通，再决定发布形态。
- `packaging/` 是纯本地目录（上游 v0.3.5 与 v0.4.2 都没有），版本号和文档改动不会增加 rebase 冲突面，后置没有额外代价。
- 版本号、tarball 名、SHA 一旦提前改，验证期间每改一次都要重打重记；放在 e2e 之后只做一次。

步骤：

1. 定版本：`0.4.2-dct.1`（`pyproject.toml` 保持上游 `0.4.2`，包名/文档带 `-dct.1` 后缀；如决定直接覆盖 `0.4.2`，需同步所有引用）。
2. 更新 `packaging/INSTALL.zh-CN.md`、`packaging/RELEASES.md`、`packaging/build.sh` 中的版本字样与 tarball 命名。
3. 重打主包 + extras（+ STT/TTS，如需），记录新 SHA-256。
4. `packaging/build-bundle.sh --check` 校验分发包一致性。
5. 干净用户目录做一次安装冒烟（`install.sh` 与 `install-interactive.sh` 各一次）。
6. 更新 `docs/fork-integration.md` 的版本说明，提交并推送 gitlab + origin。

### 检查点 E

- 三个 tarball 校验和、尺寸、文件名与 `RELEASES.md` 一致。
- 干净环境安装后 `nanobot --version`、`nbctl.sh status`、网关 `/health` 正常。
- 远端双推完成并 `ls-remote` 核对。

## 需要拍板的决策

1. **同步方式**：推荐 rebase（54 个线性提交，历史干净）；冲突失控时退化为 merge 一次。
2. **版本命名**：推荐 `0.4.2-dct.1`。
3. **release 分支时机**：建议阶段 6 完成后把 `release/0.3.5-dct` 之外的新分支（如 `release/0.4.2-dct`）建在新发布点，不要现在移动旧分支。
4. **票 07/08 范围**：等阶段 3 对照表出来再定，不提前承诺。
5. **CORS 钩子**：推荐删除 5 个（v0.4.2 已移除该能力，导航不依赖 CORS）。只有产品明确要求“扩展重载后不刷新页面仍能 bootstrap”时，才加 1 个 `fork-cors-bootstrap-response` 钩子。
6. **user-map 钩子**：推荐 3 个全部作废，跟随上游的 workspace/session 所有权模型；不要为了保留旧行为去重建一张与上游并行的 user↔session map。若确认按用户隔离仍是产品硬需求，再在 `session_list_index` / `session_projection` 上重写，并单独立票。

## 回滚

- 代码回滚点：`release/0.3.5-dct` / `v0.3.5-dct.1`（`b2db7de15`，双远端已有）。
- `sync/v0.4.2` 是临时分支，失败可整体丢弃，不影响 `main`。
- rebase 中断用 `git rebase --abort`；已推送的 `main` 不改写。

## 风险

- **`fork/user_session.py` 是阻塞项，不是风险**：`nanobot.webui.user_session_map` 在 v0.4.2 不存在，`import nanobot.fork` 会直接失败；必须在阶段 2 删除/改指，否则检查点 A 的测试和阶段 3 的冒烟都起不来。
- **CORS 删除的已知取舍**：正常导航（SW bootstrap → WS → 导航帧）不受影响；只失去扩展重载后内容脚本直接 fetch bootstrap 的兜底。若产品要求保留该兜底，加 1 个新钩子并单独回归，见 2.3.1。
- **`ws_http.py` 仍是最大冲突点（1,663 行）**，但 v0.4.2 里它的 7 个旧锚点（CORS + user-map）已全部作废；不要按旧清单硬贴。
- **`fork-nav-dispatch` 换了文件**：v0.4.2 的帧构造在 `webui/outbound_delivery.py`，`channels/websocket/runtime.py` 只做委托；贴错文件会导致导航帧根本不发。
- **`get_app()` 的离线回退变大了**：v0.4.2 的 `get_app` 只查 catalog、404 就抛；钩子不能只包 `try/except`，要把 `self._load_installed()` 的本地回退整块补回来。
- 扩展与 0.4.2 的 WS 契约需实测，不能凭编码器存在判断兼容；尤其 `delta`/`stream_end` 仍无 `turn_id`，票 07 不能按旧假设实现。
- 上游修复了取消语义后，扩展侧“已取消”提示的触发点可能变化，票 06 不能照旧实现。
