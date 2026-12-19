# 05: WebUI 服务骨架与鉴权（检测 / 校验 API）

**What to build:** `start-installer-webui.sh` 启动一个只用 Python 3 标准库的单进程 HTTP 服务（默认 `0.0.0.0:8090`，支持 `--port` / `--bind` / `--keep-alive`），终端打印带一次性 token 的地址。浏览器用 token 换取 HttpOnly、SameSite=Strict 的会话 cookie 后跳转到无 token 地址；服务端保存页面状态，并提供 `detect` / `validate` 两个 API，经 `INSTALL_STACK_BIN` 调用驱动脚本取得结构化结果。此票不含安装任务和完整前端，但服务要能用 curl 完整验证。

**Blocked by:** 02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/start-installer-webui.sh`、`packaging/webui/server/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-webui-server-auth

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/4 head `6ee0e03b0`（base `sync/v0.4.2`）

- [x] `start-installer-webui.sh --port <n> --bind <addr>` 启动并打印访问地址、提示与日志路径；绑定 `0.0.0.0` 时明确提示仅可信内网；缺 `python3` 时报可行动的错。
- [x] 正确 token 首次访问设置 `HttpOnly; SameSite=Strict; Path=/` cookie 并 303 到 `/`；同一 token 再用显示同一错误页且不回显 token；服务退出后会话全部失效。
- [x] 无会话访问 API 返回 401；写接口要求 `application/json`，校验 `Origin`、`Host`、`Sec-Fetch-Site`，不通过时拒绝。
- [x] 静态资源路径守卫拒绝 `..`、编码变体与 NUL，不越出静态目录；响应带 `Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Content-Type-Options: nosniff`、`Content-Security-Policy: default-src 'self'`。
- [x] `POST /api/detect` 与 `POST /api/validate` 通过 `INSTALL_STACK_BIN` 指向的桩驱动返回结构化结果；页面状态保存在服务端，刷新可读回。
- [x] 请求日志不含 token、query string 或 cookie。
- [x] 只用 Python 标准库；已有任务时开始新任务返回 409 的锁壳已就位。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装/卸载任务执行与日志轮询（07、08）。
- 完整六屏前端（06）。

**风险**

- 服务以 root 运行且默认监听 `0.0.0.0`：token/会话/同源校验任一疏漏都是高权限暴露，见 ADR-0002。

## Review Digest

- 改动面：增量 `c6fd0ba → 6ee0e03b0`（6 文件 +150 −31：`server/{__main__,auth,http,task}.py`、`start-installer-webui.sh`、`tests/test_http.py`）；累计 11 文件 +1612
- 风险点：Host 允许集合、日志路径、JSON 解析异常面、字段 allowlist、驱动子进程
- 建议先测：`--bind ::` 时的全局 IPv6 访问；坏 Host POST 的同连接复用；非 ASCII token；超长整数 / 深嵌套 JSON；`resident_mode=pm2`
- 已知未覆盖：服务空闲退出属 07；CI 未触发（ci.yml 只监听 main）
- 结论：APPROVE（建议），review `6423090393` @`6ee0e03b0`；上轮 7 条 inline 全部 resolve
- QA 建议：full（非测试 9 文件 955 行 > T0；涉及 root/鉴权敏感面）

## 交接

- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/4 head `6ee0e03b0`（base `sync/v0.4.2`）
- QA：PASS_WITH_RISK（full）7/7 → ready-to-merge；上轮 P1（resident_mode=pm2）已修并复验
- 验证：unittest 26 OK；install-stack 套件 PASS=79 FAIL=0；独立 harness 64/64 + 连接层 6/6；反证 ×4 承重（pm2 / Host / 连接关闭 / JSON 异常面）
- 风险：P3×4（`--bind ::` 全局 IPv6 字面量 Host 403、默认日志目录留 /tmp、`--keep-alive` 语义收窄、gh 未登录）
- 链接：`## QA Evidence` / PR #4 / spec `.scratch/install-webui/spec.md`

## Worker Report

