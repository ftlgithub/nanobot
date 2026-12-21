# 12: 修复 build-delivery --check 在中文 locale 下校验计数为 0（P3）

**What to build:** 修 `build-delivery.sh --check` 的校验计数：现在 `verify_manifest()` 用 `grep ': OK$'` 统计 `sha256sum -c` 的输出，中文 locale 下成功行是「成功」而不是 `: OK`，于是日志显示「0 个文件按顶层 SHA256SUMS 校验」（退出码仍 0），误导操作员以为没有校验。修好后任意 locale 下报告的已校验文件数都应等于 `SHA256SUMS` 的实际条目数；校验失败仍必须 fail-closed。同时补一条不依赖本机是否安装中文 locale 的可重复测试。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/12-delivery-check-locale-count

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/13

- [x] `LANG=zh_CN.UTF-8` / `LC_ALL=zh_CN.UTF-8` 等非 C locale 下执行 `--check`，顶层、`main/`、`voice/` 三处报告的已校验文件数分别等于各自 `SHA256SUMS` 的条目数，不再出现 0。
- [x] `LC_ALL=C` 下计数与现在一致（基线不回归）。
- [x] 校验失败语义不变：任一文件被篡改或缺失时 `--check` 非 0 并以失败退出，失败行照常打印。
- [x] 新增用例可重复且不依赖本机已装中文 locale：用桩 `sha256sum` / `shasum` 产生本地化成功输出（或以可注入的环境/locale 覆盖）断言计数，同时保留 C locale 用例。
- [x] 不改交付清单内容、产物、必需文件判定与 `--check` 之外的构建行为；不新增依赖。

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

- 阶段：merge → done
- 结论：QA PASS_WITH_RISK（full，5/5）；PR #13 head `05f5dfb46`，Kylin 真实 zh_CN locale 下顶层 35 / main 3 / voice 3 计数与清单条目相等，C locale 基线一致，篡改/缺失 fail-closed
- 独立复测：见下方 `## QA Evidence`；证据目录 `~/.orca/bots/qa-butler/evidence/qa-iw12-05f5dfb46/`
- 线程/门禁：PR #13 OPEN / MERGEABLE / CLEAN，reviews 1 COMMENTED、inline 0、comments 0、checks 0；与 `origin/sync/v0.4.2 c616154e3` merge-tree 无冲突
- 遗留风险：桩本地化成功文本分支修复后不可达（测试钉住外层 locale 独立性）；de_DE 仅 stub 覆盖（Kylin 无 de_DE locale）；无 CI checks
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

## QA Evidence

- run 1797822609 · head `05f5dfb46` · 2026-12-21 11:20 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #13 2 文件 +90/−9：`packaging/build-delivery.sh` 6 行替换 + `packaging/tests/delivery.test.sh` +84/−3；`qa-tier.sh suggest` T1 `review_suggest_not_smoke(full)` → 交接 `QA: full` 只升不降取 full，3600s 预算）
- MR：https://github.com/ftlgithub/nanobot/pull/13 `OPEN` / `MERGEABLE` / `CLEAN`，head `05f5dfb46` 与 REST / ls-remote 一致；reviews 1 COMMENTED、inline 0、comments 0、checks 0；与 `origin/sync/v0.4.2 c616154e3` merge-tree 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 非 C locale 下 `--check` 顶层/main/voice 三处计数等于各自 SHA256SUMS 条目数，不出现 0 | ✅ | Kylin 真实 zh_CN.utf8（GNU coreutils 原始 `sha256sum -c` 输出「成功」，`: OK$` 行数 0；base 脚本复现「0 个文件」）；head `LC_ALL=zh_CN.UTF-8` 与 `LANG=zh_CN.UTF-8` 均输出 `35 个文件按顶层 SHA256SUMS 校验；main/ 3 个，voice/ 3 个按各自 SHA256SUMS 校验`，rc0，与 fixture 三级清单行数 35/3/3 相等；stub 覆盖 de_DE 等非 C locale（`kylin-real-locale-check.log`/`kylin-tamper-missing.log`/`delivery-test-*.log`） |
| 2 | `LC_ALL=C` 下计数与基线一致（不回归） | ✅ | Kylin `LC_ALL=C` head 输出 35/3/3 等于清单条目；base 脚本 C 输出 35；base/head 构建的交付树与三级 SHA256SUMS `diff -r` 逐字节一致（`kylin-real-locale-check.log`/本地 fixture 对比） |
| 3 | 篡改/缺失 fail-closed：`--check` 非 0、失败行照常打印 | ✅ | zh_CN 下顶层 `install-stack.sh` 篡改 → rc1 打印 `./install-stack.sh: FAILED` + `SHA256SUMS 校验失败`；顶层清单同步更新后嵌套 `main/nanobot-extras...tar.gz` 篡改 → rc1 打印嵌套 `FAILED` + `SHA256SUMS 校验失败：.../main`；缺 `voice/dct-nanobot.zip` → rc1「缺少包文件」；缺 `webui/app/app.js` → rc1「缺少必需文件」（`kylin-tamper-missing.log`/`kylin-nested-tamper.log`） |
| 4 | 新增用例可重复且不依赖本机中文 locale（桩哈希工具本地化输出 + 保留 C 用例） | ✅ | `delivery.test.sh` 连续 2 次 19/0；用例用 `hash-stub` 按调用 locale 输出 `成功/失败`，`env -u LC_ALL -u LC_MESSAGES -u LANG` 驱动 sha256sum/shasum × zh_CN/de_DE，并保留 C locale 断言；反证：去掉两处 `LC_ALL=C` → 18/1（恰 non-C 计数红）；报告退回仅顶层计数 → 17/2（C 与 non-C 均红）；还原 19/0（`qa12-cp1-remove-lc.log`/`qa12-cp2-top-only.log`） |
| 5 | 不改清单内容/产物/必需文件判定/`--check` 之外构建行为；不新增依赖 | ✅ | diff 仅 `verify_manifest` 两处 `LC_ALL=C` 与 `check_delivery` 报告三处计数（`verify_manifest` 仅被 `check_delivery` 调用）；独立合成 fixture base vs head 构建产物/清单逐字节一致；`bash -n` 通过；`install-stack.test.sh` 219/0；无新增依赖 |

### 遗留风险
- 小问题（Review 已记）：修复后 hash 命令被强制 `LC_ALL=C`，测试桩的「本地化成功文本」分支不再可达；测试实际钉住「外层 locale 不影响计数」。
- Kylin 无 de_DE 实装 locale，de_DE 仅通过 stub 用例验证（与 zh_CN 同一机制；zh_CN 已真机实 locale 验证）；无 CI checks（0）。
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-iw12-05f5dfb46/`（`SUMMARY.md`、`delivery-test-1/2.log`、`install-stack-test.log`、`kylin-real-locale-check.log`、`kylin-tamper-missing.log`、`kylin-nested-tamper.log`、`qa12-cp1-remove-lc.log`、`qa12-cp2-top-only.log`、`qa12-pr13.diff`、`pr13.json`）；隔离 worktree `/Users/ftl/.qa-nanobot-iw12-05f5dfb46` @ `05f5dfb46`

## Outcome

MR !13 merged at e1cb3394 by merge-butler; tests (clean worktrees at head 05f5dfb46 and merge e1cb3394): delivery.test.sh PASS=19 FAIL=0, bash -n OK, install-stack.test.sh PASS=219 FAIL=0 at head / PASS=221 FAIL=0 at merge. No registered test command; acceptance re-run from ticket Worker Report.
