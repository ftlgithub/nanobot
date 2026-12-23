# 07: 交付测试补「docs 表内主包 sha == main/SHA256SUMS」断言（发布后跟进）

**What to build:** `packaging/tests/delivery.test.sh` 现在只比对「交付目录里的 docs 与源 docs 一致」，没有把《测试交付说明》表格里写的三个主包 sha256 钉到 `main/SHA256SUMS` 的实际值上；而 `packaging/build-delivery.sh` 是把 docs 原样拷进交付目录的，所以 docs 里写错 sha 时该断言仍然全绿。06 收口时就出现过这种情况：docs 表内主包两行写成 12-08/12-20 的旧构建（`98e8d4e1…`/`f8f5d41e…`），`delivery.test.sh` 36/0 通过，靠人工复盘才发现。修法：在 `delivery.test.sh` 里解析《测试交付说明》表格的三个 sha256 与 `main/SHA256SUMS` 的值集合，断言两者相等（不依赖顺序）。

**Blocked by:** None

**Surface:** backend

**Design:** n/a

**模块:** `packaging/tests/delivery.test.sh`、`packaging/docs/测试交付说明.md`（表格解析约定）

**测试 seam:** `bash packaging/tests/delivery.test.sh`；反证——把 docs 表里 `ac6af7ca…` 换成 stale `98e8d4e1…` 必须变红（当前 36/0 仍绿），还原复绿。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-delivery-docs-sha-assertion

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `delivery.test.sh` 解析 docs 表内三个主包 sha256（linux/macos/extras），与 `main/SHA256SUMS` 的值集合做相等断言，任一缺行/多行/不匹配即 FAIL。
- [ ] 反证可红：把 docs 里 linux 主包 sha 改成 stale `98e8d4e1…`，`delivery.test.sh` 必须 FAIL（并在报告里记下红/绿两轮结果）。
- [ ] 现有 36 条断言仍全绿（`bash packaging/tests/delivery.test.sh` PASS≥36 FAIL=0），不新增外部依赖。

**背景：** review-butler 在 06 复审（REST review `6472270345` @ `94fac7427`）提的第 1 条不阻塞建议；发布节奏内不在发布分支改测试（会再动 head 触发复审/QA），故单列本票在发布之后处理。相关票：`06-extras-installed-json-version.md`（其 Outcome 记了 Kylin 交付替换与本次缺口）。
