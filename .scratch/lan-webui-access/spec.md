# Spec: 局域网访问 WebUI 走配置鉴权（LAN bootstrap）

## Problem Statement

Kylin 交付包部署完，测试人员从另一台机器打开 `http://192.168.12.26:18790/webui/`：页面能加载、WebSocket 也能连上，但 `GET /webui/bootstrap` 直接返回 **403**（纯文本 `bootstrap is localhost-only`），WebUI 停在密码框，输入任何东西都没用——因为「密码」这个字段根本不存在。`/api/sessions` 之类的接口拿不到 token，整个会话列表不可用。这不是 Kylin 特例：`install-stack.sh` 生成的 `config.json` 从不写 `channels.websocket.tokenIssueSecret`，而它同时把 `channels.websocket.host` 写成主机 LAN IP，等于默认就打开了"给局域网看的 WebUI"却没有配密码。

现在唯一让 LAN 能用的手段是 `install-stack.sh --lan on`：它把一段 `is_local_browser_request()` 覆写**追加进已安装的 `site-packages/nanobot/webui/http_utils.py`**（`# nanobot-install-stack: LAN bootstrap` 标记 + 原文件备份）。这有三重问题：

1. 它把「是否本机浏览器」这个安全判定直接改成 `return True`，等价于关掉 bootstrap 的来源限制，且文档里写的是「开放局域网 bootstrap（无鉴权，需配合防火墙白名单）」；
2. 它改的是**安装产物**，重装/升级主包（`install.sh` 重新拷 `python/`）或重跑 `install-stack --components main` 就把补丁冲掉，`--lan` 之后悄悄失效，表现为"昨天还能用，今天 403"（本次复验就是重装后异常见到的）；
3. 真正被支持的做法（`tokenIssueSecret` + WebUI 密码框 + `X-Nanobot-Auth`）其实早已实现：`webui/src/lib/bootstrap.ts` 会带 `X-Nanobot-Auth`，`AuthForm` 也会提示「在配置文件里找 `tokenIssueSecret`」——只是没有任何文档或安装器把这条路径和 LAN 场景连起来。

## Solution

把 LAN 访问整体迁到**配置**上，删掉改源码那条路：

- `install-stack.sh --lan on`：在 `$DATA_DIR/config.json` 写入 `channels.websocket.tokenIssueSecret`（随机 32 字符，已存在则保留原值），确保 `websocketRequiresToken` 为真、`host` 为可对外地址；把密码打印到控制台并说明"WebUI 打开时输入这个密码，也可稍后在 `config.json` 里查看/修改"。
- `--lan off`：恢复到默认（`host` 回 `127.0.0.1`，若密码是安装器生成的则删掉该字段，让本机回到"无需密码"；密码是人工设置时只提示、不动）。
- 迁移：若检测到旧的 `LAN_MARKER`（老安装留下的源码补丁），先把文件还原（复用现有 `awk` 截断逻辑），再按上面的配置方式重新开放，并说明为什么不再改源码。
- 幂等与可重入：重复 `--lan on` 不重复生成密码、不改已存在的 `tokenIssueSecret`；`detect_lan` 不再依赖源码补丁与 mtime，只看配置与网关是否已加载该配置。
- `/webui/bootstrap` 拒绝时给出可操作原因（见票 02），错误码与下一步写清楚，不再只有 `bootstrap is localhost-only`。
- 文档：`packaging/docs/INSTALL-STACK.zh-CN.md` 与 `docs/webui.md` 的 LAN 小节、`docs/troubleshooting.md` 对应行，统一改成"用 `tokenIssueSecret`，不要打补丁"；删除"无鉴权"这类描述。

## User Stories

1. 作为现场实施人员，我想在安装时用一个参数把 WebUI 开放给局域网并拿到一个密码，这样另一台电脑打开就能直接用，而不用改源码。
2. 作为现场实施人员，我想在没配密码时看到"为什么 403、该在哪加什么配置"，这样不必回头翻日志或问人。
3. 作为测试人员，我想在重装/升级主包之后 LAN 访问依然有效，这样复验不会被"补丁被覆盖"打断。
4. 作为安全负责人，我想让 LAN 访问必须带密码，且关掉 LAN 后本机恢复免密码，这样不会为了能用而牺牲鉴权。
5. 作为运维，我想确认安装器没再改 `site-packages` 里的文件，这样升级是干净的。

