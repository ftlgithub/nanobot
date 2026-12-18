---
status: ready-to-execute
owner: DCT
target: v0.4.2
based_on: plan.md (2026-12-03)
created: 2026-12-03
scope: 阶段 2–6 + 决策 5/6
---

# 执行方案：同步上游 v0.4.2（剩余工作）

## 0. 范围

**已完成（阶段 1）**

- `release/0.3.5-dct` / `v0.3.5-dct.1` 回滚点（`b2db7de15`）。
- 打包提交 `f8f864927`、`421ee62b7` 已在 `main`。
- 双远端已推送并核对。

**本方案覆盖（未完成）**

- 阶段 2：建同步分支、rebase 54 个提交、修 `fork` 包阻塞项、重贴 12 个锚点、更新 fork 文档。
- 阶段 3：用扩展对 0.4.2 网关做契约冒烟，产出“上游已覆盖 / 仍需扩展侧修”对照表。
- 阶段 4：按 0.4.2 重切票 01–09，更新扩展仓库 spec/plan。
- 阶段 5：实施 NAV/停止/重连修复，跑单元与 e2e 回归。
- 阶段 6：版本号与离线打包。

**不在本方案**

- 票 14（长会话 runaway）、票 15（卡片提示词 / 北向 CLI 批量）。
- WebUI React 客户端改造、语音/TTS/图片、CI、多浏览器兼容。
- `main` 的改写；本方案只在临时分支推进。

**总完成定义（DoD）**

- `sync/v0.4.2` 已 rebase 完成并合并到 `main`；`main` 可回滚到 `v0.3.5-dct.1`。
- `import nanobot.fork` 正常；`git grep "FORK-HOOK:"` = 12，与 `docs/fork-integration.md` 逐条一致。
- 阶段 3 对照表完成，票 05 作废、06/07/08 范围已定。
- 票 01–04、06–09 的验收故事有证据（05 已作废）；e2e `productIssues` 清零，结论升为「可替换」。
- `0.4.2-dct.1` 打包完成，双远端推送并 `ls-remote` 核对一致。

---

## 1. 执行原则

1. **`main` 不动**：所有工作在 `sync/v0.4.2`；失败可整体丢弃。
2. **先修阻塞项，再跑测试**：`nanobot/fork/user_session.py` 不处理，`import nanobot.fork` 直接失败，检查点 A 无法开始。
3. **上游文件只留一行钩子**：业务逻辑只进 `nanobot/fork/*`；每个调用点只允许 `# FORK-HOOK: <id> — see docs/fork-integration.md`。
4. **每个 Gate 用证据关闭**：命令输出、测试摘要、`git grep` 计数、冒烟表；没有证据不算完成。
5. **锚点按函数名定位，不按行号硬贴**：行号会随冲突解决漂移，表格里的行号只用于首次定位。
6. **不顺手改上游行为**：CORS/user-map 的删除是“跟随上游”，不是重构；票 14/15 不在本次范围。

---

## 2. 决策门（开工前 10 分钟）

| ID | 决策 | 推荐 | 影响 |
|---|---|---|---|
| D1 | 同步方式 | rebase | 冲突失控时退化为 merge 一次 |
| D2 | 版本命名 | `0.4.2-dct.1` | `pyproject.toml` 保持上游 `0.4.2`，包名/文档带后缀 |
| D3 | CORS 5 个钩子 | **删除** | 导航不受影响；只失去孤儿扩展的 direct-fetch 兜底 |
| D4 | user-map 3 个钩子 | **作废** | 跟随上游 workspace/session 所有权；不重建并行 map |
| D5 | 票 07 范围 | 扩展按 `turn_id` 过滤，`stream_id` 兜底；网关不补字段 | S3-7 已确认 `delta`/`stream_end` 带 `turn_id` |
| D6 | release 分支 | 阶段 6 后建 | 不移动 `release/0.3.5-dct` |

**默认执行规则**：若未另行指定，D1–D4 按推荐执行；D5 在检查点 B 后拍板；D6 在检查点 E 后执行。

若 D3 选“保留”：追加任务 **2.4A**（在 `nanobot/webui/http_utils.py:http_response()` 加 `fork-cors-bootstrap-response` 钩子，并单独回归“扩展重载后不刷新页面仍能 bootstrap”）。
若 D4 选“保留”：追加任务 **4.6**（在 `session_list_index` / `session_projection` 上重写按用户隔离，并单独立票）。

---

## 3. 阶段 0（建议新增）：裸 v0.4.2 冒烟

> 不属于 `plan.md` 现有阶段，但建议在 rebase 前做。目的：用最小成本确认 0.4.2 的 bootstrap / WS / 停止 / 重连契约，避免把 54 个提交 rebase 进一个跑不起来的树。

