# 02: `/webui/bootstrap` 被拒绝时给出可操作原因，WebUI 照原样提示

**What to build:** 从局域网打开 WebUI 遇到 bootstrap 被拒时，使用者与测试人员能直接看懂"为什么被拒、下一步该做什么"，不用去翻源码或日志：现在的响应体只有一行 `bootstrap is localhost-only`（403）或 `Unauthorized`（401），WebUI 又把它统一变成"请输入密码"，于是没配密码的人会对着一个永远输不对的密码框打转。改完后，服务端在同一状态码下返回可机器识别的错误码与一句中文下一步（例如"本网关未设置 WebUI 密码，因此只允许本机访问：请在 `config.json` 的 `channels.websocket.tokenIssueSecret` 设置密码后重启网关"），WebUI 把这个提示显示在密码框下方，帮助弹窗里补上局域网场景的说明；`docs/troubleshooting.md` 增加一行对应条目。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/webui/ws_http.py`（`_handle_bootstrap`）、`nanobot/webui/http_utils.py`（若需要一个带 JSON 体的错误响应助手）、`webui/src/lib/bootstrap.ts`、`webui/src/App.tsx`（`AuthForm`）、`webui/src/i18n/locales/zh-CN/common.json`、`webui/src/i18n/locales/en/common.json`、`docs/troubleshooting.md`

**测试 seam:** `pytest nanobot/channels/websocket/tests/test_websocket_http_routes.py`（三种拒绝/放行的响应形态）+ `cd webui && npm test`（`AuthForm` 渲染服务端提示的一条断言）

> 🔵
**Status:** ready-for-agent

**MR:**

- [ ] 三种拒绝互相可区分，状态码保持现状（401/403 不改，WebUI 靠它弹密码框）：
  - 未配置密码 + 非本机 → `403` + 错误码 `bootstrap_local_only` + 中文下一步（说明该开哪个配置项、改完要重启网关）；
  - 已配置密码 + 密码错误/缺失 → `401` + 错误码 `bootstrap_secret_mismatch` + 中文"WebUI 密码不正确，或该网关未把密码下发到本浏览器"；
  - 信任反代（trusted-proxy）分支：行为与响应保持现状。
- [ ] 响应体同时提供稳定 `error` 码与 `hint` 文案（JSON；保持 `Content-Type: application/json`），不泄露密码本身、不泄露配置路径以外的信息。
- [ ] WebUI：401/403 仍进密码框（判定逻辑不改），但把响应里的 `hint` 显示在输入框下方；拿不到 `hint` 时回落到现有 `app.auth.invalid`。
- [ ] 帮助弹窗补一条局域网说明（"从别的设备访问时，服务器必须设置 `tokenIssueSecret`；离线安装器 `--lan on` 会自动生成"），只加 `zh-CN` 与 `en` 两个语言文件，其余语言走回落。
- [ ] `docs/troubleshooting.md` 的 LAN 一行扩写：给出 403/401 的两种含义与对应修法（指向 `docs/webui.md` 的 LAN 小节）。
- [ ] `pytest nanobot/channels/websocket/tests/test_websocket_http_routes.py` 与 `cd webui && npm test` 全绿，新增断言随票提交；不改任何鉴权判定条件（只改拒绝时的响应体与呈现）。

**Part of:** `.scratch/lan-webui-access/spec.md`

## Out of Scope

- 安装器 `--lan on/off` 的配置写入与源码补丁迁移（01）。
- 反代/多实例（`/api/remote-instances`）的鉴权策略。
- 全量翻译其它语言目录；WebUI 整体鉴权模型改造。

## 风险

- 现状是纯文本错误体，改成 JSON 会影响任何按文本匹配的调用方（含测试与打包脚本）；先 `grep` 一遍 `bootstrap is localhost-only` / `Unauthorized` 的引用并在票里登记改动点。
- `fetchBootstrap` 已经在 401/403 时抛 `BootstrapAuthRequiredError`，若改成读取 JSON 体型，要注意响应体解析失败（非 JSON）时仍必须回落到现有行为，不能把"网络错误"误报成"密码错误"。
- 提示语里出现配置键名与文件位置属于可接受的信息暴露（本机/内网），但不得回显 `tokenIssueSecret` 的值或前缀。

## 交接

- 阶段：spec → dev
- 现状代码：`nanobot/webui/ws_http.py::_handle_bootstrap`（`secret = token_issue_secret or token`；无密码且非本机 → `_http_error(403, "bootstrap is localhost-only")`；有密码但不匹配 → `_http_error(401, "Unauthorized")`）
- 客户端现状：`webui/src/lib/bootstrap.ts` 把 401/403 统一转成 `BootstrapAuthRequiredError`；`App.tsx::AuthForm` 用 `app.auth.*` 文案
- 观察到的现场：Kylin `192.168.12.26`，扩展 WS 免 token 正常、宿主 `/api/sessions` 需 bootstrap token，未配密码时只能看到 403
- 需要对方：只改拒绝路径的响应体与展示，别动 `is_local_browser_request` 的判定
