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

**MR:**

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
