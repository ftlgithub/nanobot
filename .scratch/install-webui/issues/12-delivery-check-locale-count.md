# 12: 修复 build-delivery --check 在中文 locale 下校验计数为 0（P3）

**What to build:** 修 `build-delivery.sh --check` 的校验计数：现在 `verify_manifest()` 用 `grep ': OK$'` 统计 `sha256sum -c` 的输出，中文 locale 下成功行是「成功」而不是 `: OK`，于是日志显示「0 个文件按顶层 SHA256SUMS 校验」（退出码仍 0），误导操作员以为没有校验。修好后任意 locale 下报告的已校验文件数都应等于 `SHA256SUMS` 的实际条目数；校验失败仍必须 fail-closed。同时补一条不依赖本机是否安装中文 locale 的可重复测试。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/12-delivery-check-locale-count

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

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
