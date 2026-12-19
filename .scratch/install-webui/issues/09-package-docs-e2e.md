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
- 2026-12-20 owner 裁定（item #82）：拆独立 Kylin 复验票 #11（`.scratch/install-webui/issues/11-kylin-reverify-e2e.md`，等周一 Kylin 恢复后单独处理）；09 按已完成本地证据推进 review/QA，未执行的 Kylin 真机验收项移入 #11。
- 收口：PR #11 head `643c806cf`（base `sync/v0.4.2`，OPEN/MERGEABLE/CLEAN），交 in-review（review threads 0，未跑 CI 验收自检）。

## Worker Report

status: blocked — 交付目录/文档/测试/本地端到端全部完成并推送，仅 Kylin 真机 e2e 因目标主机不可达未执行
branch: feat/09-package-docs-e2e @ 643c806cf00400641143df11fa2a48c4200f0e1b（已合并 sync/v0.4.2，push 到 origin 与 gitlab）
mr: https://github.com/ftlgithub/nanobot/pull/11（OPEN / MERGEABLE / CLEAN，base sync/v0.4.2）
tests: install-stack.test.sh PASS=182 FAIL=0；WebUI HTTP unittest 42/42（py3.11 与 py3.12）；node --test test_state.mjs 38/38；packaging/tests/delivery.test.sh PASS=15 FAIL=0；delivery --check 33 文件 OK；新 tar（7beb271bae915f01ef8c24f24868ebeb348b675e6bce7c36e970fb6ae1f466c2）全新解包顶层 33+main 2+voice 3 校验 OK；解包交付根启动器 token/会话/detect 冒烟通过；本地卸载六屏 Chrome UI 探针 42/42
acceptance: [x] 交付目录含 start-installer-webui.sh、webui/app+server、install-stack-driver.sh 且 SHA256SUMS 33/33 通过（worktree packaging/build/nanobot-delivery-v0.4.2）；[x] 交互稿/原型 README/交付说明同步驱动协议、already_ready、三项扩展值，TUI 文档零 diff；[ ] Kylin 主机独立端口 8091 真实安装+卸载、其他 PM2 应用与 dump.pm2 前后不变证据；[ ] 真机逐屏对照原型（本地卸载六屏 42/42，安装六屏沿用 06/07/10 既有 QA 证据）；[ ] 真机复制值/报告下载/日志/退出服务（交付包本地冒烟通过）；[x] 全套本地测试绿
risks: Kylin 主机 192.168.12.26 从当前 192.168.2.138 网络多次 ping/nc/ssh 均超时（03:08–03:45 探测），真机安装/卸载、PM2/dump.pm2 对比与逐屏截图未执行；既有 08 P2 数据删除与程序文件删除联动、P3 报告标题未修（非本票、属 08 遗留）；旧安装 UI 探针 2 条 4.2s 快照时序误报非业务失败；真机未验证故交付包仅本地解包/启动/驱动协议验证
questions: 请提供可访问 192.168.12.26 的网络或跳板机，或确认是否按「Kylin 真机 e2e 未执行」风险验收；补跑需 8091 真实安装+卸载、PM2/dump.pm2 前后 diff、复制/下载/日志/退出与逐屏截图（已按 owner item #82 裁定拆票 #11）
poteto: poteto-mode, playbooks/feature, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a（票面 Design: n/a；未改既有视觉/组件/token，仅复制 uninstall.html 原型并同步文档）