### Step 0.1 建裸 0.4.2 工作树

```bash
git worktree add /tmp/nanobot-v042 v0.4.2
```

**完成判据**：`/tmp/nanobot-v042` 存在，`git -C /tmp/nanobot-v042 rev-parse --short HEAD` = `0dc8679ed`。

### Step 0.2 起 0.4.2 网关

```bash
cd /tmp/nanobot-v042
# 若工作树没有可用依赖，先 `uv sync` 一次
uv run --no-sync nanobot gateway          # 前台；端口以配置为准，默认 8765
```

**完成判据**：`curl -s http://127.0.0.1:8765/webui/bootstrap | head -c 200` 返回 JSON（含 `token` / `ws_url`）。

### Step 0.3 加载当前扩展

- `chrome://extensions` → 开发者模式 → 加载已解压的扩展程序 → `~/.nanobot/workspace/chrome-extension/dct-nanobot/`。
- 选项页把服务器地址设为 `127.0.0.1:8765`。
- 打开平台页（`http://192.168.12.89:9880/`）。

**完成判据**：面板出现、状态显示已连接。

### Step 0.4 冒烟矩阵

| 编号 | 操作 | 观察点 | 通过标准 |
|---|---|---|---|
| S0-1 | 打开面板 | 网络请求 | SW `BOOTSTRAP` 返回 token，无 CORS 报错 |
| S0-2 | 等待连接 | WS | 从平台页 Origin 连上，无 401/403 |
| S0-3 | 发一条普通消息 | 流式 | 收到 `delta` / `stream_end`，答案正常 |
| S0-4 | 点停止 | 终止事件 | `turn_end.outcome="cancelled"` 且带 `turn_id` |
| S0-5 | 重启网关 | 重连 | 扩展重连后回到原会话（或记录实际行为） |
| S0-6 | 抓一帧 `delta` / `stream_end` | 字段 | 实际：带 `turn_id` + `stream_id`（S3-7 / Phase 0 复验） |
| S0-7 | 手动注入 `navigation` 帧（可选） | 导航 | content script 执行 `location.href` |

**Gate 0（S0-1/S0-2 失败则阻塞阶段 2；其余记录即可）**

- [x] **S0-1 bootstrap 无 CORS 仍成功**：`curl -H "Origin: http://192.168.12.89:9880" http://127.0.0.1:8765/webui/bootstrap` → 200，响应无 `Access-Control-Allow-Origin`，返回 token/ws_url。证明 D3 删除安全。
- [x] **S0-2 WS 不因页面 Origin 被拒**：Python `websockets.connect(..., origin="http://192.168.12.89:9880")` 成功，收到 `{"event":"ready",...}`。
- [x] `/stop` 的 `cancelled` 语义与 `turn_id`：S3-4 实测 `turn_end{outcome:"cancelled",turn_id:"smoke-stop"}`。
- [x] 流帧 `turn_id` 现状：S3-7 与 Phase 0 复验均确认 `delta`/`stream_end` 带 `turn_id` + `stream_id`；旧代码判断错误。
- [x] 会话恢复现状：S3-8 `attach` + `goal_state`，transcript 走 HTTP `/api/sessions/{key}/webui-thread`；S3-9 `/api/sessions` 返回 workspace scope。

**清理**：`git worktree remove /tmp/nanobot-v042`（确认无未保存改动后）。

---

## 4. 阶段 2：同步到 v0.4.2

### Step 2.1 建同步分支

```bash
git switch -c sync/v0.4.2 main
git status -sb          # 只允许未跟踪的 .agent/、.omo/、docx、.scratch/sync-v0.4.2/
```

**完成判据**：分支存在，被跟踪树干净。

### Step 2.2 rebase 54 个提交

```bash
git rebase --onto v0.4.2 v0.3.5 sync/v0.4.2
```

冲突处理循环：

```bash
git status
git diff --name-only --diff-filter=U
# 逐文件解决，遵守“上游只留一行钩子”
git add <file>
git rebase --continue
```

**完成判据**：

- [ ] `git status` 干净，无 `UU` / `AA`。当前工作树有后续实施改动，但无 `UU/AA`；本项只按“无冲突”记录，不勾“干净”。
- [x] `git rev-list --count v0.4.2..HEAD` = 54（实际 51；差异已记录在执行日志 2.2）。
- [x] `git log --oneline --merges v0.4.2..HEAD` 为空（保持线性）。

**记录**：把每个冲突文件与解决方式记到本文末尾“执行日志”，供阶段 4 复盘。

### Step 2.3 修阻塞项（rebase 完成后第一件事）

