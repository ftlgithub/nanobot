# 05: 交付包重出（含网关修复的 main 离线包重建与交付目录刷新）

**What to build:** 按发布节奏重建包含网关会话隔离修复的 `main/` 离线包（linux-x64、macos-arm64 与 extras），并用现有交付组装流程刷新交付目录中的脚本/WebUI/文档与校验和；在交付说明/测试验收指南补会话隔离的验收步骤（两个 user_id 同一网关互不可见、删除清理、无 user_id WebUI 正常）。本票是 hold：owner 2026-12-22 决定本期只合代码与文档，交付重出单列一张票、按发布节奏另行执行，不进入本 feature 的 ready 队列。owner 已于 2026-12-23 批准发布并解除 hold；发布基线为当前 `sync/v0.4.2` head（已含本轮合入的网关会话隔离修复与 install-model-config 06/07 的模型配置改动），产物版本号与最终 sha 记在交接里。

**Blocked by:** 04 — fork 集成文档更新与网关侧跨用户 e2e 回归（按发布节奏执行）

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build.sh`、`packaging/build-bundle.sh`、`packaging/build-delivery.sh`、`packaging/docs/`

**测试 seam:** 交付目录构建与校验和检查（`packaging/build-delivery.sh` 快照/校验）、安装后网关会话隔离冒烟验收

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-delivery-repack

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 重建后的 `main/` 离线包（linux-x64、macos-arm64、extras）包含网关会话隔离修复，安装后已启动网关具备 `/api/sessions?user_id=` 过滤、`new_chat.user_id` 关联、删除清理、fork 继承与启动 GC。
- [ ] 交付目录经 `build-delivery.sh` 刷新脚本/WebUI/文档，顶层与 `main/`/`voice/` 的 `SHA256SUMS` 校验全部通过；`main/` 离线包为新构建产物。
- [ ] 交付说明/测试验收指南包含会话隔离验收步骤：两个不同 user_id 连同一网关互不可见、删除后映射清理、不带 user_id 的 WebUI 仍正常、旧映射文件迁移提示。
- [ ] 交付包冒烟：安装后启动网关，用两个 user_id 各建会话并验证列表隔离；记录版本号与新校验和。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 网关与扩展代码修改（已在 01–04 与本 feature 扩展票完成）。
- 新的大版本发布流程或升级脚本改造。

## 风险

- 离线包构建耗时且产物体积大；`build-delivery.sh` 默认保留既有 `main/`，必须先重建 `main/` 再组装，否则交付包仍带旧网关代码。
- 本票的 hold 已于 2026-12-23 由 owner 解除（批准发布）；产物构建与推送按本票发布节奏执行，仍不得在未获发布指令时自行领取。
