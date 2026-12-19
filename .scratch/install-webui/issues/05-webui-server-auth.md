# 05: WebUI 服务骨架与鉴权（检测 / 校验 API）

**What to build:** `start-installer-webui.sh` 启动一个只用 Python 3 标准库的单进程 HTTP 服务（默认 `0.0.0.0:8090`，支持 `--port` / `--bind` / `--keep-alive`），终端打印带一次性 token 的地址。浏览器用 token 换取 HttpOnly、SameSite=Strict 的会话 cookie 后跳转到无 token 地址；服务端保存页面状态，并提供 `detect` / `validate` 两个 API，经 `INSTALL_STACK_BIN` 调用驱动脚本取得结构化结果。此票不含安装任务和完整前端，但服务要能用 curl 完整验证。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/start-installer-webui.sh`、`packaging/webui/server/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-webui-server-auth

> ✅
**Status:** review-approved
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

- 阶段：review → qa
- 结论：**APPROVE（建议）**，无 Blocker；5 建议修 + 1 小问题 + 1 提问，见 review 正文与 7 条 inline
- head：`c6fd0ba`（PR #4，base `sync/v0.4.2`）
- 评审：review `6422741091` @c6fd0ba（https://github.com/ftlgithub/nanobot/pull/4#pullrequestreview-6422741091）
- 测试：`python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'` → 20 tests OK；`bash packaging/tests/install-stack.test.sh` → PASS=79 FAIL=0；真实驱动 `POST /api/detect` → 200
- 门禁：7 条 inline thread 待作者回帖/resolve；CI 未触发（base 是 sync/v0.4.2），交 merge-butler 在 head 复测
- QA: full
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