- [x] 删除 `nanobot/fork/user_session.py`。
- [x] 清空/改指 `nanobot/fork/__init__.py` 的 `get_user_map` 导出（不依赖 `nanobot.webui.user_session_map`）。
- [x] 删除 `nanobot/webui/inbound_commands.py` 的 `from nanobot.fork import get_user_map` 与 `associate(...)` 调用。
- [x] 删除 `nanobot/webui/ws_http.py` 的 `from nanobot.fork import get_user_map`、`filter_sessions(...)`、`dissociate(...)` 调用。
- [x] 若 `docs/fork-integration.md` 仍列 `fork-user-map-*`，一并删除（与 Step 2.5 合并）。

**完成判据**：

```bash
python -c "import nanobot.fork; print('ok')"
git grep -n "user_session_map\|get_user_map\|fork-user-map" -- nanobot docs
# 期望：无输出
```

### Step 2.4 重贴 12 个锚点

按 `plan.md` 2.3 表，逐文件执行。**行号只用于首次定位，实际以函数/代码形状为准。**

| # | Hook id | 文件 | 定位锚点 | 完成 |
|---|---|---|---|---|
| 1 | `fork-nav-bind` | `nanobot/agent/loop.py` | `_process_message` 的 `with logger.contextualize(...)` 之前（当前 1921；必须包住 run + respond） | [x] |
| 2 | `fork-nav-stream` | `nanobot/agent/loop.py` | `if result.stop_reason == "max_iterations" or result.pending_stream_content is not None:` 分支（当前 1358） | [x] |
| 3 | `fork-nav-persist` | `nanobot/agent/loop.py` | `_assemble_outbound` 内、`return OutboundMessage(...)` 之前（当前 `_assemble_outbound` 2018，钩子 2034） | [x] |
| 4 | `fork-err-mask` | `nanobot/agent/loop.py` | `ctx.stop_reason = result.stop_reason` 之后（当前 1377） | [x] |
| 5 | `fork-nav-collect` | `nanobot/agent/runner.py` | 工具轮 `build_assistant_message(` 之前（当前 556） | [x] |
| 6 | `fork-nav-collect` | `nanobot/agent/runner.py` | `clean = hook.finalize_content(context, response.content)` 之后（当前 669；708/1391 若也产出最终回答则补点） | [x] |
| 7 | `fork-nav-tool` | `nanobot/agent/tools/message.py` | `msg = OutboundMessage(` 之前（当前 231） | [x] |
| 8 | `fork-nav-ack` | `nanobot/webui/inbound_commands.py` | `async def dispatch(` 顶部（当前 344） | [x] |
| 9 | `fork-nav-send` | `nanobot/channels/manager.py` | `_send_once` 的 `StreamEndEvent` 分支（当前 1080） | [x] |
| 10 | `fork-nav-send` | `nanobot/channels/manager.py` | 在 `not isinstance(event, StreamedResponseEvent)` 之前新增 `StreamedResponseEvent` 分支（当前 1090） | [x] |
| 11 | `fork-nav-dispatch` | `nanobot/webui/outbound_delivery.py` | `_send_message` 内、发 `message` 之前（当前 494） | [x] |
| 12 | `fork-cli-apps-offline-catalog` | `nanobot/apps/cli/service.py` | `get_app()` 内（当前 618）：恢复 `try/except` + `self._load_installed()` 回退整块 | [x] |

**注意**：

- `fork-nav-dispatch` **不要**贴回 `channels/websocket/runtime.py`；该文件只委托 `self._outbound`。
- `fork-nav-tool` 只把内容交给采集器，不再给 `OutboundMessage` 挂 `_navigation`；导航统一在轮末出口发。
- 每个调用点只出现一次 `# FORK-HOOK:`；同一 id 允许多个调用点（`fork-nav-collect` ×2、`fork-nav-send` ×2）。

**完成判据**：

```bash
git grep -n "FORK-HOOK:" -- nanobot | wc -l   # 期望 12
git grep -n "FORK-HOOK:" -- nanobot          # 每个 id/文件与上表一致
python -c "import nanobot.fork; print('ok')"
```

### Step 2.5 更新 fork 文档

- [x] `docs/fork-integration.md` 删除 `fork-cors-*`（5 处）与 `fork-user-map-*`（3 处）两节。
- [x] 删除模块表里的 `fork/cors.py`、`fork/user_session.py`。
- [x] 修正 `fork-nav-dispatch` 落点为 `nanobot/webui/outbound_delivery.py`。
- [x] 新增 `fork-nav-bind`、`fork-nav-collect`（2 处）、`fork-nav-tool`、`fork-nav-ack`。
- [x] 行号更新：`_assemble_outbound` 2018（hook 2034）、`encode_turn_end` 325、`TurnDelivery.cancelled()` 416（调用点 `loop.py:1702`）、`_turn_outcome` 仍存在（82）。
- [x] 行为契约：删 CORS/user-map，补“bootstrap 在无 CORS 头的 SW 路径下可用，导航走 WS 不依赖 CORS”。
- [x] `git grep "FORK-HOOK:"` 与文档逐条一致，数量 12。

