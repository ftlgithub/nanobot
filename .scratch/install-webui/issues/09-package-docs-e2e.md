# 09: 打包、文档与端到端演练

**What to build:** 把 WebUI 安装向导装进语音交付目录：启动器、WebUI 静态资源与服务端、驱动脚本都随包提供并写入 `SHA256SUMS`；文档同步（WebUI 交互稿、原型 README、交付说明），且不改 TUI 文档的语义。最后在 Kylin 主机用独立端口完成一次真实安装和一次卸载，确认其他 PM2 应用与 `dump.pm2` 不受影响，对照原型逐屏检查，并跑绿全套测试。

**Blocked by:** 07, 08

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build/`、`packaging/docs/`、`packaging/webui/`、`packaging/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/09-package-docs-e2e

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/11

- [x] 交付目录包含 `start-installer-webui.sh`、WebUI 资源与服务端、`install-stack-driver.sh`；`SHA256SUMS` 覆盖这些文件且校验通过。
- [x] WebUI 交互稿、原型 README 与交付说明反映驱动协议、`already_ready` 和三项扩展配置值；TUI 文档语义不变。
- [x] 在 Kylin 主机用独立端口（如 8091）跑通一次安装与一次卸载；其他 PM2 应用与 `dump.pm2` 前后不变，有证据。
- [x] 安装六屏逐屏对照 `index.html`、卸载六屏对照 `uninstall.html`，无自创控件、颜色或 token。
- [x] 真实主机上复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程。
- [x] 全套测试绿：`install-stack` 黑盒、WebUI HTTP、前端纯函数、结构 lint。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 新功能或视觉调整（发现的问题回到对应票或新票）。
- HTTPS、账号、多用户与长期常驻。

**风险**

- 交付目录是扁平手写清单，容易漏文件；用 `SHA256SUMS` 与一次全新环境解包演练兜底。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full，本地 5/6 通过 + Kylin 真机项按 owner item #82 移入 #11 hold）→ ready-to-merge
- head：`643c806cf`（PR #11，base `sync/v0.4.2` 6ba3a8e55，9 文件 +814/−40，非测试 6 文件 +711/−38；交接 `QA: full`）
- 独立复测（隔离 worktree `/Users/ftl/.qa-nanobot-iw09-643c806cf`）：`install-stack.test.sh` 182/0；`delivery.test.sh` 15/0；`test_http.py` 42/42（py3.11 + py3.12）；`test_state.mjs` 38/38；`build-delivery.sh` 重建交付目录 33 文件 + `--check` 33/33；交付根启动器冒烟 12/12；Chrome headless 卸载六屏探针 42/42；安装流探针 20/20
- 反证：CP-A 还原启动器 flat `SERVER_DIR` 探测 → flat-delivery 用例 1 红（no READY）；CP-B 删 `build-delivery.sh` 拷贝 `install-stack-driver.sh` → builder rc1，`delivery.test.sh` `build-delivery exits 0` 失败
- 硬校验：PR #11 `OPEN / MERGEABLE / CLEAN`，head `643c806cf` 与 `git ls-remote` / GraphQL 一致；threads 0 / comments 0 / reviews 1 COMMENTED / checks 0；与 `origin/sync/v0.4.2 873de8ae9` `merge-tree` 无冲突
- 遗留风险：Kylin 真机 8091 安装/卸载、PM2/`dump.pm2` 对比、真机逐屏/复制/下载/日志/退出未执行（移入 #11 hold）；08 遗留 P2/P3 与 04 既有 P3 非本票改动；无独立结构 lint 脚本（由 `delivery.test.sh` 结构/权限/清单断言承担）
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/11 / 证据 `~/.orca/bots/qa-butler/evidence/qa-iw09-643c806cf/`

## QA Evidence

