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

**MR:**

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
