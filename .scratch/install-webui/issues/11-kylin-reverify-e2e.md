# 11: Kylin 真机复验：8091 安装/卸载、PM2/dump.pm2 对比与逐屏对照

**What to build:** 等 Kylin 主机 192.168.12.26 网络恢复后，用 09 交付的语音交付包与 `start-installer-webui.sh` 在独立端口（如 8091）补跑真机验收：真实安装一次、卸载一次，确认其他 PM2 应用与 `dump.pm2` 前后不变，对照原型逐屏检查，并验证真实主机上的复制值、报告下载、日志查看、退出服务（退出后无残留进程），留存证据与截图。

**Blocked by:** 09

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build/`、`packaging/docs/`、`packaging/webui/`、`packaging/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/11-kylin-reverify-e2e

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/12

- [x] Kylin 主机（192.168.12.26）独立端口（如 8091）跑通一次安装与一次卸载，有日志/报告证据。
- [x] 其他 PM2 应用与 `dump.pm2` 前后不变，有前后对照证据。
- [x] 安装六屏逐屏对照 `packaging/webui/prototype/index.html`、卸载六屏对照 `packaging/webui/prototype/uninstall.html`，无自创控件、颜色或 token；保存截图。
- [x] 真实主机上复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程。
- [x] 复验结论与证据回写票面；发现的问题回对应票或拆新票。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 新功能或视觉调整（发现的问题回到对应票或新票）。
- 重跑或修改 09 已完成的本地交付/测试（除非真机发现缺陷）。

## 风险

- 2026-12-20 当前网络 192.168.2.138 到 192.168.12.26 的 ping/nc/ssh 全部超时；等周一 Kylin 恢复后再解除 hold 派工，避免空转。
- 派工前先确认网络可达；若仍不可达，回报 blocked 交 owner，不改验收标准。

## Review Digest
- 改动面：`packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md`（新增 158 行：安装/卸载逐屏、PM2/dump 对照、复制/报告/日志/退出、问题与证据索引）、`packaging/tests/install-stack.test.sh`（+15：`driver-install-flat-delivery` 从 webui/ cwd 验 flat 交付 main/ 查找）
- 风险点：09 预构建交付包过期致真机安装失败（已定位 item 98 修复 + 刷新包复验）；共享 PM2 主机上的隔离；purge 步骤详情文案 P3
- 建议先测：Kylin 8091 刷新交付包后完整安装→卸载一轮，核对 21 个 PM2 应用与 dump.pm2 哈希不变、12 屏对照原型、复制/报告/日志/退出；从 webui/ cwd 启动 flat 交付
- 已知未覆盖：`build-delivery --check` 中文 locale 计数显示 0（P3、拆 item）；`driver_step_detail()` purge 详情固定列 4 目录与实际选择不符（P3、拆 item）；真机脚手架已清理不可重放，靠证据留档
- 验证：隔离 worktree @ `534fbf7cb` 四套全绿（install-stack 221/0、delivery 16/0、test_http py3.12 45/45、test_state 43/43）；反证删 `install-stack.sh:1119` 的 `$SCRIPT_DIR/main|voice` → 恰 2 红（219/2）承重；review `6434228115` COMMENTED、0 inline
- QA 建议：full（非测试文档 158 行 > T0；真机流程 + 共享 PM2 主机隔离，需按证据复核）

## 交接

- 阶段：merge → done
- 结论：QA PASS_WITH_RISK（full，5/5）；PR #12 head `534fbf7cb`，Kylin 真机独立复跑安装 55/55 + 卸载 41/41，PM2 21→22→21 与 `dump.pm2` 哈希不变
- 独立复测：见下方 `## QA Evidence`；证据目录 `~/.orca/bots/qa-butler/evidence/qa-iw11-534fbf7cb/`
- 线程/门禁：PR #12 OPEN / MERGEABLE / CLEAN，reviews 1 COMMENTED、inline 0、comments 0、checks 0；与 `origin/sync/v0.4.2 c616154e3` merge-tree 无冲突
- 遗留风险：P3 已拆 #12/#13；QA 只装 main+extras（未传 7.8GB TTS 包）；09 预构建原件已被原地刷新（原始哈希/截图存 `attempt-09-prebuilt/`）
- 链接：https://github.com/ftlgithub/nanobot/pull/12 / 验证文档 `packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md`
- QA: full

## Worker Report