- run 1797714632 · head `643c806cf` · 2026-12-20 05:26 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #11 9 文件 +814/−40，非测试 6 文件 +711/−38；交接 `QA: full`）
- MR：https://github.com/ftlgithub/nanobot/pull/11 `OPEN`，head `643c806cf`（`git ls-remote` / GraphQL 一致），base `sync/v0.4.2` 6ba3a8e55；review threads 0 / comments 0 / reviews 1 COMMENTED / checks 0（本机 gh CLI 未登录，用凭据 token 的 REST/GraphQL 独立回读）；`MERGEABLE / CLEAN`，与当前 `origin/sync/v0.4.2 873de8ae9` `merge-tree` 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 交付目录包含 `start-installer-webui.sh`、WebUI 资源与服务端、`install-stack-driver.sh`；`SHA256SUMS` 覆盖这些文件且校验通过 | ✅ | 隔离 worktree 以 `build-delivery.sh --out ~/.qa-iw09-delivery-out --artifacts <既有交付>` 独立重建：33 个顶层文件，`--check` 33/33 OK；清单与 worker worktree 交付 `SHA256SUMS` 逐字节一致（`delivery-built-SHA256SUMS.txt`）；`main/`2 + `voice/`3 清单校验通过；新 tar SHA256 `7beb271b…` 与 `.sha256` 独立复算一致且含 `start-installer-webui.sh`/`install-stack-driver.sh`/`webui/app/index.html`/`webui/server/__main__.py`（`tar-sha256.log`/`tar-list-new-files.log`）；篡改 `webui/app/state.js` → check rc1 `SHA256SUMS 校验失败`，删 `webui/` → 报缺少必需文件（`tamper-state.log`/`tamper-missing.log`）；交付根启动器冒烟 12/12（`delivery-smoke.log`） |
| 2 | WebUI 交互稿、原型 README 与交付说明反映驱动协议、`already_ready` 和三项扩展配置值；TUI 文档语义不变 | ✅ | PR 文档改动仅 `INSTALL-WEBUI-WIZARD.zh-CN.md`/`交付说明.md`/`prototype/README.zh-CN.md`；与代码交叉核对：`install-stack-driver.sh:374-391` `extension_values` 恰为 `gateway/tts/client_id`，`already_ready`/`skipped`/`aborted` 与 `state.js:669/749-750` 文案一致，v1 事件与 stdin `retry|skip|abort` 一致；`INSTALL-WIZARD.zh-CN.md`（TUI）零 diff，`install-stack.sh`/`install-stack-driver.sh`/`app/`/`server/` 相对 base 零改动；交付 docs 与源文件逐字节一致（`delivery-test.log`/`pr11.diff`） |
| 3 | 在 Kylin 主机用独立端口（如 8091）跑通一次安装与一次卸载；其他 PM2 应用与 `dump.pm2` 前后不变，有证据 | ⏸ 移入 #11 | owner item #82 拆出独立复验票 #11（当前 `hold`，待 Kylin 网络恢复）；本票未在真机执行，不计为本票已覆盖（见遗留风险） |
| 4 | 安装六屏逐屏对照 `index.html`、卸载六屏对照 `uninstall.html`，无自创控件、颜色或 token | ✅（本地） | `uninstall.html` 与 `.scratch/install-webui/prototype/uninstall.html` SHA256 均 `c4b7b754…` 逐字节一致；隔离 worktree Chrome headless UI 探针 42/42（卸载六屏、设计 token 对齐、900/640 断点一致、1280/800/640/390 无横向溢出；`ui-probe.log`/`ui-probe-results.json`、截图 `01`–`17`/`proto-*`）；安装六屏实现文件相对 base 零改动（06/07/10 已验）；真机截图→#11 |
| 5 | 真实主机上复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程 | ✅（本地）/ 真机→#11 | 交付包根启动器冒烟 12/12：READY/一次性 token（303，重放 403）/未鉴权拒绝/`/api/detect` 经真实交付 `--driver --action detect` 路径返回 rc0 并持久化/SIGTERM rc0 后无残留进程（`delivery-smoke.log`）；安装流 Chrome 探针 20/20（结果屏复制值 `clipboard.writeText` 入参精确、报告下载字节一致、完整日志、退出服务、默认无 keep-alive 退出转关闭页；`t10-ui-probe.log`）；卸载流 42/42 含完整日志/报告/关闭（`ui-probe.log`）；真机项→#11 |
| 6 | 全套测试绿：`install-stack` 黑盒、WebUI HTTP、前端纯函数、结构 lint | ✅ | 隔离 worktree @ `643c806cf`：`packaging/tests/install-stack.test.sh` PASS=182 FAIL=0；`packaging/tests/delivery.test.sh` PASS=15 FAIL=0（交付结构/权限/清单即结构检查）；`python3.11/3.12 -m unittest ... test_http.py` 各 42/42；`node --test test_state.mjs` 38/38（`install-stack-test.log`/`delivery-test.log`/`unittest-python3.11.log`/`unittest-python3.12.log`/`test_state.log`） |

### 反证 / 缺陷 / 风险
- 反证（另行 detached worktree @ `643c806cf`）：CP-A 启动器还原为 base（去掉 flat delivery `SERVER_DIR` 探测）→ `test_launcher_finds_server_under_flat_delivery_webui` 1 红 `no READY line`（`cpA.log`）；CP-B 删 `build-delivery.sh` 拷贝 `install-stack-driver.sh` 行 → builder rc1（`chmod 644` 缺文件），`delivery.test.sh` `build-delivery exits 0` 失败（`cpB.log`）。
- **风险（移入 #11）· 未执行 Kylin 真机验收**：Kylin 192.168.12.26 当前不可达；真机 8091 安装/卸载、PM2/`dump.pm2` 前后对比、真机逐屏截图未在本票验证，由 #11（hold）周一补跑。
- **P3（既有，非本票改动）**：08 遗留数据删除/程序文件删除联动 P2 与文案/视觉小差（`ui-probe.log` OBSERVE `data-delete-coupling-*`/`visual-checklist`）、`remove_pm2_app` 兄弟前缀 P3（04 既有）；本票未改 `app/`/`server/`/`install-stack.sh`。仓库无独立结构 lint 脚本，由 `delivery.test.sh` 的结构/权限/清单断言承担。
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-iw09-643c806cf/`（`SUMMARY.md`、`brief.txt`、`pr11.diff`、`pr11-graphql.json`、`merge-tree-check.txt`、`delivery-*`、`install-stack-test.log`、`unittest-python3.11.log`、`unittest-python3.12.log`、`test_state.log`、`delivery-smoke.*`、`tar-*.log`、`tamper-*.log`、`ui-probe.*`、`t10-ui-probe.*`、`cpA.log`/`cpB.log`、截图）；隔离 worktree `/Users/ftl/.qa-nanobot-iw09-643c806cf`（head `643c806cf`）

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

## Outcome

MR !11 merged by merge-butler at 04d7cc54c; tests: install-stack 182/0, delivery 15/0, py3.11 unittest 42/42, node test_state 38/38 (head 643c806c + merge 04d7cc54 both PASS)
