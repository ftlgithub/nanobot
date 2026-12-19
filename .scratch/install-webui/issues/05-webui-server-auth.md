# 05: WebUI 服务骨架与鉴权（检测 / 校验 API）

**What to build:** `start-installer-webui.sh` 启动一个只用 Python 3 标准库的单进程 HTTP 服务（默认 `0.0.0.0:8090`，支持 `--port` / `--bind` / `--keep-alive`），终端打印带一次性 token 的地址。浏览器用 token 换取 HttpOnly、SameSite=Strict 的会话 cookie 后跳转到无 token 地址；服务端保存页面状态，并提供 `detect` / `validate` 两个 API，经 `INSTALL_STACK_BIN` 调用驱动脚本取得结构化结果。此票不含安装任务和完整前端，但服务要能用 curl 完整验证。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/start-installer-webui.sh`、`packaging/webui/server/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-webui-server-auth

> 🔴
**Status:** changes-requested
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/4 head `c6fd0ba`（base `sync/v0.4.2`）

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

## Review Digest

- 改动面：`packaging/webui/server/{http,auth,task,state,__main__}.py`、`start-installer-webui.sh`、`static/*`、`tests/*`（11 文件 +1493：非测试 9 文件 +955，测试 2 文件 +538）
- 风险点：token 交换、写接口信任校验、静态路径守卫、字段 allowlist、驱动子进程
- 建议先测：非 ASCII token；超长整数 JSON；坏 Host POST 后同连接复用；`resident_mode=pm2`
- 已知未覆盖：服务空闲退出未实现（已提问）；CI 未触发（ci.yml 只监听 main）
- QA 建议：full（非测试 9 文件 955 行 > T0；且涉及 root/鉴权敏感面）

## 交接

- 阶段：qa → dev
- 结论：**FAIL（full）**，P1：`resident_mode=pm2` 被字段 allowlist 以 400 拒绝（`packaging/webui/server/task.py:39` 的 `[a-z]+` 不接受数字）
- head：`c6fd0ba`（PR #4，base `sync/v0.4.2`）
- 证据：见 `## QA Evidence`；harness / 复现文件在 `~/.orca/bots/qa-butler/evidence/install-webui-05-20261219/`
- 复测：`python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'` → 20 tests OK；`bash packaging/tests/install-stack.test.sh` → PASS=79 FAIL=0（均绿，但都没覆盖 pm2）
- 门禁：修复后重新跑 QA；7 条 inline thread 仍待作者回帖/resolve；`gh` 未登录，本轮无法在 PR 上回评
- 链接：https://github.com/ftlgithub/nanobot/pull/4 / spec `.scratch/install-webui/spec.md`

## Worker Report

status: done
branch: feat/05-webui-server-auth
mr: https://github.com/ftlgithub/nanobot/pull/4
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' -> Ran 20 tests OK (5.6s); bash packaging/tests/install-stack.test.sh -> PASS=79 FAIL=0
acceptance: 7/7 票面清单覆盖（启动器 --port/--bind/--keep-alive、地址/提示/日志路径、0.0.0.0 内网警告、缺 python3 可操作报错；token 单次换取 HttpOnly/SameSite=Strict cookie 并 303，复用同一错误页且不回显，进程退出会话失效；无会话 API 401，写接口 JSON+Origin+Host+Sec-Fetch-Site；静态路径守卫含编码变体/NUL/符号链接，四个安全头齐全；detect/validate 经 INSTALL_STACK_BIN 桩驱动返回结构化结果且状态服务端保存可刷新读回；请求日志无 token/query/cookie；仅标准库且并发开始返回 409 锁壳）；另用真实 install-stack.sh 驱动 curl 冒烟通过
risks: 无 HTTPS/账号体系为 ADR-0002 明示接受；服务以 root 运行，字段已在 HTTP 边界做允许列表校验，子进程一律 argv 数组
questions: none
poteto: poteto-mode, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a（票面 Design 为 n/a；本票为后端骨架，无视觉设计项）