### 检查点 A

```bash
pytest tests/agent tests/fork -q
ruff check nanobot/
uv run --no-sync basedpyright
cd webui && bun run test
```

- [x] 四条命令全部通过（或记录与本改动无关的既有失败）。证据：pytest 2180 passed；ruff 全绿；basedpyright 改动文件 0 error；webui 3959 passed。后续全量 pytest 出现 1 个计时 flaky，单独重跑通过。
- [x] `git diff v0.4.2 -- nanobot/agent nanobot/webui nanobot/channels nanobot/apps` 中，上游文件仅出现钩子调用/锚点注释与已登记的集成面（`channels/base.py` 的 `send_navigation` 接口、`channels/websocket/runtime.py` 的委托）；无其他业务逻辑块。
- [x] 无残留旧行号引用（代码 `git grep -n "1911\|1596\|cors_origin=CORS_ALLOW_ALL\|user_session_map" -- nanobot` 无输出；`.scratch` 检查文本与文档“已移除”说明为自命中/历史说明）。

**Gate A 关闭条件**：上述全部通过；否则不进入阶段 3。

---

## 5. 阶段 3：契约验证

### Step 3.1 起“0.4.2 + fork”网关

```bash
# 在 sync/v0.4.2 工作树
uv run --no-sync nanobot gateway
```

**完成判据**：网关启动无 import 错误；`/webui/bootstrap` 可访问。

### Step 3.2 冒烟矩阵（用扩展实测）

| 编号 | 验证项 | 预期 | 证据 |
|---|---|---|---|
| S3-1 | SW bootstrap | 无 CORS 头也能拿 token | 网络面板 / SW 日志 |
| S3-2 | WS 握手 | 页面 Origin 不被拒 | WS 101 |
| S3-3 | 普通对话 | 流式正常 | 消息记录 |
| S3-4 | `/stop` | `turn_end{outcome:"cancelled", turn_id}` | 帧日志 |
| S3-5 | `goal_status` | running/idle 不被吞 | 帧日志 |
| S3-6 | `navigation` 帧 | 扩展实际跳转 | 路由变化 |
| S3-7 | `delta`/`stream_end` | 记录是否带 `turn_id` | 帧日志 |
| S3-8 | 重连 | `attached` / `session_updated` 行为 | 面板状态 |
| S3-9 | 会话列表 | `session_list_index` / workspace scope 是否按用户过滤 | API 返回 |

### Step 3.3 产出对照表

已产出 `contract-matrix.md`（与本文件同目录），包含三列 + 证据 + Gate B/D5 结论。

| 缺陷 | 上游 0.4.2 已覆盖？ | 仍需扩展侧/网关侧修？ | 证据 |
|---|---|---|---|
| NAV 多轮交付 | 否 | 网关 fork 01–04 | S3-6 / 代码 |
| 停止复位 | 部分（`cancelled` 已有） | 扩展 06 | S3-4 / S3-5 |
| 串答案 | 待定 | 取决于 S3-7 | S3-7 |
| 重连恢复 | 部分 | 取决于 S3-8 / S3-9 | S3-8 / S3-9 |

### 检查点 B

- [x] 三条缺陷路径各有“已修 / 待修”结论（见 `contract-matrix.md`）。
- [ ] 扩展与 0.4.2 网关完成一次完整对话、一次 `/stop`、一次断线重连（WS 客户端已验；扩展真机留阶段 5）。
- [x] D5 已拍板：扩展按 `turn_id` 过滤，网关不补字段。

**Gate B 关闭条件**：对照表完成，票 05/07/08 去留明确。

---

## 6. 阶段 4：按 0.4.2 重切票（不写功能代码）

### Step 4.1 作废票 05

- [x] 在票面/看板标记 `05 取消终止事件` 为 obsolete，理由：v0.4.2 的 `TurnDelivery.cancelled()` 已在 `turn_delivery.py:416`，调用点 `loop.py:1694`，S3-4 实测 `turn_end{outcome:"cancelled"}`。

### Step 4.2 重锚票 01–04

- [x] 01 NAV 工具轮交付：锚点改为 `fork-nav-bind` / `fork-nav-collect` ×2 / `fork-nav-persist` / `fork-nav-stream`。
- [x] 02 非法 NAV 可见：依赖 01，复用轮末出口。
- [x] 03 `message` 工具通道：锚点 `fork-nav-tool`（`message.py:230`）；注意当前 `message` 工具没有 NAV 代码，是纯新增，不是“去掉旧派发”。
- [x] 04 导航回执：网关侧 `fork-nav-ack`（`inbound_commands.dispatch:343`）+ 扩展 `navigation.js`；复用现有 `_dnb_nav_pending`，不要新造并行 key。