status: done (rework T1-T7)
branch: feat/05-webui-server-auth @ 6ee0e03b0 (pushed)
mr: https://github.com/ftlgithub/nanobot/pull/4
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' -> Ran 26 tests OK (5.1s); bash packaging/tests/install-stack.test.sh -> PASS=79 FAIL=0
acceptance: T1 已修+测试（把字符集正则换成按字段的允许值集合：components 拆逗号后每项 ∈ {main,extras,tts,asr} 且空项/重复项一律拒绝，resident_mode ∈ {pm2,manual}，lan_mode ∈ {on,off}；补了 pm2 通过、zzz 拒绝、",,," 拒绝、main,tts 通过、zzz 拒绝，另加 main,main 与 lan_mode=maybe）；T2 已修+测试（Auth 内部保存 token 的 UTF-8 bytes，exchange 也编码后 compare_digest 比较 bytes；非 ASCII token 现在返回 403 错误页而不再 TypeError 断连）；T3 已修+测试（json.loads 改捕获 ValueError+RecursionError，覆盖 UnicodeDecodeError/JSONDecodeError/超长整数字面量/深嵌套；5000 位整数与 10000 层嵌套均回 400 bad_json 且连接不断）；T4 已修+测试（_host_guard 失败时 close_connection=True 并带 Connection: close，未读 body 不再被当下一请求解析；黑盒 socket 用例在同一连接发坏 Host POST + 内嵌 GET，断言只收到一条 403 并断开）；T5 已修+测试（RequestLog 改用 os.open(O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW, 0o600)，默认日志改放 mkdtemp 私有目录；日志路径为符号链接时启动即失败且目标文件保持原样，用例同时断言日志文件权限为 0600）；T6 已修+测试（_host_ok 只接受 localhost 或启动时算出的本机地址集合（_addresses() ∪ {127.0.0.1, ::1}），IPv4/IPv6 字面量都比对集合；Host: 8.8.8.8 的已授权同源 POST 现在 403，localhost Host 仍 200，原有 127.0.0.1 用例全绿）；T7 仅文案（start-installer-webui.sh 与 __main__.py 的 --keep-alive 帮助都改为「会话不因空闲而过期」，按要求未新增空闲退出计时器）
risks: Host 允许集合来自启动时本机地址探测，绑定 :: 时只收集 IPv4 地址加 127.0.0.1/::1，机器其他 IPv6 字面量会被拒（域名本就被拒，DNS rebinding 防线不变）；默认日志改为 mkdtemp 私有目录后 /tmp 会留存目录（与原先留存日志文件等价，靠系统清理）；显式 --log-file 仍接受已存在的普通文件（只拒绝符号链接），默认路径的私有目录负责消除预建风险
questions: T7 可直接回帖的说明：「服务空闲退出属于生命周期里的 15 分钟空闲部分；本票只做骨架，--keep-alive 的语义已在 07（WebUI 安装任务执行）的验收中覆盖。本轮先把帮助文案从『空闲 15 分钟也不退出』改成『会话不因空闲而过期』，不再承诺本票尚未实现的空闲退出计时器。」；无其他未闭合原因
poteto: poteto-mode（Bug fix playbook）, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a（票面 Design 为 n/a；本票为后端骨架，无视觉设计项）

## QA Evidence

- run 1797678891 · head `6ee0e03b0` · 2026-12-19 19:27 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（非测试 9 文件 955 行，涉 root/鉴权敏感面；Review Digest 建议 full）
- MR 元数据：`gh` 未登录，PR #4 线程未独立核；head 经 `ls-remote` 复核 `6ee0e03b0`

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 启动器参数/banner/日志/0.0.0.0 警告/缺 python3 | ✅ | `qa05.out` banner；`launcher-extra.log` 0.0.0.0 警告、非法端口 rc2；`missing-python3.out` rc1 + 可行动命令 |
| 2 | token 单次→303+HttpOnly/SameSite=Strict；复用错误页不回显；退出失效 | ✅ | `qa05.out` 303/cookie/403/错误页；重启后旧会话 401；非 ASCII token 亦 403 错误页不闪断（`qa05_raw.out`） |
| 3 | 无会话 401；JSON/Origin/Host/Sec-Fetch-Site 校验 | ✅ | `qa05.out` 401、415×2、坏 Origin/cross-site/Host 403、同源 200；`Host: 8.8.8.8` 403、`localhost` 200 |
| 4 | 静态守卫（`..`/编码/NUL）+ 四个安全头 | ✅ | `qa05.out` 7 变体全 404、4 头齐全、无会话 403；symlink escape 404 不泄漏（`qa05_extra.out`） |
| 5 | detect/validate 经 `INSTALL_STACK_BIN`；状态刷新可读回 | ✅ | `qa05.out` detect/validate 结构化 + `/api/state` 读回；`resident_mode=pm2` 200 且 argv `--resident pm2`（上轮 P1 已修） |
| 6 | 日志不含 token/query/cookie | ✅ | `qa05.out` 三项全无；日志权限 600；`--log-file` 符号链接拒启动且目标不变 |
| 7 | 仅标准库；并发 409 锁壳 | ✅ | `stdlib-imports.log` 无非标准库导入；`qa05.out` 并发 409、坏驱动 502 后服务仍 200 |

**测试：** head 官方套件 `unittest` 26 OK + `install-stack.test.sh` PASS=79 FAIL=0；我的 harness `qa05.sh` 64/64、`qa05_raw.py` 6/6；反证 cpA（pm2 白名单回退→3 红）、cpB（Host 守卫回退→1 红）、cpC（不关连接→2 响应/夹带请求被服务）、cpD（JSON 异常面收窄→连接断）均承重。

**证据：** `~/.orca/bots/qa-butler/evidence/qa-iw05-6ee0e03b0/`（qa05.out、qa05_raw.out、qa05_extra.out、launcher-extra.log、missing-python3.out、stdlib-imports.log、unittest.log、install-stack-suite.log、cpA–D.log、full.diff、incremental.diff）

**遗留风险：**
- P3 `--bind ::` 时机器全局 IPv6 字面量 Host 被 403（默认 0.0.0.0 不受影响；域名本就被拒，DNS rebinding 防线不变）。
- P3 默认请求日志落在 `mkdtemp` 私有目录，目录本身留 /tmp（依赖系统清理）。
- P3 `--keep-alive` 只表示会话不因空闲过期；服务空闲退出属 07。
- P3 未在 Kylin 真机验证（无 root 安装/GPU/真实 PM2）。

## Outcome

MR #4 merged by merge-butler at 85b4e4fb9; tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' (26 OK) + bash packaging/tests/install-stack.test.sh (PASS=79 FAIL=0)
