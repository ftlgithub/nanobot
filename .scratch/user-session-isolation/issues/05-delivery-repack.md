# 05: 交付包重出（含网关修复的 main 离线包重建与交付目录刷新）

**What to build:** 按发布节奏重建包含网关会话隔离修复的 `main/` 离线包（linux-x64、macos-arm64 与 extras），并用现有交付组装流程刷新交付目录中的脚本/WebUI/文档与校验和；在交付说明/测试验收指南补会话隔离的验收步骤（两个 user_id 同一网关互不可见、删除清理、无 user_id WebUI 正常）。本票是 hold：owner 2026-12-22 决定本期只合代码与文档，交付重出单列一张票、按发布节奏另行执行，不进入本 feature 的 ready 队列。owner 已于 2026-12-23 批准发布并解除 hold；发布基线为当前 `sync/v0.4.2` head（已含本轮合入的网关会话隔离修复与 install-model-config 06/07 的模型配置改动），产物版本号与最终 sha 记在交接里。

**Blocked by:** 04 — fork 集成文档更新与网关侧跨用户 e2e 回归（按发布节奏执行）

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build.sh`、`packaging/build-bundle.sh`、`packaging/build-delivery.sh`、`packaging/docs/`

**测试 seam:** 交付目录构建与校验和检查（`packaging/build-delivery.sh` 快照/校验）、安装后网关会话隔离冒烟验收

**Worktree:** /Users/ftl/orca/workspaces/nanobot/05-delivery-repack

> 🟢
**Status:** done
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
- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/27（head `4324ba645`，base `sync/v0.4.2`）；OPEN / MERGEABLE / CLEAN，review `6471481883` COMMENTED（APPROVE 建议），review threads 0，改动 4 文件（`packaging/docs/交付说明.md`、`packaging/docs/测试交付说明.md`、`packaging/docs/测试验收指南.zh-CN.md`、`packaging/tests/delivery.test.sh`），无 CI
- 产物（gitignored，未进 MR）：`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（8.3G；`main/` linux-x64 `ac6af7ca…`、macos-arm64 `11caa234…`、extras `07369978…`；三级 `SHA256SUMS` 34/3/3 全通）；外层整包 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（8,858,758,744 bytes，sha256 `ddef62b633ee4e4d597e73b742100768ed23a79d3d68074b32a7cdca8c128ece`，44 entries）——owner 2026-12-23 定「打外层 tar.gz 并保留目录」（item 129）。原 worker worktree 随 done 清理已删除，产物以 QA 构建区副本为准（sha 与 worker 报告一致）
- QA 结论：**PASS_WITH_RISK (full) 4/4** → ready-to-merge；证据 `evidence/qa-usi05-4324ba645/`
- 冒烟：交付目录 `install-stack.sh --yes --components main` 真装 4/4（19191/18766）→ 装后 `nanobot v0.4.2`；独立探针在交付包跑出的真实网关上 **28/28**（双 user_id 隔离/fork 继承/删除清映射/无 user_id 全量/临时会话/启动 GC/旧映射一次性导入）；两主包内 wheel 与基线源码逐字节相同（含 5 个 `fork-user-session-*` 钩子、18 个 FORK-HOOK）
- 遗留风险：外层整包 tar.gz 未生成但《测试验收指南》§1 已按已有交付物写（P3）；旧映射文档写死 `~/.nanobot/workspace/…` 而实现随 `--home`（P3）；`install-stack` 默认把 WS 绑 LAN IP（localhost 连不上、bootstrap 403），按指南 `127.0.0.1:8765` 步骤走单包安装路径（P3）；`installed.json` 0.1.1/0.1.2 模块外遗留；无 CI
- QA: full（已执行）

## Worker Report