## QA Evidence

- run 1 · head `c6fd0ba` · 2026-12-19 17:45
- **结论：** FAIL
- **范围：** full（非测试 9 文件 +955 行，涉 root/鉴权敏感面；交接 `QA: full`）
- MR 元数据：`gh` 未登录，未取到 PR 线程；按本地产物 head `c6fd0ba`（worktree `feat/05-webui-server-auth`）验收

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 启动器 --port/--bind/--keep-alive、地址/提示/日志、0.0.0.0 警告、缺 python3 | ✅ | 自建 harness `qa05.out`；缺 python3 exit=1 且报可行动的命令；0.0.0.0 banner 有内网警告；非法端口 exit=2 |
| 2 | token 单次换取 HttpOnly/SameSite=Strict cookie + 303；复用同错误页不回显；退出会话失效 | ✅ | 303 + `Set-Cookie: … HttpOnly; SameSite=Strict; Path=/` + `Location: /`；二次使用 403 同一错误页；重启后旧 cookie 401 |
| 3 | 无会话 401；写接口要求 JSON 并校验 Origin/Host/Sec-Fetch-Site | ✅ | 无会话 401；无 Content-Type/text/plain 415；坏 Origin/cross-site/坏 Host 403；合法 Origin 200 |
| 4 | 静态路径守卫（`..`、编码变体、NUL）不越界；四个安全头 | ✅ | `..`、`%2e%2e`、`..%2f`、`%00`、`%c0%ae`、子目录回溯、symlink escape 全 404 且不泄漏；`no-store`/`no-referrer`/`nosniff`/`CSP default-src 'self'` 齐全 |
| 5 | detect/validate 经 INSTALL_STACK_BIN 返回结构化结果；状态服务端保存可刷新读回 | ✅ | 桩驱动 detect → 200 items/components；validate → 200 fields；`GET /api/state` 读回 detect/form/validation |
| 6 | 请求日志不含 token、query string、cookie | ✅ | 日志 grep token / session / `?` 均无命中 |
| 7 | 只用标准库；并发开始新任务 409 | ✅ | 第二个并发 detect 409；驱动坏协议 502 后服务仍正常响应 |

### 缺陷

**P1 · `resident_mode=pm2` 被字段 allowlist 拒绝**
- 环境：head `c6fd0ba`，127.0.0.1 随机端口 + `packaging/webui/tests/stub-driver.sh`
- 步骤：带会话 `POST /api/validate`，body `{"resident_mode":"pm2"}`
- 预期：200 并把 `--resident pm2` 交给驱动（`install-stack.sh --help`：`--resident MODE  常驻方式：pm2 或 manual`；原型 UI 默认就是 PM2）
- 实际：400 `{"error":"bad_field","message":"字段 resident_mode 含有非法字符"}`；`manual` 对照 200
- 证据：`~/.orca/bots/qa-butler/evidence/install-webui-05-20261219/pm2-repro.txt`；根因 `server/task.py:39` `re.compile(r"[a-z]+")`
- 影响：WebUI 无法以 PM2 常驻方式提交（默认方式），只能改选手工或走 CLI

### 遗留风险（P3）
- 坏 Host 的 POST 在 `_host_guard` 就返回 403，未读 body 且保持连接；同连接下一请求被残留 body 污染返回 501（直连无放大，将来放反向代理后需修）。
- 非 ASCII `INSTALLER_WEBUI_TOKEN`（仅直接 `python -m server` 可达，启动器总生成 ASCII token）：`compare_digest` 抛 TypeError，连接无响应关闭。

### 建议
- 修 `resident_mode` 正则（如 `[a-z0-9]+`）并补 `pm2` 用例；顺手处理坏 Host POST 的 body/连接。
- 复测只需重跑 harness 的 pm2 行与既有单测。

**遗留风险：** 上述两条 P3；PR 线程本轮未能读取（gh 未登录）。