### Step 4.3 缩围票 06–08

- [x] 06 停止复位：只改扩展；消费 `cancelled`；不置处理态、不覆盖 `_activeTurnId`、不触发队列。
- [x] 07 丢弃旧轮帧：按 D5 结果——扩展用 `turn_id` 关联（`stream_id` 兜底）；网关不补字段。
- [x] 08 重连恢复：先确认 `session_list_index` / workspace scope 的所有权，再定扩展 `sessionCache` 策略。

### Step 4.4 更新票 09

- [x] 基线改为 0.4.2；新增取消/复位/重连断言；保留 `C-L29,C-A03,C-A02` 代表用例。

### Step 4.5 更新扩展仓库 spec/plan

- [x] `~/.nanobot/workspace/chrome-extension/dct-nanobot/.scratch/nav-stop-session/plan.md`：
  - 确认 `delta`/`stream_end` 已带 `turn_id`/`stream_id`（S3-7）；扩展按 `turn_id` 过滤，不补网关字段。
  - 更新 Sync constraint（CORS/user-map 已作废；`fork/user_session.py` 删除）。
  - 更新 frontier 与阻塞边。

### 检查点 C

- [x] 票间阻塞边自洽，frontier 明确（预计 01 / 06 / 08）。
- [x] 无票引用已删除代码或旧行号。
- [x] 票 05 已标记 obsolete。

**Gate C 关闭条件**：票面与 `docs/fork-integration.md`、扩展 spec/plan 三者一致。

---

## 7. 阶段 5：实施与回归

### Step 5.1 票 01（NAV 采集器）

- [x] `nanobot/fork/navigation.py`：`NavCollector` + `extract_nav_marker` + ContextVar 绑定/复位。
- [x] 接入 12 个锚点中的 NAV 相关 10 处（bind/collect×2/persist/stream/tool/ack/send×2/dispatch）；另 2 个是 `fork-err-mask` 与 `fork-cli-apps-offline-catalog`。ack 票 04 已接入。
- [x] 网关测试：`pytest tests/fork tests/agent -q`（2192 passed）。

### Step 5.2 票 02 / 03 / 04（可并行）

- [x] 02：非法 NAV 可见，复用轮末出口；原始标记进日志。
- [x] 03：`message` 工具 NAV 入采集器，双通道只跳一次；回归 `C-S22`。
- [x] 04：导航关联 id + 扩展 pending 登记 + 新页面确认 + 网关回执；失败显示「导航失败」。

### Step 5.3 票 06（停止复位）

- [x] 扩展纯函数 `turn-state`：`onStopClicked` / `onTerminal` / `watchdogExpired` / `canApplyFrame`。
- [x] 3 秒看门狗、`status.cancelled` / `event.cancelled` / `event.cancelledUnconfirmed` i18n。
- [x] `node --test content/test/` 通过（turn-state 6 + navigation 7 + websocket-baseline 24）。

### Step 5.4 票 07（串答案）

- [x] 按 D5 实现按轮/按流丢弃；60 秒清理。
- [x] 回归 `C-A02`（真实 Chrome，票 09）。

### Step 5.5 票 08（重连恢复）

- [x] 纯函数 `resolveRestoreTarget`：缓存命中 / 过期回退最近会话 / 主动新建跳过。
- [x] `ready` 重置恢复守卫；`attached` 后刷新缓存；失败提示 `event.sessionReset`。

### Step 5.6 票 09（e2e）

```bash
cd ~/Documents/workspace/ai-model/wanka
./scripts/e2e/run.sh --ids C-L29,C-A03,C-A02 --repeat 3
```

- [x] 3/3 通过。
- [x] 导航域 ≥95%。
- [x] 重跑票 10 报告，`productIssues` 清零。
- [x] 结论升为「可替换」。
- 证据：`artifacts/run-2026-12-04T01-48-10`（`C-L29` 3/3 `frames-nav`；`C-A03` 3/3；`C-A02` 3/3）。

### 检查点 D

- [ ] 网关 `pytest tests/agent tests/fork` 通过。
- [ ] 扩展 `node --test content/test/` 通过。
- [ ] e2e 报告有证据。
- [ ] 无类型/测试回归。
- [ ] 代码评审通过。

**Gate D 关闭条件**：检查点 D 全部通过，才允许合并 `main`。

---

## 8. 阶段 6：版本与打包

### Step 6.1 定版本

- [ ] `0.4.2-dct.1`；`pyproject.toml` 保持上游 `0.4.2`，包名/文档带 `-dct.1`。