tests: `bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0；`bash packaging/tests/delivery.test.sh` PASS=36 FAIL=0；`packaging/build-delivery.sh --check` OK（顶层 34、main/ 3、voice/ 3）
tdd: `packaging/tests/delivery.test.sh` 新增 3 条文档断言，先红 PASS=33 FAIL=3（缺会话隔离步骤/旧映射迁移/交付说明摘要），补 docs 后绿 PASS=36 FAIL=0；安装后冒烟走已装 macOS 包：`/health` 200、双 `user_id` `new_chat` 写映射、`session.delete` 清映射，另有 17 项进程内检查（列表隔离/无 user_id 全量/临时会话/fork 继承/启动 GC）全过
design-delta: n/a

## QA Evidence

- run `1797988253` · head `4324ba645` · 2026-12-23 09:20
- **结论：** PASS_WITH_RISK
- **范围：** full（`qa-tier.sh suggest` T1 / reasons: review_suggest=full、非测试 36 行>30、3 文件>2、ci_unknown；交接 `QA: full` 只升不降；预算 3600s，elapsed 567s，未超）
- 环境：macOS arm64；独立 worktree `/Users/ftl/.qa-nanobot-usi05-4324ba645` @ `4324ba645`；交付目录 `/Users/ftl/orca/workspaces/nanobot/05-delivery-repack/packaging/build/nanobot-delivery-v0.4.2`

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 重建 main/ 包（linux-x64、macos-arm64、extras）含网关会话隔离修复 | ✅ | 两包内 `nanobot_ai-0.4.2` wheel 与基线 `189ef766f` 源码逐字节相同（`diff -rq` 仅差 `_build_commit.txt`、`*/tests`、`web/dist`）；5 个 `fork-user-session-*` 钩子 + 18 个 FORK-HOOK；`_build_commit.txt`=`fa4dfb0ae`（基线祖先，`nanobot/` 树零差异）→ `wheels/`、`sha256sums-verify.log` |
| 2 | 交付目录经 build-delivery.sh 刷新脚本/WebUI/文档，三级 SHA256SUMS 全过，main/ 为新构建产物 | ✅ | 33 个刷新文件与 head 逐字节相同（5 内部文档为脚本白名单排除）；`--check` OK 34/3/3；清单自行重算 40 项零不匹配；交付 main/ sha == 今日新构建输出；BUILD-INFO `built: 2026-12-23T00:51:49Z` → `delivery-vs-head.log`、`build-delivery-check.log`、`sha256sums-verify.log` |
| 3 | 交付说明/测试验收指南含会话隔离验收步骤（双 user_id 互不可见、删除清映射、无 user_id 正常、旧映射迁移） | ✅ | 三份文档逐条命中；`delivery.test.sh` head 36/0；反证 docs 回退 base 33/3（恰 3 条新断言红）→ `delivery-test-head.log`、`delivery-test-cp-docs-base.log` |
| 4 | 交付包冒烟：安装后启动网关、双 user_id 建会话验隔离、记录版本与新校验和 | ✅ | 交付目录 `install-stack.sh --yes --components main` 真装 4/4；装后 `nanobot v0.4.2`；独立探针在交付包装出的真实网关 28/28（A1–A6 隔离/归属、B1–B2 fork 继承、C1–C4 删除清映射、D1–D2 临时会话、E1–E3 启动 GC、H1–H3 旧映射）；文档记录的 version/sha 与实测一致 → `install-stack-run.log`、`probe-delivery-install.log`、`probe-head.log` |

- 反证：CP-A 包内去 `filter_sessions` → 25/28（恰 A1/A2/B2 红）；CP-B 去 delete `dissociate` + 关 legacy 导入 → 26/28（恰 C2/H1 红）
- 回归：`delivery.test.sh` 36/0、`install-stack.test.sh` 344/0、`build-delivery.sh --check` OK
- **遗留风险：** ①外层整包 `nanobot-delivery-v0.4.2.tar.gz` 未生成，但《测试验收指南》§1 已按已有交付物写（含 `.sha256` 校验命令），按指南操作会先撞文件不存在（P3，票面不要求，去向待 owner）；②指南/交付说明写旧映射固定 `~/.nanobot/workspace/…`，实现用 `get_home_path()`，`--home` 实例按字面路径找不到旧文件（P3，usi04 已记）；③`install-stack` 默认把 WS 绑 LAN IP（`127.0.0.1:8766` 拒连、LAN bootstrap 403），指南的 `127.0.0.1:8765` 步骤只对单包手动安装成立（P3，既有安装器默认）；④`extras/installer.py` 的 `installed.json` 0.1.1/0.1.2 版本错配（模块外）；⑤仓库无 CI，mergeable 以 REST `clean` + 改动面复核替代；⑥Linux x64 包仅做内容/校验核对，未真机安装
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-usi05-4324ba645/`（SUMMARY.md、probe_usi05.py、probe-*.log、cp/、wheels/、verify-sums.sh）

## Outcome

MR !27 merged by merge-butler at 62569bc; tests: bash packaging/tests/install-stack.test.sh PASS
