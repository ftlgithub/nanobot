# Fork Integration Guide

All fork-specific modifications that touch upstream files are marked with a
`# FORK-HOOK:` comment at the call site. The logic itself lives in
`nanobot/fork/` (the fork patch layer), which upstream never modifies. When a
rebase against upstream conflicts, search for these anchors to re-apply each
hook in the new upstream code.

## Fork patch layer

| Module | Provides |
|---|---|
| `nanobot/fork/navigation.py` | `parse_nav_marker(text)` — pure NAV marker parser |
| `nanobot/fork/llm_error.py` | `mask_llm_error(final_content)` — error text masking |
| `nanobot/fork/user_session.py` | `UserSessionMap` / `get_instance(data_dir)` — session key → owning `user_id`, legacy import, list filtering and startup GC |
| `nanobot/fork/__init__.py` | package marker; no public re-exports |

`fork/cors.py` stays removed for the v0.4.2 sync: upstream no longer exposes a CORS origin hook. Session ownership is fork-owned again through `fork/user_session.py`; the gateway only makes thin calls at the hooks below. The v0.3.5 `nanobot.webui.user_session_map` module is gone, but the mapping file and its behavior remain part of the fork.

## Hook inventory

`git grep "FORK-HOOK:" -- nanobot` must return exactly **18** sites.

### NAV markers

| Hook id | File | Anchor | Status / purpose |
|---|---|---|---|
| `fork-nav-bind` | `nanobot/agent/loop.py` | `_process_message` before `with logger.contextualize(...)` | Wired: bind per-turn NAV context around run + outbound (tickets 01–04) |
| `fork-nav-stream` | `nanobot/agent/loop.py` | `stream_content = record_nav(stream_content, source="stream")` | Wired: strip NAV from streamed final content |
| `fork-nav-persist` | `nanobot/agent/loop.py` | `nav_data, final_content = resolve_nav_for_outbound(final_content)` | Wired: strip NAV and inject `_navigation` into persisted metadata |
| `fork-nav-collect` | `nanobot/agent/runner.py` | before `build_assistant_message(` (tool round) | Wired: collect/strip NAV from tool-round assistant messages (tickets 01–04) |
| `fork-nav-collect` | `nanobot/agent/runner.py` | after `clean = hook.finalize_content(...)` (final answer) | Wired: collect/strip NAV from the final answer (tickets 01–04) |
| `fork-nav-tool` | `nanobot/agent/tools/message.py` | before `msg = OutboundMessage(` | Wired: hand the `message` tool payload to the NAV collector (ticket 03) |
| `fork-nav-suppressed` | `nanobot/agent/loop.py` | `_prepare_outbound` when `ctx.suppress_response` | Wired: dispatch a collected NAV even when a tool already sent the visible reply (ticket 12 follow-up) |
| `fork-nav-ack` | `nanobot/webui/inbound_commands.py` | top of `async def dispatch(...)` | Wired: parse ack, log, emit failure message (ticket 04) |
| `fork-nav-send` | `nanobot/channels/manager.py` | `StreamEndEvent` branch | Wired: dispatch `send_navigation` on stream end |
| `fork-nav-send` | `nanobot/channels/manager.py` | `StreamedResponseEvent` + `_navigation` branch | Wired: dispatch `send_navigation` when content was already streamed |
| `fork-nav-dispatch` | `nanobot/webui/outbound_delivery.py` | `_send_message` before the `message` frame | Wired: emit the `navigation` WS frame before the text message |

`fork-nav-dispatch` must stay in `webui/outbound_delivery.py`:
`channels/websocket/runtime.py` only delegates to `self._outbound`, so a hook
placed there would never fire.

### Session ownership

| Hook id | File | Anchor | Status / purpose |
|---|---|---|---|
| `fork-user-session-new-chat` | `nanobot/webui/inbound_commands.py` | `new_chat` after the workspace scope is staged | Wired: associate the new session key with a non-empty envelope `user_id` |
| `fork-user-session-list-filter` | `nanobot/webui/ws_http.py` | `_sessions_list_payload` | Wired: hide other users' sessions for `GET /api/sessions?user_id=` |
| `fork-user-session-delete` | `nanobot/webui/ws_http.py` | `session.delete` after a persistent session was deleted | Wired: drop the deleted session's ownership mapping |
| `fork-user-session-fork-inherit` | `nanobot/webui/forking.py` | `handle_webui_fork_chat` after the fork is created | Wired: the fork inherits the source session owner, not the requester |
| `fork-user-session-startup-gc` | `nanobot/cli/gateway_runtime.py` | after `recovery.scan()` during gateway startup | Wired: drop mappings for sessions that no longer exist |

### LLM error masking

| Hook id | File | Anchor | Purpose |
|---|---|---|---|
| `fork-err-mask` | `nanobot/agent/loop.py` | `result.final_content = mask_llm_error(result.final_content)` | Replace raw LLM error text with a user-friendly message |

### CLI app catalog (offline)

**Background — two data sources behind `get_app()`:**

| | 目录（catalog） | `installed.json` |
|---|---|---|
| 比喻 | 应用商店货架 | 本机已安装清单 |
| 位置 | 3 个远端 JSON（本地有 `*_registry_cache.json` 缓存副本） | 本机 `<data>/cli-apps/installed.json` |
| 内容 | 79 个**可装** App 描述（`name`/`display_name`/`category`/`entry_point`/`skill_md`/`version`…） | 本机**已装** App 记录（含安装路径、时间） |
| 注册表 | `harness` + `public`（必需，拉取失败即抛错）+ `extensions`（可选） | — |

