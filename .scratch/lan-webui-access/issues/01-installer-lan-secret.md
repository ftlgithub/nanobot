# 01: 安装器 `--lan on/off` 改为写 `tokenIssueSecret`，不再改 site-packages

**What to build:** 在服务器上跑 `install-stack.sh --yes --lan on` 后，从另一台电脑打开 `http://<服务器IP>:18790/webui/` 会看到密码框，输入安装时打印出来的那个密码就能进会话列表；重装或升级主包之后 LAN 访问仍然有效，因为密码写在 `config.json` 里，不依赖任何被追加到安装产物里的代码。`--lan off` 把访问收回本机并恢复"本机免密码"的默认（安装器生成的密码会被移除，人工设置的密码保留并提示）。安装器不再改写 `site-packages/nanobot/webui/http_utils.py`；如果机器上还留着老版本打的补丁，第一次执行时先还原它再按配置方式生效。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`run_lan`、`run_lan_restore`、`detect_lan`、`detect_lan_restore`、`run_config`、`build_plan` 与 `--lan` 帮助文案）、`packaging/tests/install-stack.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`、`docs/webui.md`

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（既有 LAN 场景 10 改造 + 新增迁移/幂等用例：伪 `http_utils.py`、临时 `data-dir`、stub `nanobot`；直接断言 `config.json` 内容与 `http_utils.py` 是否含 marker）

> 🔵
**Status:** ready-for-agent

**MR:**

- [ ] `--lan on`：`channels.websocket.tokenIssueSecret` 被写入（随机 ≥24 字符；已存在非空值则**保留原值**），`websocketRequiresToken` 为真，`channels.websocket.host` 为可对外地址（沿用现有 `host_ip()` 逻辑，`0.0.0.0` 亦可）；已安装的 `http_utils.py` 里不再出现 `# nanobot-install-stack: LAN bootstrap`。
- [ ] `--lan on` 幂等：连续执行两次，密码与配置文件其余内容不变（除 `installed_at` 之类既有可变字段之外零 diff），不重复生成、不重复备份。
- [ ] 迁移：预置一个带 `LAN_MARKER` 的旧 `http_utils.py`，`--lan on` 后该文件被还原（marker 消失、内容回到原样），配置里出现密码，控制台说明"已改为配置方式，不再修改安装文件"。
- [ ] `--lan off`：`channels.websocket.host` 回 `127.0.0.1`；安装器生成的密码被移除（本机恢复免密码）；密码是人工设置时保留该字段并打印提示"密码为你手工设置，未改动；如需本机免密码请自行删除"。老补丁存在时同样被还原。
- [ ] `detect_lan` / `detect_lan_restore` 只看配置（密码是否为本安装器写入 + host 是否为对外地址），不再依赖源码 marker 与 `http_utils.py` 的 mtime；重复安装不会反复重启网关（已就绪即跳过）。
- [ ] 控制台一次性打印密码与其存放位置（`<data-dir>/config.json` → `channels.websocket.tokenIssueSecret`），并在 `build_plan` 的计划项里把「开放局域网网关访问（无鉴权…）」改为「开放局域网 WebUI（需密码）」。
- [ ] 保持既有安全边界：不改 `websocketRequiresToken` 的默认值、不动 trusted-proxy 分支、不执行任何 PM2 全局命令、不碰不属于本栈的应用（`install-stack.test.sh` 现有 344 条断言全绿）。
- [ ] 文档同步：`packaging/docs/INSTALL-STACK.zh-CN.md` 的 `--lan` 说明与 LAN 小节（现第 122、184 行）改为「写入 `tokenIssueSecret`，浏览器输入该密码」，删除「无鉴权」表述并写清 `--lan off` 的还原行为；`docs/webui.md` 的 LAN 小节补一句"离线安装器 `--lan on` 会自动生成该密码"。
- [ ] `bash packaging/tests/install-stack.test.sh` 全绿，新增断言随票提交；`bash packaging/tests/delivery.test.sh` 不受影响（如涉及脚本清单需同步）。

**Part of:** `.scratch/lan-webui-access/spec.md`

## Out of Scope

- `/webui/bootstrap` 的响应体与 WebUI 提示（02）。
- 重打交付包、刷新 Kylin 交付目录。
- 给 WebUI 加账号体系或 HTTPS。
- `install-webui`（浏览器安装向导）里的 LAN 开关：若它复用同一函数则自动跟随，不单独改界面。

## 风险

- `config.json` 是 pydantic 模型：写入必须走既有 JSON 结构（`channels.websocket.*`），不能用自定义注释或额外字段；"密码是否安装器生成"要放在 `<data-dir>` 的旁路文件里。
- 现场可能同时存在"老补丁 + 人工改过 `host`"的机器：迁移时要先还原文件再写配置，且不要覆盖人工设置的 `host` 以外的字段。
- 密码一旦生成就被写进日志/控制台：提示语要说明这是 WebUI 密码、可改，避免被当成敏感凭据贴进工单（与既有人工设置路径同等级）。
- `restart_gateway_if_running` 的失败目前被 `|| true` 掩盖过（06 票修过一处）：改 `detect_lan` 后要确保"配置已写入但网关没重启"能被识别并提示，而不是静默成功。

## 交接

- 阶段：spec → dev
- 起点：`packaging/install-stack.sh` 的 `run_lan`（约 1350–1445 行）现以追加 Python 覆写实现，`LAN_MARKER` 为 `# nanobot-install-stack: LAN bootstrap`
- 现状证据：`packaging/docs/INSTALL-STACK.zh-CN.md:122`「`--lan on` 会显式开放局域网 bootstrap（无鉴权，需配合防火墙白名单）」；`:184`「把 `channels.websocket.host` 改成主机当前 IP，并在防火墙放行端口」（没提密码）
- 配置侧已就绪：`nanobot/webui/ws_http.py::_handle_bootstrap` 用 `token_issue_secret or token` 校验 `Authorization: Bearer` / `X-Nanobot-Auth`，WebUI 的 `fetchBootstrap` 已会带 `X-Nanobot-Auth`
- 需要对方：只动 LAN 这一段与配置写入，别顺手改 `run_config` 的其它字段
