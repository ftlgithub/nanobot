# 09: 打包、文档与端到端演练

**What to build:** 把 WebUI 安装向导装进语音交付目录：启动器、WebUI 静态资源与服务端、驱动脚本都随包提供并写入 `SHA256SUMS`；文档同步（WebUI 交互稿、原型 README、交付说明），且不改 TUI 文档的语义。最后在 Kylin 主机用独立端口完成一次真实安装和一次卸载，确认其他 PM2 应用与 `dump.pm2` 不受影响，对照原型逐屏检查，并跑绿全套测试。

**Blocked by:** 07, 08

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build/`、`packaging/docs/`、`packaging/webui/`、`packaging/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/09-package-docs-e2e

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/11

- [ ] 交付目录包含 `start-installer-webui.sh`、WebUI 资源与服务端、`install-stack-driver.sh`；`SHA256SUMS` 覆盖这些文件且校验通过。
- [ ] WebUI 交互稿、原型 README 与交付说明反映驱动协议、`already_ready` 和三项扩展配置值；TUI 文档语义不变。
- [ ] 在 Kylin 主机用独立端口（如 8091）跑通一次安装与一次卸载；其他 PM2 应用与 `dump.pm2` 前后不变，有证据。
- [ ] 安装六屏逐屏对照 `index.html`、卸载六屏对照 `uninstall.html`，无自创控件、颜色或 token。
- [ ] 真实主机上复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程。
- [ ] 全套测试绿：`install-stack` 黑盒、WebUI HTTP、前端纯函数、结构 lint。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 新功能或视觉调整（发现的问题回到对应票或新票）。
- HTTPS、账号、多用户与长期常驻。

**风险**

- 交付目录是扁平手写清单，容易漏文件；用 `SHA256SUMS` 与一次全新环境解包演练兜底。

## 交接

- 2026-12-20 blocked（未收口，Status 保持 `in-progress`）：worker 完成交付目录/文档/测试与本地验收，PR #11 `643c806cf`（base `sync/v0.4.2`）已开。
- 外部阻塞：当前网络 192.168.2.138 到 Kylin 主机 192.168.12.26 的 ping/nc/ssh 多次探测均超时；8091 真机安装/卸载、其他 PM2 应用与 `dump.pm2` 前后对比、真机逐屏截图及复制/下载/日志/退出未执行。
- 已升级 owner 决策：item #82（提供可访问 192.168.12.26 的网络/跳板机补跑，或确认按「Kylin 真机 e2e 未执行」风险验收）。
- 本地已完成：install-stack.test.sh PASS=182 FAIL=0；WebUI HTTP unittest 42/42；`node --test test_state.mjs` 38/38；delivery.test.sh PASS=15 FAIL=0；delivery --check 33 文件 OK；全新解包校验与本地卸载六屏 Chrome 探针 42/42。
- 2026-12-20 04:09 对账第 2 轮（⚠）：worker `ctx_afe4b7555745` 已结算 `state=failed / liveness=exited`，无活 worker；票仍 blocked，等 owner 裁定 item #82。不重复建 item、不派新工，Status 保持 `in-progress`（裁定后按端口收口）。
- 2026-12-20 04:44 对账第 3 轮（⚠）：worker `ctx_afe4b7555745` 仍为 `state=failed / liveness=exited`，无活 worker；item #82 仍为 Needs you（owner 未裁定），item #83 已因重复被取消。不重复建 item、不派新工，Status 保持 `in-progress`（裁定后按端口收口）。