### Step 6.2 更新打包文档

- [ ] `packaging/INSTALL.zh-CN.md`、`packaging/RELEASES.md`、`packaging/build.sh` 的版本字样与 tarball 命名。

### Step 6.3 重打

- [ ] 主包 + extras（+ STT/TTS，如需）；记录 SHA-256。

### Step 6.4 校验

- [ ] `packaging/build-bundle.sh --check`。

### Step 6.5 干净环境安装冒烟

- [ ] `install.sh` 与 `install-interactive.sh` 各一次。
- [ ] `nanobot --version`、`nbctl.sh status`、网关 `/health` 正常。

### Step 6.6 推送与 release 分支

- [ ] 更新 `docs/fork-integration.md` 版本说明。
- [ ] 提交并推送 gitlab + origin（HTTPS，SSH 仍不可用时）。
- [ ] 在发布点建 `release/0.4.2-dct`，不移动旧分支。
- [ ] 双远端 `ls-remote` 核对。

### 检查点 E

- [ ] 三个 tarball 校验和、尺寸、文件名与 `RELEASES.md` 一致。
- [ ] 干净环境安装后版本/状态/健康检查正常。
- [ ] 双推完成。

**Gate E 关闭条件**：检查点 E 全部通过，同步任务关闭。

---

## 9. 依赖与并行

```text
D1–D4
  └─ Phase 0（裸 0.4.2 冒烟）
       └─ 2.1 → 2.2 → 2.3 → 2.4 → 2.5 → Gate A
            └─ Phase 3 → Gate B → D5
                 └─ Phase 4 → Gate C
                      ├─ 01 → 02 / 03 / 04
                      ├─ 06 → 07
                      └─ 08
                           └─ 09 → Gate D → Phase 6 → Gate E
```

**可并行**：02/03/04（依赖 01）；08 与 01/06 线独立；Phase 6 的文档改动可与 e2e 报告收尾并行。

**不可并行**：2.3 阻塞项必须在 2.4 前；Gate A 必须在 Phase 3 前；Gate D 必须在合并 `main` 前。

---

## 10. 证据清单（每个 Gate 要留什么）

| Gate | 证据 |
|---|---|
| 0 | bootstrap/WS/停止/重连的抓包或日志；`turn_id` 现状截图 |
| A | `pytest` 摘要、`ruff`/`basedpyright` 输出、`bun run test` 摘要、`git grep "FORK-HOOK:"` 计数、上游文件 diff |
| B | 冒烟矩阵 9 行结果、`contract-matrix.md`、D5 结论 |
| C | 票面清单、`docs/fork-integration.md`、扩展 spec/plan 的 diff |
| D | 网关/扩展测试摘要、e2e 报告、`productIssues` 清零截图 |
| E | 三个 tarball 的 SHA-256/尺寸/文件名、安装冒烟日志、`ls-remote` 输出 |

---

## 11. 回滚

- **阶段 2 失败**：`git rebase --abort`；或删除 `sync/v0.4.2`，`main` 不受影响。
- **阶段 3 发现契约不兼容**：保留 `sync/v0.4.2` 作为调查分支，不合并；回退到 `release/0.3.5-dct` / `v0.3.5-dct.1`。
- **阶段 5 某票失败**：按票回滚对应提交；网关与扩展改动独立，可分别回滚。
- **阶段 6 打包失败**：源码已合并的前提下，只回滚 `packaging/` 版本提交，不影响运行时。

---

## 12. 风险与应对

| 风险 | 影响 | 应对 |
|---|---|---|
| `ws_http.py` 冲突大 | rebase 卡住 | 先读新入口，只贴一行钩子；必要时按 `docs/fork-integration.md` 的 rebase 清单逐条对 |
| `fork/user_session.py` import 崩 | 网关起不来 | Step 2.3 先删/改指；`python -c "import nanobot.fork"` 作为门禁 |
| `fork-nav-dispatch` 贴错文件 | 导航帧不发 | 只贴 `webui/outbound_delivery.py`，不贴 `channels/websocket/runtime.py` |
| `get_app()` 回退缺失 | 离线安装不可用 | 恢复完整 `try/except` + `_load_installed()` 块，补单测 |
| 流帧无 `turn_id` | 票 07 无法按旧方案实现 | Gate B 拍板：补字段或改用 `stream_id` |
| 会话所有权变化 | 票 08 恢复逻辑失效 | Gate B 用 S3-8/S3-9 确认；必要时单独立票 |
| CORS 删除 | 孤儿扩展 direct-fetch 兜底失效 | 正常导航不受影响；如需保留，加 1 个可选钩子 |
| `.scratch` 被 rebase 带回 | 树变脏 | 单独提交删除；不指望 rebase 清理 |