## Surface

backend

## Design System

- mode: n/a（无新增界面与视觉元素；只复用既有的 `AuthForm` 密码框与其帮助弹窗文案位）

## Test Plan

- `bash packaging/tests/install-stack.test.sh`
  - `--lan on` 后 `config.json` 的 `channels.websocket.tokenIssueSecret` 非空、长度 ≥ 24，且 `site-packages/nanobot/webui/http_utils.py` **不含** `LAN_MARKER`；
  - 重复 `--lan on` 幂等（密码不变、文件未被二次改写）；
  - `--lan off` 后 `host` 回 `127.0.0.1`、安装器生成的密码被移除；人工设置过密码时该字段保留并提示；
  - 预置一个带 `LAN_MARKER` 的旧 `http_utils.py`，`--lan on` 后文件被还原（无 marker）且配置里有密码；
  - 断言整个流程没有对 `site-packages` 以外的新写入、没有新增 PM2 全局命令。
- `pytest nanobot/channels/websocket/tests/test_websocket_http_routes.py`：`/webui/bootstrap` 在「无密码 + 非本机」时 403 且响应体含稳定错误码与下一步提示；「有密码 + 错误密码」401；「有密码 + 正确密码」200 且返回 `ws_path`/token；信任反代分支行为不变。
- `cd webui && npm test`：`AuthForm` 在收到 hint 时把它显示在错误区（一条新增断言即可）。
- 手工：真机 LAN 打开 `http://<ip>:18790/webui/`，输入密码进入会话列表；`--lan off` 后本机直开免密码；主包重装一次后 LAN 仍可用（证明不再依赖源码补丁）。

## Implementation Decisions

- **配置键就用既有的 `channels.websocket.tokenIssueSecret`**，不新增配置项、不改 `WebSocketConfig` 结构；`token` 作为兼容回退（`ws_http._handle_bootstrap` 已经是 `token_issue_secret or token`）。
- **状态码不动**：`401`/`403` 保持原语义，因为 WebUI 靠它们弹密码框（`fetchBootstrap` 把 401/403 统一映射成 `BootstrapAuthRequiredError`）。只改响应体内容与文案。
- **i18n 只补 `zh-CN` 与 `en`**：`webui/src/i18n/locales` 有 11 个语言目录，新增 key 其余语言走既有回落，不整包翻译。
- **`--lan off` 的"安装器生成"判定**：不往 `config.json` 塞自定义字段（会被 pydantic 校验挡掉或丢字段），用 `<data-dir>` 下的旁路文件记录"这次密码是安装器生成的"（文件名与格式自选，不进 `config.json`）。
- **删除源码补丁路径**：`run_lan` 不再写 `http_utils.py`，`run_lan_restore` 保留为迁移/清理工具，`detect_lan` 改为检查配置。
- **不做 TLS/反代**：LAN 明文 + 密码是当前边界，与既有文档一致；反向代理场景走已有的 trusted-proxy 分支，本 spec 不改。

## Out of Scope

- 给 WebUI 加用户账号体系、会话级鉴权、HTTPS 自动签发。
- 扩展（chrome extension）侧的 LAN 访问方式（扩展走 WS 免 token，与 bootstrap 无关）。
- 主包/交付包重出（本 spec 改的是 `packaging/*.sh` 与 `nanobot/webui/*`、`webui/src/*`；重打包按发布节奏另行执行）。
- 反代/多实例远程管理的鉴权策略（`/api/remote-instances` 那套 loopback 限制）。

## Further Notes

- 本次现场证据：Kylin `192.168.12.26`，`/webui/bootstrap` 403，扩展 WS 免 token 正常、宿主 `/api/sessions` 需 token；qa-butler item 138 与 `user-session-isolation/06` 交接记录了复验时"替换前后同一 `http_utils.py` 既有行为"。
- `nanobot webui`（CLI）本机会把密码放进 URL 片段 `#/?bootstrapSecret=…`（`cli/webui_support.py`），所以设了密码后命令行入口不需要手输；纯浏览器书签才需要输入。
- `--lan on` 的旧文案出现在 `packaging/docs/INSTALL-STACK.zh-CN.md:122`（「无鉴权」）与 `:184`（改 host 不设密码），两张票落地时一并纠正。
