# Design Contract · fork-patch-layer（后端）

- Feature: fork 补丁层（`.scratch/fork-patch-layer/spec.md`）
- Surface: **backend**（无 UI；无页面、无设计 token、无原型）
- 性质：行为保持型重构。本契约只约定**模块边界、公共接口形状与调用点约定**，不改需求与验收。

## 1. 模块边界

| 模块 | 职责 | 公共接口 |
|---|---|---|
| `nanobot/fork/__init__.py` | 统一对外出口；只做 re-export，不放逻辑 | `parse_nav_marker`、`mask_llm_error`、`get_user_map`、`CORS_ALLOW_ALL`、`cors_header` |
| `nanobot/fork/navigation.py` | NAV 标记解析与导航相关纯逻辑 | `parse_nav_marker(text: str) -> tuple[dict | None, str]` |
| `nanobot/fork/llm_error.py` | LLM 错误文本掩蔽 | `mask_llm_error(final_content: str | None) -> str` |
| `nanobot/fork/user_session.py` | 用户会话映射统一出口（re-export 现有单例） | `get_instance()`（来自 `nanobot.webui.user_session_map`） |
| `nanobot/fork/cors.py` | CORS 常量与响应头 helper | `CORS_ALLOW_ALL = "*"`、`cors_header(origin: str) -> tuple[str, str]` |

依赖方向单向：上游文件 → `nanobot.fork`；`nanobot.fork` 不反向 import 上游业务模块（`user_session.py` 的 re-export 是唯一例外，且只依赖既有单例入口）。

## 2. 公共接口契约

- `parse_nav_marker(text)`：纯函数、无 IO。
  - 含合法 `<!--NAV:{json}-->`：返回 `(dict, 剥离标记后的文本)`。
  - 无标记：返回 `(None, 原文)`。
  - 畸形 JSON：返回 `(None, 原文)`（不抛异常）。
- `mask_llm_error(final_content)`：任意输入（含 `None`）都返回固定文案 `"模型服务暂时不可用，请稍后重试。"`。
- `get_user_map()`：等价于 `nanobot.webui.user_session_map.get_instance()`，存储格式与单例语义不变。
- `cors_header(origin)`：返回 `("Access-Control-Allow-Origin", "*")`；既有 `http_utils.cors_origin` 签名**保留**，不因本重构改变。

## 3. 调用点契约（`# FORK-HOOK`）

- 上游文件中保留的 fork 调用点只允许 **1 行调用**（数据/流程插入点允许调用 + 既有参数），紧邻上方固定格式：
  `# FORK-HOOK: <hook-id> — see docs/fork-integration.md`
- hook id 唯一，清单与 `docs/fork-integration.md` 一一对应：`fork-nav-stream`、`fork-nav-persist`、`fork-err-mask`、`fork-cors-*`、`fork-user-map-*`、`fork-nav-send`。
- `git grep "FORK-HOOK"` 的结果集合 == 文档清单集合（无遗漏、无多余）。
- 不改 `http_response()` / `_http_error()` 的签名；不引入插件注册机制或动态 patch；`apps/cli/service.py` 的本地回退不动。

## 4. 测试 seam（公共可观察边界）

1. 纯函数公共 API：`python -m pytest tests/fork/` —— `nanobot.fork.parse_nav_marker` 的三种输入（含标记 / 无标记 / 畸形 JSON）与 `nanobot.fork.mask_llm_error` 固定文案；包可 `import nanobot.fork` 且公共导出可解析。
2. 网关行为回归（既有最高层 seam）：`tests/agent/test_loop_runner_integration.py`、`tests/channels/test_websocket_application_boundary.py`；端到端 `curl -H "Origin: ..."` 校验 `Access-Control-Allow-Origin`、`new_chat` 后 `user_session_map.json` 关联/解除、NAV 标记 → WS `navigation` 事件。
3. 全量 `pytest` 失败集与基线一致（既有 9 个环境失败，无新增）；`ruff check nanobot/` 通过。

## 5. 约束与不做

- 不新增第三方依赖；不改 fork 特性的外部行为；不修既有 9 个环境失败；不实现上游 v0.3.5 新功能。
- 本契约只描述后端模块与接口，不涉及任何 UI 设计（Design=n/a 的实质落点即本文件）。
