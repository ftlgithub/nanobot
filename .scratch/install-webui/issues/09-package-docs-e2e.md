# 09: 打包、文档与端到端演练

**What to build:** 把 WebUI 安装向导装进语音交付目录：启动器、WebUI 静态资源与服务端、驱动脚本都随包提供并写入 `SHA256SUMS`；文档同步（WebUI 交互稿、原型 README、交付说明），且不改 TUI 文档的语义。最后在 Kylin 主机用独立端口完成一次真实安装和一次卸载，确认其他 PM2 应用与 `dump.pm2` 不受影响，对照原型逐屏检查，并跑绿全套测试。

**Blocked by:** 07, 08

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build/`、`packaging/docs/`、`packaging/webui/`、`packaging/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/09-package-docs-e2e

> ✅
**Status:** review-approved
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

- 阶段：review → qa
- 结论：APPROVE（建议）→ review-approved；review `6426372814` COMMENTED / 0 inline（无 Blocker、无未解决线程）
- head：`643c806cf`（PR #11，base `sync/v0.4.2`，9 文件 +814/−40，非测试 6 文件 +711/−38；交接 `QA: full`）
- 独立复测：隔离 worktree @ `643c806cf`：`install-stack.test.sh` PASS=182 FAIL=0；`test_http.py` 42/42（Python 3.11.15 + 3.12.11 各一遍）；`test_state.mjs` 38/38；`delivery.test.sh` 15/15（`build-delivery.sh --check` 随测试覆盖）
- 反证：① `start-installer-webui.sh:89` `cd "$SERVER_DIR"` 改回 `cd "$SCRIPT_DIR"` → 新增 `test_launcher_finds_server_under_flat_delivery_webui` 恰 1 红（no READY line），恢复复绿；② 删 `build-delivery.sh:204` 根启动器拷贝 → `delivery.test.sh` 的 `build-delivery exits 0` 恰 1 红，恢复复绿；两次探针后 worktree `git status --porcelain` 为空
- 验收：6 条中 4 条本地证据通过；Kylin 真机 8091 安装/卸载、其他 PM2 与 `dump.pm2` 前后对比、真机逐屏与复制/下载/日志/退出（owner item #82 裁定拆入独立复验票 #11）未执行，QA 列为待复验，不当本票已覆盖
- 硬校验：PR #11 `OPEN / MERGEABLE / CLEAN`；reviews 1（本报告）/ comments 0；status pending / 0 checks（head 无 CI，merge-butler head 复测）；diff 无票面文件；`uninstall.html` 与 scratch 原型 SHA256 `c4b7b754…` 逐字节一致；TUI `INSTALL-WIZARD.zh-CN.md` 零 diff
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/11 / review `6426372814`

## Review Digest
- 改动面：`packaging/build-delivery.sh`(+245 新建)、`docs/交付说明.md`(+117 新建)、`docs/INSTALL-WEBUI-WIZARD.zh-CN.md`(+35/−16)、`prototype/README.zh-CN.md`(+36/−20)、`prototype/uninstall.html`(+265，与 scratch 原型逐字节一致)、`start-installer-webui.sh`(+13/−2)、`stub-driver.sh`/`delivery.test.sh`/`test_http.py`（测试）
- 风险点：扁平交付根启动器 `SERVER_DIR` 定位、各级 `SHA256SUMS` 覆盖与篡改检测、文档驱动协议 v1/三项扩展值与代码语义一致
- 建议先测：交付根 `./start-installer-webui.sh --port 0` 起服务/握手；`build-delivery.sh --check` 全量；Kylin 真机在 #11
- 已知未覆盖：Kylin 8091 真机安装/卸载 + PM2/dump.pm2 对比 + 逐屏/复制/下载/日志/退出（owner item #82 拆票 #11）；head 无 CI
- 反证：×2 均承重（详见交接），全套 182/15/42×2/38 全绿，0 inline
- QA 建议：full（非测试 6 文件 +711/−38 ≫ T0）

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
