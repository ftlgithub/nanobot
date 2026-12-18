# 05: WebUI 服务骨架与鉴权（检测 / 校验 API）

**What to build:** `start-installer-webui.sh` 启动一个只用 Python 3 标准库的单进程 HTTP 服务（默认 `0.0.0.0:8090`，支持 `--port` / `--bind` / `--keep-alive`），终端打印带一次性 token 的地址。浏览器用 token 换取 HttpOnly、SameSite=Strict 的会话 cookie 后跳转到无 token 地址；服务端保存页面状态，并提供 `detect` / `validate` 两个 API，经 `INSTALL_STACK_BIN` 调用驱动脚本取得结构化结果。此票不含安装任务和完整前端，但服务要能用 curl 完整验证。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/start-installer-webui.sh`、`packaging/webui/server/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-webui-server-auth

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `start-installer-webui.sh --port <n> --bind <addr>` 启动并打印访问地址、提示与日志路径；绑定 `0.0.0.0` 时明确提示仅可信内网；缺 `python3` 时报可行动的错。
- [ ] 正确 token 首次访问设置 `HttpOnly; SameSite=Strict; Path=/` cookie 并 303 到 `/`；同一 token 再用显示同一错误页且不回显 token；服务退出后会话全部失效。
- [ ] 无会话访问 API 返回 401；写接口要求 `application/json`，校验 `Origin`、`Host`、`Sec-Fetch-Site`，不通过时拒绝。
- [ ] 静态资源路径守卫拒绝 `..`、编码变体与 NUL，不越出静态目录；响应带 `Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Content-Type-Options: nosniff`、`Content-Security-Policy: default-src 'self'`。
- [ ] `POST /api/detect` 与 `POST /api/validate` 通过 `INSTALL_STACK_BIN` 指向的桩驱动返回结构化结果；页面状态保存在服务端，刷新可读回。
- [ ] 请求日志不含 token、query string 或 cookie。
- [ ] 只用 Python 标准库；已有任务时开始新任务返回 409 的锁壳已就位。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装/卸载任务执行与日志轮询（07、08）。
- 完整六屏前端（06）。

**风险**

- 服务以 root 运行且默认监听 `0.0.0.0`：token/会话/同源校验任一疏漏都是高权限暴露，见 ADR-0002。
