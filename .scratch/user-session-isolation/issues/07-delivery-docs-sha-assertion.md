# 07: 交付测试补「docs 表内主包 sha == main/SHA256SUMS」断言（发布后跟进）

**What to build:** `packaging/tests/delivery.test.sh` 现在只比对「交付目录里的 docs 与源 docs 一致」，没有把《测试交付说明》表格里写的三个主包 sha256 钉到 `main/SHA256SUMS` 的实际值上；而 `packaging/build-delivery.sh` 是把 docs 原样拷进交付目录的，所以 docs 里写错 sha 时该断言仍然全绿。06 收口时就出现过这种情况：docs 表内主包两行写成 12-08/12-20 的旧构建（`98e8d4e1…`/`f8f5d41e…`），`delivery.test.sh` 36/0 通过，靠人工复盘才发现。修法：在 `delivery.test.sh` 里解析《测试交付说明》表格的三个 sha256 与 `main/SHA256SUMS` 的值集合，断言两者相等（不依赖顺序）。

**Blocked by:** None

**Surface:** backend

**Design:** n/a

**模块:** `packaging/tests/delivery.test.sh`、`packaging/docs/测试交付说明.md`（表格解析约定）

**测试 seam:** `bash packaging/tests/delivery.test.sh`；反证——把 docs 表里 `ac6af7ca…` 换成 stale `98e8d4e1…` 必须变红（当前 36/0 仍绿），还原复绿。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-delivery-docs-sha-assertion

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/29（head `2ddb44e30`，base `sync/v0.4.2`）；内网同源 `cloud-ops/aiinfra/nanobot/projects/nanobot!3`

- [x] `delivery.test.sh` 解析 docs 表内三个主包 sha256（linux/macos/extras），与 `main/SHA256SUMS` 的值集合做相等断言，任一缺行/多行/不匹配即 FAIL。
- [x] 反证可红：把 docs 里 linux 主包 sha 改成 stale `98e8d4e1…`，`delivery.test.sh` 必须 FAIL（并在报告里记下红/绿两轮结果）。
- [x] 现有 36 条断言仍全绿（`bash packaging/tests/delivery.test.sh` PASS≥36 FAIL=0），不新增外部依赖。

**背景：** review-butler 在 06 复审（REST review `6472270345` @ `94fac7427`）提的第 1 条不阻塞建议；发布节奏内不在发布分支改测试（会再动 head 触发复审/QA），故单列本票在发布之后处理。相关票：`06-extras-installed-json-version.md`（其 Outcome 记了 Kylin 交付替换与本次缺口）。

## 交接

- 阶段：review → qa（等 QA）
- MR：https://github.com/ftlgithub/nanobot/pull/29（head `2ddb44e30`，base `sync/v0.4.2`）；内网同源 `cloud-ops/aiinfra/nanobot/projects/nanobot!3`。分支 `feat/07-delivery-docs-sha-assertion` 已在 origin（`git ls-remote` 取到 `2ddb44e30`，与回报一致）；本舱 `gh` 未登录、`glab` 连不上 `git.dacentsoft.com:20443`，故 PR 的可合并性 / checks 未做 API 复核——交 review 入口看
- 改动面：3 文件——`packaging/tests/delivery.test.sh`（docs 表解析 + 3 条断言）、`packaging/docs/测试交付说明.md`（表格解析约定一句）、新增测试数据 `packaging/tests/fixtures/delivery-main-SHA256SUMS`
- 红/绿证据：基线 36/0 时把 docs 内 linux 主包 sha 换回 stale `98e8d4e1…` 仍全绿（缺陷复现）→ 加断言后同一处改动 PASS=38 FAIL=1（唯一红项即该 pin）→ 还原 PASS=39 FAIL=0；反证已固化为第 39 条断言
- 遗留风险（运维约定，非代码）：`packaging/tests/fixtures/delivery-main-SHA256SUMS` 与 docs 表都是「已交付产物」的标识而非可复算值，重出主包时必须从交付目录的 `main/SHA256SUMS` 刷新 fixture（文件头已写），否则新包会被本断言判红；docs 与 fixture 若被同时改成同一个错值，本测试发现不了，只能靠发布时 `build-delivery.sh --check` 实算兜底
- Review: APPROVE（建议），REST review `6472962176` COMMENTED @ `2ddb44e30`，0 inline / 0 未解决线程 / `review-gate.sh` pass；独立 worktree 复测 `delivery.test.sh` 39/0、`extras-installer.test.sh` 7/0、`install-stack.test.sh` 344/0，反证缺行/重复行/错值/stale 均 FAIL，fixture 与已交付 `main/SHA256SUMS` 逐字节一致
- QA: full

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