---

## 13. 工作量估算（单人，含等待测试/冒烟）

| 阶段 | 估算 |
|---|---|
| 决策门 + 阶段 0 | 0.5 天 |
| 阶段 2（rebase + 阻塞项 + 12 锚点 + 文档） | 1.5–2.5 天 |
| 阶段 3（契约冒烟 + 对照表） | 0.5–1 天 |
| 阶段 4（重切票 + 扩展 spec/plan） | 0.5 天 |
| 阶段 5（01–09 实施 + 回归） | 3–5 天 |
| 阶段 6（版本 + 打包 + 双推） | 1 天 |
| **合计** | **约 7–10 个工作日** |

> 估算不含上游 v0.4.2 之外的模型/环境问题（票 14/15、网关性能、模型服务不可用）。

---

## 14. 执行日志（边做边填）

| 日期 | 步骤 | 结果 | 证据/备注 |
|---|---|---|---|
| 2026-12-03 | 0.1 worktree | 通过 | `/tmp/nanobot-v042` HEAD `0dc8679ed`（`v0.4.2`） |
| 2026-12-03 | 0.2 裸网关 | 通过 | WS 8765、health 18790；`--port 8765` 会与 WS 抢端口，改为默认 health 端口 |
| 2026-12-03 | S0-1 bootstrap | 通过 | 200 + token；响应无 ACAO（CORS 删除安全） |
| 2026-12-03 | S0-2 WS Origin | 通过 | Origin=`http://192.168.12.89:9880` 连上，收到 `ready` |
| 2026-12-03 | S0-3/4/6/8 | 延后 | 隔离 home 无 provider；阶段 3 用真实配置验 |
| 2026-12-03 | 2.2 rebase | 通过 | `sync/v0.4.2` = v0.4.2 + 51 提交；冲突：CORS/user-map 全删、transcript replay 旧实现跳过、nav-dispatch 从 runtime 移走 |
| 2026-12-03 | 2.3 阻塞项 | 通过 | `fork/user_session.py` 删除；`import nanobot.fork` ok；无 `user_session_map/get_user_map` 残留 |
| 2026-12-03 | 2.4 锚点 | 通过 | 12 个 `FORK-HOOK`；`fork-nav-dispatch` 落 `outbound_delivery._send_message`；补 `WebSocketChannel.send_navigation` 委托 |
| 2026-12-03 | 2.5 文档 | 通过 | `docs/fork-integration.md` 删除 CORS/user-map 节，改为 12 锚点 + v0.4.2 参考点 |
| 2026-12-03 | 检查点 A | 通过 | pytest tests/agent tests/fork = 2180 passed；ruff 全绿；basedpyright 改动文件 0 error（全项目 1413 个既有可选依赖错误）；webui 3959 passed（`bun install --frozen-lockfile` 后） |
| 2026-12-03 | 备注 | — | 锚点/文档改动尚未提交（工作树 dirty） |
| 2026-12-03 | S3-1 bootstrap | 通过 | 200；无 ACAO；返回 token/ws_url |
| 2026-12-03 | S3-2 WS Origin | 通过 | 页面 Origin 连上，`ready` + `attached` |
| 2026-12-03 | S3-3 普通对话 | 通过 | `deepseek-v4-flash`；`delta`/`stream_end`/`turn_end`，回答正常 |
| 2026-12-03 | S3-4 `/stop` | 通过 | `turn_end{outcome:"cancelled",turn_id:"smoke-stop"}`；日志 `Task cancelled` + `Saved cancelled turn` |
| 2026-12-03 | S3-5 `goal_status` | 通过 | 开始时 `running`，结束后 `idle`，未被吞 |
| 2026-12-03 | S3-6 `navigation` | 通过 | 模型输出 NAV；网关发 `navigation{page:"settings",label:"设置"}` |
| 2026-12-03 | S3-7 流帧 `turn_id` | 通过（修正） | `delta`/`stream_end` 均带 `turn_id` + `stream_id`；旧“无 turn_id”判断错误 |
| 2026-12-03 | S3-8 重连 | 通过（部分） | `attached` 返回 model/usage；`goal_state{active:false}`；transcript 走 HTTP `/api/sessions/{key}/webui-thread`（200，含 active_turn_id/completed_turn_ids/events） |
| 2026-12-03 | S3-9 会话列表 | 通过 | `GET /api/sessions` 200，6 条；含 `workspace_scope`/`project_locked`/`handle`；无 user-map |
| 2026-12-03 | Gate B / D5 | 拍板 | 票 07 网关部分取消；扩展按 `turn_id`/`stream_id` 过滤；票 05 obsolete；票 08 改 HTTP 恢复 |
| 2026-12-03 | S3-6 复验（repo 代码） | 通过 | valid marker → `navigation{action:"navigate",payload:{route:"/buz/report"}}`；invalid `{"foo":"bar"}` → 无 navigation，原始标记可见 |
| 2026-12-03 | 运行时注意 | — | 必须用 repo `.venv`；`/tmp/nanobot-v042/.venv` 会加载 bare v0.4.2 worktree；repo health version 显示 `0.3.5` 是 editable metadata |
| 2026-12-03 | 票 01 核心 | 通过（单测/集成） | `NavCollector`/`extract_nav_marker`；runner 工具轮 + loop 单出口测试；`pytest tests/agent tests/fork` = 2192 passed |
| 2026-12-03 | Phase 0 复验 0.1 | 通过 | `/tmp/nanobot-v042` HEAD `0dc8679ed`，工作树干净 |
| 2026-12-03 | Phase 0 复验 0.2 | 通过 | vanilla gateway 18791/8766；`GET /webui/bootstrap` 200，响应无 `Access-Control-Allow-Origin`，返回 token/ws_url |
| 2026-12-03 | Phase 0 复验 0.3 | 通过 | page Origin WS `ready` + `attached`；`delta`/`stream_end`/`turn_end` 均带 `turn_id=vanilla-smoke`，stream 帧还带 `stream_id` |
| 2026-12-03 | Phase 0 复验 0.4 | 记录 | 扩展真机冒烟受 Chrome 加载未打包扩展与平台页 `http://192.168.12.89:9880/` 可达性限制；手动步骤留 Phase 5 |
| 2026-12-03 | Gate 0 | Go | vanilla 0.4.2 bootstrap/WS 通过；Phase 2 已完成，无阻塞 |
| 2026-12-03 | 票 02 | 通过 | 三类坏 NAV 不派发；`导航失败：…` 可见；流式下强制 message；原始标记进日志；2197 passed |
| 2026-12-03 | 票 03 | 通过 | `message` 工具 NAV 入采集器；tool-only 可跳转；tool+body 只跳一次且双标记剥离；22 passed |
| 2026-12-03 | 票 04 | 通过 | 网关 `nav_id` + ack 日志/失败消息；扩展新页面确认 + ready flush；pytest 2225、node 7 |
| 2026-12-03 | 票 04 运行时 | 通过 | `navigation` 带 `nav_id`；failed ack → `message.text="导航失败：smoke failure"`（pid 70688） |
| 2026-12-03 | 票 06 | 通过（单测） | `turn-state` 纯函数 + 3s 看门狗 + cancelled/idle 清锁 + 停止回执过滤；node 13 + 24 passed；C-A03 真机留票 09 |
| 2026-12-03 | 票 07 | 通过（单测） | `delta`/`message`/`stream_end` 按 turn_id + stream_id 丢弃；60s 清理；node 39 passed；C-A02 真机留票 09 |
| 2026-12-03 | 票 08 | 通过（单测） | 24h 缓存 + `resolveRestoreTarget` + workspace `/api/sessions` + HTTP thread + reset 提示；node 75 passed；真机重启留票 09 |
| 2026-12-04 | 票 09 C-A03 | 通过（真机） | 停止 267–271ms；状态条显示「已取消」；`C-A03` 3/3 |
| 2026-12-04 | 票 09 C-L29 | 通过（真机） | `C-L29` 3/3，全部 `frames-nav`；修 e2e 采集器：`mark` 前先 `pump`，避免上一轮迟到 `turn_end` 被算进下一轮 |
| 2026-12-04 | 票 09 全量 | 通过（真机） | `C-L29,C-A03,C-A02 --repeat 3` = 3/3；导航 3/3（100%）；`productIssues` 清零；结论「可替换」；证据 `artifacts/run-2026-12-04T01-48-10` |
| 2026-12-04 | 扩展回归 | 通过 | `node --test content/test/*.test.js` = 75 passed |
| 2026-12-04 | 网关回归 | 通过（有计时 flaky） | `pytest tests/agent tests/fork tests/tools/test_message_tool.py` = 2224 passed, 1 failed；单跑 `test_exec_tool_uses_scope_project_as_default_cwd` 通过 |
| 2026-12-04 | 锚点/分支 | 通过 | `FORK-HOOK` = 12；`sync/v0.4.2` = `v0.4.2-51-g188d72eab`；工作树 dirty，未提交 |
| 2026-12-04 | C-D02 复验 | 通过 | 平台默认跳转 `/buz/monitor/overview/area/<id>`；`C-D02` 3/3；用例补 `route_prefix: true` |
| 2026-12-04 | 票 10 报告 | 通过 | `docs/agent-e2e-report-2026-12-04.md` + `.pdf`；`productIssues` 0；结论「可替换」 |
