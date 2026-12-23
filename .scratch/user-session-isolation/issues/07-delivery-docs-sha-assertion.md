# 07: 交付测试补「docs 表内主包 sha == main/SHA256SUMS」断言（发布后跟进）

**What to build:** `packaging/tests/delivery.test.sh` 现在只比对「交付目录里的 docs 与源 docs 一致」，没有把《测试交付说明》表格里写的三个主包 sha256 钉到 `main/SHA256SUMS` 的实际值上；而 `packaging/build-delivery.sh` 是把 docs 原样拷进交付目录的，所以 docs 里写错 sha 时该断言仍然全绿。06 收口时就出现过这种情况：docs 表内主包两行写成 12-08/12-20 的旧构建（`98e8d4e1…`/`f8f5d41e…`），`delivery.test.sh` 36/0 通过，靠人工复盘才发现。修法：在 `delivery.test.sh` 里解析《测试交付说明》表格的三个 sha256 与 `main/SHA256SUMS` 的值集合，断言两者相等（不依赖顺序）。

**Blocked by:** None

**Surface:** backend

**Design:** n/a

**模块:** `packaging/tests/delivery.test.sh`、`packaging/docs/测试交付说明.md`（表格解析约定）

**测试 seam:** `bash packaging/tests/delivery.test.sh`；反证——把 docs 表里 `ac6af7ca…` 换成 stale `98e8d4e1…` 必须变红（当前 36/0 仍绿），还原复绿。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-delivery-docs-sha-assertion

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/29（head `2ddb44e30`，base `sync/v0.4.2`）；内网同源 `cloud-ops/aiinfra/nanobot/projects/nanobot!3`

- [x] `delivery.test.sh` 解析 docs 表内三个主包 sha256（linux/macos/extras），与 `main/SHA256SUMS` 的值集合做相等断言，任一缺行/多行/不匹配即 FAIL。
- [x] 反证可红：把 docs 里 linux 主包 sha 改成 stale `98e8d4e1…`，`delivery.test.sh` 必须 FAIL（并在报告里记下红/绿两轮结果）。
- [x] 现有 36 条断言仍全绿（`bash packaging/tests/delivery.test.sh` PASS≥36 FAIL=0），不新增外部依赖。

**背景：** review-butler 在 06 复审（REST review `6472270345` @ `94fac7427`）提的第 1 条不阻塞建议；发布节奏内不在发布分支改测试（会再动 head 触发复审/QA），故单列本票在发布之后处理。相关票：`06-extras-installed-json-version.md`（其 Outcome 记了 Kylin 交付替换与本次缺口）。

## 交接

- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/29（head `2ddb44e30`，base `sync/v0.4.2 @ 092f9feea`，即 merge-base；当前 origin tip `e0d5324e7`）；分支 `feat/07-delivery-docs-sha-assertion`
- QA 结论：**PASS_WITH_RISK (full) 3/3**，3 文件 +69/−0；`delivery.test.sh` head 39/0、合并树 39/0，`extras-installer` 7/0，`install-stack` 344/0；PR REST open/mergeable/clean，merge-tree 与真实合并均无冲突
- 真值链已独立核：真实交付包 `shasum -c main/SHA256SUMS` 3/3 OK → fixture 与交付 `main/SHA256SUMS` 逐字节同 → docs 表与两者一致（pin 的不是错值）
- 遗留风险（P3，不阻塞）：①「docs + fixture 同改错值仍绿」确认存在，且票面所称 `build-delivery.sh --check` 兜底**实测不成立**（哑包交付目录 docs 表与 `main/SHA256SUMS` 不一致时 `--check` 仍 rc=0，`check_delivery()` 从不解析 docs 表），真实兜底只有「重出主包先刷 fixture」的人工工序；② fixture 必须是裸 3 行（末尾空行/`#` 注释头即红，刷新说明在脚本头注释里而非 fixture 文件头）；③「多行」判定偏宽，未来表格行提到包名会误红
- 证据：`~/.orca/bots/qa-butler/evidence/qa-nb-usi07/`（`SUMMARY.md` / `cp-summary.txt` + `cp-*.log` 13 组 / `delivery-head.log` / `delivery-base*.log` / `install-stack-head.log` / `extras-installer-head.log` / `delivered-main-sums-check.log` / `pr29.json` / `budget.log`）

## QA Evidence

