# 05: 交付包重出（含网关修复的 main 离线包重建与交付目录刷新）

**What to build:** 按发布节奏重建包含网关会话隔离修复的 `main/` 离线包（linux-x64、macos-arm64 与 extras），并用现有交付组装流程刷新交付目录中的脚本/WebUI/文档与校验和；在交付说明/测试验收指南补会话隔离的验收步骤（两个 user_id 同一网关互不可见、删除清理、无 user_id WebUI 正常）。本票是 hold：owner 2026-12-22 决定本期只合代码与文档，交付重出单列一张票、按发布节奏另行执行，不进入本 feature 的 ready 队列。owner 已于 2026-12-23 批准发布并解除 hold；发布基线为当前 `sync/v0.4.2` head（已含本轮合入的网关会话隔离修复与 install-model-config 06/07 的模型配置改动），产物版本号与最终 sha 记在交接里。

**Blocked by:** 04 — fork 集成文档更新与网关侧跨用户 e2e 回归（按发布节奏执行）

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build.sh`、`packaging/build-bundle.sh`、`packaging/build-delivery.sh`、`packaging/docs/`

**测试 seam:** 交付目录构建与校验和检查（`packaging/build-delivery.sh` 快照/校验）、安装后网关会话隔离冒烟验收

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-delivery-repack

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/27

- [x] 重建后的 `main/` 离线包（linux-x64、macos-arm64、extras）包含网关会话隔离修复，安装后已启动网关具备 `/api/sessions?user_id=` 过滤、`new_chat.user_id` 关联、删除清理、fork 继承与启动 GC。
- [x] 交付目录经 `build-delivery.sh` 刷新脚本/WebUI/文档，顶层与 `main/`/`voice/` 的 `SHA256SUMS` 校验全部通过；`main/` 离线包为新构建产物。
- [x] 交付说明/测试验收指南包含会话隔离验收步骤：两个不同 user_id 连同一网关互不可见、删除后映射清理、不带 user_id 的 WebUI 仍正常、旧映射文件迁移提示。
- [x] 交付包冒烟：安装后启动网关，用两个 user_id 各建会话并验证列表隔离；记录版本号与新校验和。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 网关与扩展代码修改（已在 01–04 与本 feature 扩展票完成）。
- 新的大版本发布流程或升级脚本改造。

## 风险

- 离线包构建耗时且产物体积大；`build-delivery.sh` 默认保留既有 `main/`，必须先重建 `main/` 再组装，否则交付包仍带旧网关代码。
- 本票的 hold 已于 2026-12-23 由 owner 解除（批准发布）；产物构建与推送按本票发布节奏执行，仍不得在未获发布指令时自行领取。

## Review Digest
- 改动面：3 份 `packaging/docs/` + `packaging/tests/delivery.test.sh`（4 文件 +36 −6）；产物 gitignored 留在 worktree
- 风险点：重建包 wheel 集合一致性、旧映射迁移路径措辞、交付目录去向待 owner
- 建议先测：交付目录 `--check` 与三级 SHA256SUMS、装后真实网关双 `user_id` 隔离/删除清理/无 `user_id` 全量/旧映射导入
- 已知未覆盖：外层整包 tar.gz 未生成（票面不要求）；`installed.json` 0.1.2 vs 资产 0.1.1 为模块外遗留
- 评审结论：APPROVE（建议），PR #27 review `6471481883` COMMENTED @ `4324ba645`，0 未解决线程
- 复测与反证：隔离 worktree delivery 36/0、install-stack 344/0、`build-delivery.sh --check` OK；docs 回退 base 恰 3 条新断言红（33/3）
- QA 建议：full

## 交接
- 阶段：review → qa
- MR：https://github.com/ftlgithub/nanobot/pull/27（head `4324ba645`，base `sync/v0.4.2`）；OPEN / MERGEABLE / CLEAN，review `6471481883` COMMENTED（APPROVE 建议），review threads 0，改动 4 文件（`packaging/docs/交付说明.md`、`packaging/docs/测试交付说明.md`、`packaging/docs/测试验收指南.zh-CN.md`、`packaging/tests/delivery.test.sh`），无 CI
- 产物（gitignored，未进 MR，留在 worktree）：`/Users/ftl/orca/workspaces/nanobot/05-delivery-repack/packaging/build/nanobot-delivery-v0.4.2`（8.3G）；`main/` linux-x64 213MB `ac6af7ca…`、macos-arm64 101MB `11caa234…`、extras 6.0MB `07369978…`；评审实测 `SHA256SUMS` 顶层 34 项、`main/` 3 项、`voice/` 3 项全 OK，`build-delivery.sh --check` OK。交付去向（QA 构建区/外层 tar.gz）待 owner 给目标路径
- 冒烟证据：两主包内 `nanobot_ai-0.4.2` wheel 均含 5 处 `FORK-HOOK: fork-user-session-*`（list-filter/new-chat/delete/fork-inherit/startup-gc）；装后真实 macOS 网关 `nanobot v0.4.2` 双 `user_id` 建会话、列表隔离、删除清理、无 `user_id` 全量均通过
- 遗留风险：本机内部资产源 `cli-anything-asset-historical-data` 为 0.1.1，而 `packaging/extras/installer.py` 的 `installed.json` 元数据仍写 0.1.2（按 wheel glob 安装、功能不受影响，但 `pip show` 与元数据版本不一致；该文件在本票模块外，未改）
- 证据：worker 回报 + 评审独立 worktree 复测（install-stack 344/0、delivery 36/0、`build-delivery.sh --check` OK、反证 docs 回退恰 3 红）
- QA: full

## Worker Report

tests: `bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0；`bash packaging/tests/delivery.test.sh` PASS=36 FAIL=0；`packaging/build-delivery.sh --check` OK（顶层 34、main/ 3、voice/ 3）
tdd: `packaging/tests/delivery.test.sh` 新增 3 条文档断言，先红 PASS=33 FAIL=3（缺会话隔离步骤/旧映射迁移/交付说明摘要），补 docs 后绿 PASS=36 FAIL=0；安装后冒烟走已装 macOS 包：`/health` 200、双 `user_id` `new_chat` 写映射、`session.delete` 清映射，另有 17 项进程内检查（列表隔离/无 user_id 全量/临时会话/fork 继承/启动 GC）全过
design-delta: n/a