status: succeeded — Kylin 8091 真机安装/卸载复验通过（刷新交付包后 53/53 + 38/38 PASS）；09 预构建交付包过期导致首次安装失败，已定位、以当前基线刷新交付包复验并新增回归测试
branch: feat/11-kylin-reverify-e2e @ 534fbf7cb（origin 与 gitlab 均已 push，base sync/v0.4.2）
mr: https://github.com/ftlgithub/nanobot/pull/12
tests: install-stack.test.sh PASS=221 FAIL=0（含新增 flat delivery 2 项）；delivery.test.sh PASS=16 FAIL=0；test_http.py py3.12 45/45 OK；test_state.mjs 43/43
acceptance: [x] Kylin 8091 一次真实安装与一次卸载（日志/报告证据，flush delivery 后探针 53/53+38/38）；[x] 其他 21 个 PM2 应用逐字段与 dump.pm2 sha 前后不变（43c41bcf…），既有 systemd/配置/健康 18790/8081/9100=200 与 qwen3-asr 不变；[x] 安装 6 屏对照 prototype/index.html、卸载 6 屏对照 prototype/uninstall.html（15 token 一致/无新增颜色/无外链，截图+并排对照已存）；[x] 真机复制 6 项（非安全上下文回退路径值精确）、报告下载字节一致（d5aa6635…/da7d9512…）、完整日志逐行一致、退出/完成后无残留进程/端口/目录/单元/PM2 日志；[x] 结论与证据回写验证文档（证据目录 /Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/）；注：09 预构建包本身安装失败，复验对象为按当前基线刷新的交付包
risks: 09 预构建交付产物（2026-12-20 03:37，install-stack d0a27da4）缺少 4a97f0f9e 的 $SCRIPT_DIR/main|voice 查找，需从当前基线重出并替换；P3 卸载执行屏 purge 步骤详情固定列 4 目录与实际选择不一致（实际删除按选择，ASR/TTS 未动）；P3 build-delivery --check 中文 locale 计数显示「0 个文件」（exit 0，LC_ALL=C 35/35 OK）；真机 Chrome headless 需 --password-store=basic 与帧驱动（脚手架参数）；既有界面内容与静态原型差异见文档 §7/§8
questions: 是否从当前基线重出/替换 09 交付包产物；P3 purge 步骤详情文案是否拆新票（或回 04/09）；P3 build-delivery 计数是否回对应票
poteto: poteto-mode, playbooks/investigation, deslop, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units
design-delta: n/a（票面 Design: n/a；12 屏对照原型无新增 token/颜色/控件，既有内容差异见验证文档 §8）

## QA Evidence

