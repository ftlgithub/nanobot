# 12: 修复 build-delivery --check 在中文 locale 下校验计数为 0（P3）

**What to build:** 修 `build-delivery.sh --check` 的校验计数：现在 `verify_manifest()` 用 `grep ': OK$'` 统计 `sha256sum -c` 的输出，中文 locale 下成功行是「成功」而不是 `: OK`，于是日志显示「0 个文件按顶层 SHA256SUMS 校验」（退出码仍 0），误导操作员以为没有校验。修好后任意 locale 下报告的已校验文件数都应等于 `SHA256SUMS` 的实际条目数；校验失败仍必须 fail-closed。同时补一条不依赖本机是否安装中文 locale 的可重复测试。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/12-delivery-check-locale-count

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/13

- [ ] `LANG=zh_CN.UTF-8` / `LC_ALL=zh_CN.UTF-8` 等非 C locale 下执行 `--check`，顶层、`main/`、`voice/` 三处报告的已校验文件数分别等于各自 `SHA256SUMS` 的条目数，不再出现 0。
- [ ] `LC_ALL=C` 下计数与现在一致（基线不回归）。
- [ ] 校验失败语义不变：任一文件被篡改或缺失时 `--check` 非 0 并以失败退出，失败行照常打印。
- [ ] 新增用例可重复且不依赖本机已装中文 locale：用桩 `sha256sum` / `shasum` 产生本地化成功输出（或以可注入的环境/locale 覆盖）断言计数，同时保留 C locale 用例。
- [ ] 不改交付清单内容、产物、必需文件判定与 `--check` 之外的构建行为；不新增依赖。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 改 `SHA256SUMS` 的生成方式或校验算法。
- 交付目录内容与打包流程的其它调整（09 已收口）。

## 风险

- 若只是把计数改成「匹配多种本地化成功文本」，将来其它 locale（如 `de_DE`）仍会退化为 0；优先选择让校验输出本身与 locale 无关（如 `LC_ALL=C` 下执行），计数逻辑才稳定。

## Review Digest
- 改动面：`packaging/build-delivery.sh`（verify_manifest 两处校验强制 `LC_ALL=C`；check_delivery 报告顶层/main/voice 三处计数）、`packaging/tests/delivery.test.sh`（+84/−3，桩 hash 工具跨 locale 计数与 fail-closed 用例），2 文件 +90/−9
- 风险点：非 C locale 下成功文本为「成功」而非 `: OK` 导致计数退化为 0；其它 locale 未来再退化；篡改校验须 fail-closed
- 建议先测：桩 `zh_CN.UTF-8`/`de_DE.UTF-8` × `sha256sum`/`shasum` 跑 `--check`，核对顶层 35 / main 3 / voice 3 等于各自 SHA256SUMS 条目数；篡改任一文件须非 0 并打印失败行；`LC_ALL=C` 基线不回归
- 已知未覆盖：无 P0/P1/P2；桩的「本地化成功文本」分支在修复后不可达（hash 命令被强制 C），测试实际钉住「外层 locale 不影响计数」，反证 ① 已证明该机制承重
- 验证：隔离 worktree @ `05f5dfb46` delivery 19/0、install-stack 219/0；反证 ×2 承重（去两处 `LC_ALL=C` → non-C 计数恰 1 红 18/19；报告退回仅顶层计数 → C/non-C 恰 2 红 17/19，均恢复复绿）；实测 OK 行 `35 个 / main/ 3 / voice/ 3`；review `6434342434` COMMENTED、0 inline
- QA 建议：full（验收 5 条 > T0 的 1–2 条；校验计数与 fail-closed 属信任面，需按矩阵复核）

## 交接

- 阶段：review → qa
- 结论：review APPROVE（建议），无 Blocker；PR #13 head `05f5dfb46`（base `sync/v0.4.2`），review `6434342434` COMMENTED、0 inline，review-gate 0 unresolved pass
- 改动面：2 文件 +90/−9，全在票面模块 `packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`；PR diff 无票面文件、无 scope creep、无新依赖；2 commits（test-first + fix）
- 验证：隔离 worktree `bash packaging/tests/delivery.test.sh` PASS=19 FAIL=0、`bash packaging/tests/install-stack.test.sh` PASS=219 FAIL=0（与 worker 回报一致）；反证 ×2 均承重且恢复复绿；桩 locale 输出与篡改 fail-closed 逐条核对
- 线程：PR #13 reviews 1 COMMENTED / comments 0 / unresolved threads 0 / CI checks 0（head 复测留 merge-butler）
- 风险：无 P0/P1/P2；唯一小问题为桩本地化分支不可达（不阻塞，见 Review Digest）；无新增依赖，项目级 pytest 环境未装按打包测试约定跑两套全量
- 链接：https://github.com/ftlgithub/nanobot/pull/13
- QA: full

## Worker Report

status: succeeded — 修复 build-delivery.sh --check 校验计数在非 C locale 下退化为 0；verify_manifest() 改在 LC_ALL=C 下执行校验，并在成功日志同时报告顶层/main/voice 三处计数
branch: feat/12-delivery-check-locale-count @ 05f5dfb46（origin push；base sync/v0.4.2）
mr: https://github.com/ftlgithub/nanobot/pull/13
tests: bash packaging/tests/delivery.test.sh PASS=19 FAIL=0（连续 3 次）；bash packaging/tests/install-stack.test.sh PASS=219 FAIL=0；手工嵌套清单篡改 main/ 与 voice/ 均 rc=1 并打印失败行
acceptance: [x] 非 C locale（stub 下 LC_ALL=zh_CN.UTF-8、LANG=zh_CN.UTF-8、LC_ALL=de_DE.UTF-8）顶层 35/main 3/voice 3 均等于各自 SHA256SUMS 条目数；[x] LC_ALL=C 基线计数 35/3/3 不变；[x] 篡改/缺失仍非 0 退出并打印失败行（含本地化桩下 fail-closed 断言）；[x] 新增用例用桩 sha256sum/shasum 产生本地化成功输出，不依赖本机 locale，同时保留 C locale 用例；[x] 未改清单内容/产物/必需文件判定及 --check 之外行为，无新依赖
risks: 仅 packaging 模块修复；项目级 pytest 环境未安装，按既有打包测试约定跑了 delivery 与 install-stack 两套全量；无新增依赖
questions: 无
poteto: poteto-mode, playbooks/bug-fix, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: n/a（票面 Design: n/a）