- run 1797998357 · head `2ddb44e30` · 2026-12-23 12:08（full，预算 3600s，elapsed 450s）
- **结论：** PASS_WITH_RISK
- **范围：** full（隔离 worktree `/Users/ftl/.qa-nanobot-usi07-2ddb44e30`；基线 `092f9feea`；真实合并 `09234d4b5` / tree `0505c2ca1`）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 解析 docs 表三主包 sha256 与 `main/SHA256SUMS` 值集合相等断言，缺行/多行/不匹配即 FAIL | ✅ | 值不匹配 38/1、缺行 37/2、重复行 37/2、fixture 漂移 37/2、fixture 缺行 38/1、fixture 多列 38/1（`cp-{A,B,B2,D,E,F}.log`） |
| 2 | 反证可红：docs linux sha → stale `98e8d4e1…` 必须 FAIL（红/绿两轮） | ✅ | 真实断言路径端到端 38/1（唯一红 = pin 断言）；基线同一突变仍 36/0 绿 = 缺口复现（`cp-A.log` `delivery-base-stale.log`） |
| 3 | 现有 36 条仍全绿（PASS≥36 FAIL=0）、不新增外部依赖 | ✅ | 39/0（head 与合并树各一次）、`extras-installer` 7/0、`install-stack` 344/0；新增命令仅 `sort`（POSIX，仓库内既有） |

- 补充反证：docs 两行互换顺序 → 39/0（满足「不依赖顺序」）；docs sha 改大写 → 37/2（方向正确）；sha/包名去反引号 → 39/0（解析宽容）
- 每次突变后 `git status --porcelain` 为空，收尾 baseline 复跑 39/0（非顺序依赖 / 非 flaky）
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-nb-usi07/`（`SUMMARY.md` 为全文，`cp-summary.txt` 为反证总表）

**遗留风险：** 无 P0/P1/P2。P3×4：①docs+fixture 同改错值仍绿（票面的 `build-delivery.sh --check` 兜底实测不成立）；②fixture 需保持裸 3 行，末尾空行或 `#` 注释头即红，刷新约定只在脚本头注释；③「多行」判定以 `|` 行含包名为准，未来新增含包名的表格会误红；④仓库无 CI，可合并性用 merge-tree + 真实合并替代。

## Review Digest
- 改动面：`packaging/tests/delivery.test.sh`（+64，`docs_main_rows`/`manifest_rows`/`docs_pin_main_manifest` + 3 断言）、`packaging/docs/测试交付说明.md`（+2）、新增 `packaging/tests/fixtures/delivery-main-SHA256SUMS`（+3）；单 commit `2ddb44e30`，3 文件 +69/−0
- 风险点：fixture 与 docs 表为已交付产物标识，重出主包须同步刷新；无 CI checks
- 建议先测：docs linux 主包 sha 换成 stale `98e8d4e1…` → 第 38/39 条应 FAIL（独立复现 38/1，还原 39/0）
- 已知未覆盖：docs 与 fixture 同时改成同一错值时本测试不可见，靠 `build-delivery.sh --check` 实算兜底
- QA 建议：full（无 CI checks、涉及发布 docs sha 与 fixture 运维约定）

## Worker Report

```
tests: bash packaging/tests/delivery.test.sh PASS=39 FAIL=0；install-stack.test.sh PASS=344 FAIL=0；extras-installer.test.sh PASS=7 FAIL=0
tdd: seam=bash packaging/tests/delivery.test.sh（黑盒构建到临时目录，哑包 + docs 表解析断言）；先失败点=（a）新断言未加时把 docs 表 linux 主包 sha 由 ac6af7ca… 改成 98e8d4e1…，基线 36/0 仍全绿（缺陷复现）；（b）断言加上后同一改动 → PASS=38 FAIL=1，唯一红项 FAIL main test note sha256 values pin to main/SHA256SUMS；修复后通过=还原 docs → PASS=39 FAIL=0，反证固化为 stale linux main package sha256 in the test note is rejected
design-delta: n/a（票面 Design: n/a）；模块内落点：packaging/tests/delivery.test.sh（解析+3 条断言）、packaging/docs/测试交付说明.md（解析约定一句）、新增 fixture packaging/tests/fixtures/delivery-main-SHA256SUMS；未越模块、未改验收标准、未新增依赖、未动 build-delivery.sh 职责
```

## Outcome

MR !29 merged by merge-butler at 3804c8c; tests: bash packaging/tests/install-stack.test.sh PASS