- run 1797821124 · head `534fbf7cb` · 2026-12-21 11:09 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #12 2 文件 +173/−0：非测试文档 158 行 + 测试 +15；`qa-tier.sh suggest` T1 `review_suggest_not_smoke(full)` / 非测试 158>30 → 交接 `QA: full` 只升不降取 full，3600s 预算实际 ~1245s 未超时）
- MR：https://github.com/ftlgithub/nanobot/pull/12 `OPEN` / `MERGEABLE` / `CLEAN`，head `534fbf7cb` 与 `git ls-remote` / REST 一致，base `sync/v0.4.2`；reviews 1 COMMENTED、inline 0、comments 0、checks 0；与 `origin/sync/v0.4.2 c616154e3` merge-tree 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | Kylin 主机独立端口跑通一次安装与一次卸载，有日志/报告证据 | ✅ | 隔离 worktree `/Users/ftl/.qa-nanobot-iw11-534fbf7cb` @ `534fbf7cb` 独立 `build-delivery.sh`（36 顶层文件；上传省去未选的 7.8GB TTS 包，其余 35 项 `sha256sum -c` 35/35 OK）；自写 CDP 探针（非 worker 探针）真机 8091 复跑：安装 55/55、卸载 41/41；安装报告 1527B `09e834d2…`、卸载报告 1680B `6fd82ad4…`，均与 `/api/report` 字节一致；完整日志 71/16 行与 `/api/log` 逐行一致（`run/probe-install.log`/`run/probe-uninstall.log`/`run/*-results.json`/`run/*-report.*`/`delivery-check.log`） |
| 2 | 其他 PM2 应用与 `dump.pm2` 前后不变，有前后对照证据 | ✅ | 基线 21 apps → 安装期间 22（+`qa11-gateway` online）→ 卸载后 21，规范化 name/pm_id/pid/status/restart/exec/cwd/args 与基线逐字段 equal；`dump.pm2` SHA256 始终 `43c41bcf…`；既有两 systemd 单元/TTS/ASR/config 哈希不变（`beedcc4c…`/`db85d116…`/`63336c41…`/`a119e113…`/`0c5c6b96…`）；18790/8081/9100=200、qwen3-asr Up；测试单元移除、前缀/数据目录已删、无残留进程/端口（`run/during-install-pm2-raw.json`/`run/after-uninstall-pm2-raw.json`/`baseline-vs-post-final.txt`/`run/after-uninstall-host.txt`/`run/after-cleanup-host.txt`） |
| 3 | 安装六屏/卸载六屏逐屏对照原型，无自创控件、颜色或 token；保存截图 | ✅ | 12 屏真机截图 `run/install-01-detect.png`…`install-06-result.png`、`run/uninstall-01-detect.png`…`uninstall-06-result.png`（外加默认/错误/确认门/完整日志/关闭页）；`static-token-audit.txt`：app styles.css 15 token 与两份原型完全一致、无原型外十六进制色、无外链、断点 640/900 一致；探针逐屏 computed style 断言通过（body/card/pill/btn/log token）；DOM 控件与原型组件一致 |
| 4 | 真机复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程 | ✅ | 真实非安全上下文 `http://192.168.12.26:8091`（`isSecureContext=false`、无 clipboard API）：6 个复制按钮走 textarea+copy 回退，值精确（2 地址 + 3 扩展值 + 转写 JSON），无错误/残留 textarea；报告下载字节与 `/api/report` 一致；完整日志与 `/api/log` 逐行一致；退出服务/完成显示「安装向导已关闭」，WebUI 进程消失、8091 释放；卸载后无测试网关/进程/端口，主机清理后再次核对回基线（`run/install-copy-results.json`/`run/install-log-*`/`run/uninstall-log-*`/`run/*-after-exit.txt`/`run/*-closed.png`） |
| 5 | 复验结论与证据回写票面；发现的问题回对应票或拆新票 | ✅ | PR #12 新增 `packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md` 记录结论/12 屏对照/证据索引；P3 已拆 `.scratch/install-webui/issues/12-delivery-check-locale-count.md`、`13-driver-purge-step-detail.md`（主线提交 `4ad5cbc58`）；本段 QA Evidence 回写票面 |

### 反证 / 测试
- 隔离 worktree @ `534fbf7cb`：`install-stack.test.sh` PASS=221 FAIL=0；`delivery.test.sh` PASS=16 FAIL=0；`test_http.py` 45/45（py3.11/3.12）；`test_state.mjs` 43/43
- 反证：去掉 `install-stack.sh:1119` 的 `$SCRIPT_DIR/main "$SCRIPT_DIR/voice"` → PASS=219 FAIL=2（恰新增 `driver-install-flat-delivery` 2 断言红），还原后 221/0（`cp-flat-lookup.log`）
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-iw11-534fbf7cb/`（`SUMMARY.md`、`run/` 全量、`run1/` 首次试跑记录、`static-token-audit.txt`、`cp-flat-lookup.log`、`baseline-vs-post-final.txt`）；QA worktree `/Users/ftl/.qa-nanobot-iw11-534fbf7cb`

### 遗留风险
- QA 真机复跑只装 main+extras，未上传/安装 7.8GB TTS 包；TTS/ASR 安装路径未在本轮真机覆盖（与 worker 同范围，因共享 PM2 主机隔离）。
- 09 预构建交付目录已被 10:46 原地刷新，原始过期包（`d0a27da4…`）仅存 `attempt-09-prebuilt/` 哈希与截图，无法独立重放该失败；当前源码已含 `4a97f0f9e` 修复，新测试反证承重。
- P3（既有/已拆票）：purge 步骤详情固定列 4 目录（#13）；`build-delivery --check` 中文 locale 计数 0（#12）；静态原型与既有实现内容差异及 item 99 `dir-*` 目录选择弹窗（doc §7/§8，非本票新增）；安装期间 `$HOME/.nanobot/updates` 残留更新缓存目录（隔离 HOME 内观察到，卸载不清，非进程/非程序目录）。
- 视觉结论来自无头 Chrome 12 屏截图 + computed style/静态 token 审计，未做实体显示器人工目视。

## Outcome

MR !12 merged at f2198c68e by merge-butler; tests (clean worktrees at head 534fbf7cb and merge f2198c68e): install-stack.test.sh PASS=221 FAIL=0, delivery.test.sh PASS=16 FAIL=0, python3.11 unittest test_http.py 45/45 OK, node --test test_state.mjs 43/43. No registered test command; acceptance re-run from ticket Worker Report.