`get_app()` 先逛商店（目录），找不到再看家里（`installed.json` 本地回退）。
内部 App（`dct-north-cli` 等）**只存在于家里、不在任何货架上**——
所以断网 + 无缓存时目录一崩，`get_app` 就到不了本地回退（下面这条 hook 修的正是这个）。

| Hook id | File | Anchor | Purpose |
|---|---|---|---|
| `fork-cli-apps-offline-catalog` | `nanobot/apps/cli/service.py` | local `installed.json` fallback in `get_app()` | Let a fully offline host resolve locally-installed CLI apps instead of raising 404 |

## v0.4.2 reference points

Line numbers drift; use the function names first.

| Symbol | Location |
|---|---|
| `_assemble_outbound` | `nanobot/agent/loop.py:2018` (hook at 2034) |
| `_sessions_list_payload` | `nanobot/webui/ws_http.py` (`_handle_sessions_list`) |
| `encode_turn_end` | `nanobot/webui/outbound_wire.py:325` |
| `TurnDelivery.cancelled()` | `nanobot/agent/turn_delivery.py:416`; call point `nanobot/agent/loop.py:1702` |
| `_turn_outcome` | `nanobot/agent/turn_delivery.py:82` (still present) |
| `delta` / `stream_end` frames | `nanobot/webui/outbound_delivery.py:561/574` — still carry only `stream_id`, not `turn_id` |

## Rebase checklist

1. `git grep "FORK-HOOK:" -- nanobot` must return exactly the 18 sites above.
2. For each hook id, find its new home in the rebased upstream function.
3. If upstream refactored the enclosing function (e.g. split, moved), move the
   hook call with it — the `nanobot/fork/` logic never changes.
4. If a hook id is missing after rebase, the upstream refactor deleted that
   code path; decide whether the fork behavior still applies.
5. `git rerere` replays previously resolved conflict hunks automatically.

## Behavior contract

These hooks must remain behavior-preserving across rebases:

- NAV marker: `<!--NAV:{json}-->` is stripped from content and dispatched as a
  `navigation` WS event. Invalid markers (bad JSON, missing action/route,
  non-`/buz/` route) are not dispatched; the raw marker stays visible and the
  turn appends a `导航失败：…` line, with the raw marker logged.
- Error masking: any `stop_reason == "error"` result shows the fixed message
  `模型服务暂时不可用，请稍后重试。` to users; raw error text is logged only.
- CORS: no CORS hook. The extension service worker bootstraps with
  `host_permissions` (`http://*/*`), which is not subject to page CORS; the WS
  handshake validates the token, not `Origin`. Do not re-add CORS headers for
  navigation.
- Session ownership: the fork owns a parallel `session_key → user_id` map and applies the isolation rules below; it no longer relies on `session_list_index` + workspace scope alone.
- CLI app lookup: when the remote catalogs are unreachable (offline host with
  no cache), `get_app()` degrades to the locally-installed `installed.json`
  fallback instead of raising; a genuinely unknown name still raises 404.
- NAV tool-round delivery: `fork-nav-bind`, `fork-nav-collect` (2), and
  `fork-nav-tool` are wired for tickets 01–03; `fork-nav-ack` is wired for
  ticket 04. Navigation is delivered through the wired
  stream/persist/send/dispatch path.
- Navigation ack: `navigation` frames carry an additive `nav_id`; the extension
  registers the pending navigation, confirms the actual route on the new page,
  and sends `navigation_ack` with `nav_id` + `chat_id`. The gateway logs
  ok/failed and emits `导航失败：…` on failure. `tab_switch`/`eval` keep
  immediate results.

### Session isolation rules

- Storage: `<data_dir>/webui/user_session_map.json` maps `session_key` (for example `websocket:<uuid>`) to the owning `user_id`. `data_dir` is the parent of the instance `config.json`, so instances started with different `--config`/`--home` roots never share a map.
- Migration: when the new file does not exist, the map imports the v0.3.5 file `~/.nanobot/workspace/user_session_map.json` once, writes the string pairs to the new path and leaves the old file untouched. Once the new file exists it is never re-imported, so entries deleted later do not come back.
- `new_chat` associates the new session key when the envelope `user_id` is a non-empty string. A missing, empty or non-string `user_id` leaves the session legacy (unmapped).
- `fork_chat` copies the source session owner, not the requester: forking a session owned by another user still belongs to that owner, and forking an unmapped session produces another unmapped session.
- `session.delete` removes the mapping only after a persistent session was actually deleted. A delete blocked by automations (`deleted=false`) keeps the mapping so the session stays visible to its owner.
- Visibility: `GET /api/sessions?user_id=<id>` returns sessions mapped to `<id>` plus unmapped legacy sessions, and hides sessions mapped to another user. No `user_id` (or an empty one) returns the full list for the WebUI. Filtering happens only in `_sessions_list_payload`, which both the snapshot and allocated-handle render branches call; no pagination, automation or other session-list path bypasses it.
- `new_temporary_chat` is a transient, non-persistent session: it is never listed, never mapped and never part of the GC valid-key set, even when its envelope carries a `user_id`, so the legacy rule cannot expose it either.
- Startup GC runs after `ensure_webui_session_archives` (WebUI archive import) and `recovery.scan()`. It keeps every key present in the instance session store at that point (archived sessions included) and drops mappings whose sessions no longer exist. A GC failure logs a warning and never blocks startup.
- Boundary: `user_id` comes from the client query/envelope and partitions the session list only. It is not an authentication or authorization boundary; as in v0.3.5, whoever holds the gateway API token can forge it or address a session by key. Server-authenticated identity replacing `user_id` is separate work.
