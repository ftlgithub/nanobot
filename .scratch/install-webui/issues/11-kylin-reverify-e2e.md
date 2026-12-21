# 11: Kylin 真机复验：8091 安装/卸载、PM2/dump.pm2 对比与逐屏对照

**What to build:** 等 Kylin 主机 192.168.12.26 网络恢复后，用 09 交付的语音交付包与 `start-installer-webui.sh` 在独立端口（如 8091）补跑真机验收：真实安装一次、卸载一次，确认其他 PM2 应用与 `dump.pm2` 前后不变，对照原型逐屏检查，并验证真实主机上的复制值、报告下载、日志查看、退出服务（退出后无残留进程），留存证据与截图。

**Blocked by:** 09

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build/`、`packaging/docs/`、`packaging/webui/`、`packaging/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/11-kylin-reverify-e2e

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/12

- [ ] Kylin 主机（192.168.12.26）独立端口（如 8091）跑通一次安装与一次卸载，有日志/报告证据。
- [ ] 其他 PM2 应用与 `dump.pm2` 前后不变，有前后对照证据。
- [ ] 安装六屏逐屏对照 `packaging/webui/prototype/index.html`、卸载六屏对照 `packaging/webui/prototype/uninstall.html`，无自创控件、颜色或 token；保存截图。
- [ ] 真实主机上复制值、报告下载、日志查看、退出服务均可用；退出后无残留进程。
- [ ] 复验结论与证据回写票面；发现的问题回对应票或拆新票。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 新功能或视觉调整（发现的问题回到对应票或新票）。
- 重跑或修改 09 已完成的本地交付/测试（除非真机发现缺陷）。

## 风险

- 2026-12-20 当前网络 192.168.2.138 到 192.168.12.26 的 ping/nc/ssh 全部超时；等周一 Kylin 恢复后再解除 hold 派工，避免空转。
- 派工前先确认网络可达；若仍不可达，回报 blocked 交 owner，不改验收标准。

## 交接

- 2026-12-20 由 09（item #82 owner 裁定）拆出：09 已完成的本地交付/测试证据保留在 09 与 PR #11；真机验收债务由本票周一 Kylin 恢复后单独处理。当前 `hold`，解除后改 `ready-for-agent` 派工。
- 2026-12-21 09:20 owner 指令（chief 转达）：Kylin 已恢复可达。`ssh kylin11`（root@192.168.12.26，key 登录）实测成功（Kylin V11，`localhost.localdomain`）；8090/8091 空闲。主机当前 PM2 有多套应用（含 nanobot-gateway / nanobot-tts 等），操作前先保存 `pm2 dump`/应用清单基线，确认安装+卸载流程不破坏其他 PM2 应用与既有数据；若与验收前提冲突或不可安全执行，回报 blocked 交 owner，不改验收标准。
- 2026-12-21 收口（dev → in-review）：worker `ctx_7562fc96457f` 完成，PR #12 head `534fbf7cb`（base `sync/v0.4.2`）。Kylin 8091 真机复验：09 预构建交付包因 `install-stack.sh` 早于 `$SCRIPT_DIR/main` 修复首次安装失败，已按当前基线用 `build-delivery.sh` 刷新交付包后复验通过——安装探针 53/53、卸载 38/38，21 个既有 PM2 应用与 `dump.pm2` sha 前后不变，既有服务健康保持，12 屏对照原型、复制/报告下载/日志/退出无残留均通过，测试脚手架已清理。新增 flat-delivery 回归测试与验证记录 `packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md`；证据目录 `/Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/`。测试：`install-stack.test.sh` 221/0、`delivery.test.sh` 16/0、`test_http.py` 45/45、`test_state.mjs` 43/43。
- 遗留待 owner 决定（已建 item）：是否从当前基线重出并替换 09 交付包产物；两个 P3（卸载执行屏 purge 步骤详情固定列 4 目录、`build-delivery --check` 中文 locale 计数显示 0）的去向。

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
