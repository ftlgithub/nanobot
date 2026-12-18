# 0002 安装器 WebUI 的信任边界：一次性 token + 内存会话，不做 TLS 与账号

- 状态：Accepted（2026-12-18，owner 接受）
- 日期：2026-12-18
- 范围：`packaging/webui/server/auth.py`、`http.py`、`state.py`、`packaging/webui/start-installer-webui.sh`

## 背景

安装器服务在目标服务器上以 root 执行（需要改目录、PM2、systemd、docker），但操作者在另一台笔记本的浏览器里访问，默认绑定 `0.0.0.0:8090`。现场没有证书、域名或账号源；同类工具常见的 HTTP Basic、自签证书、密码都会让「终端打一条链接、浏览器打开」的路径多出步骤或警告。同时，刷新恢复与「另一标签页只读」要求服务端有会话身份；写接口能改 root 环境、卸载能删除目录，所以防线必须写清楚而不是顺其自然。

## 决策

- **身份**：启动时生成 256-bit 一次性 token，只打印在服务器终端（URL query）；首次访问用 `secrets.compare_digest` 校验并在锁内原子消费，换取独立随机会话 id 的 cookie（`HttpOnly; SameSite=Strict; Path=/`，无 `Secure`），随后 `303` 到不带 token 的 `/`；无效与已用同一错误页，不回显 token。
- **会话**：只在内存，不落盘；空闲 15 分钟过期，任务结束（无 `--keep-alive`）或用户点退出即全失效；服务退出即消失。
- **写接口**：`SameSite=Strict` 为主；要求 `Content-Type: application/json`；`Origin` 必须等于 `http://<Host>:<port>` 或缺失；`Host` 必须是本机 IP 字面量或 `localhost`（同时挡 DNS rebinding）；`Sec-Fetch-Site: cross-site` 拒绝。
- **下载与静态**：下载接口不接受路径参数，按角色返回当前任务的报告/日志；静态资源用启动时建的表或 `realpath` + `commonpath`；响应统一 `Cache-Control: no-store`、`Referrer-Policy: no-referrer`、`X-Content-Type-Options: nosniff`，前端 `Content-Security-Policy: default-src 'self'`。
- **root 面**：子进程一律 argv 数组；表单字段在编译成 argv 前过允许列表（端口为数字、路径不以 `-` 开头、不含换行/NUL、组件为枚举）；卸载的删除目标只来自检测结果/默认值/本次安装会话记录，**不来自客户端**；`remove_dir` 拒绝清单扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身。
- **不做**：HTTPS、账号/密码、多用户、把默认绑定改成 `127.0.0.1`（仍 `0.0.0.0` 并在终端提示仅可信内网）。

## 被否方案

| 方案 | 否掉的原因 |
|---|---|
| 默认绑定 `127.0.0.1`，要求 SSH 端口转发 | 浏览器在另一台机器上；额外的隧道步骤正好抵消「不用 SSH 敲命令」的动机 |
| 自签 HTTPS | 浏览器证书警告会训练用户点「继续」，证书分发是新的现场步骤；流量本身只在可信内网 |
| 账号 + 密码（HTTP Basic 等） | 多一套凭据分发/找回；与单条链接相比没有实质安全增益（token 是 256-bit 且一次性） |
| token 长期留在 cookie/localStorage | 地址栏与历史残留长期凭据；XSS 可直接读取 localStorage |

## 后果

- 能在局域网嗅探 HTTP 的人可拿到 cookie，在会话有效期内以该会话操作。这是明示接受的代价，靠一次性 token、短生命周期、空闲过期与「仅可信内网」限缩。
- 后续若有人「补齐」TLS 或账号，会改变 URL 流程与现场操作步骤，需新 ADR 推翻本条（条目顶部标 `Superseded by NNNN`）。
- `Host` 必须是 IP/localhost 意味着不支持域名与反向代理；将来要支持需改本决策。
- 服务以 root 解析 HTTP：只用标准库、不执行客户端字符串、不拼 shell，评审按此把关。

## 风险

- 终端 scrollback 里的 token 可被同机其他用户看到：与 TUI 在同一终端操作同级的风险，不做额外处理。
- 15 分钟空闲过期可能让长任务等待中的页面被登出：任务运行中不触发空闲过期，只在无任务且无请求时计时。
