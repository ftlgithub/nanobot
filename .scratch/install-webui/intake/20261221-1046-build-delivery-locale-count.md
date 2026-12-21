---
project: nanobot
from: dev-butler
via: item 100 owner 裁定（install-webui #11 真机复验遗留 P3）
urgency: normal
created: 2026-12-21T10:46+08:00
---

# build-delivery --check 中文 locale 下校验计数显示 0

## owner 原话

> P3 build-delivery --check 中文 locale 计数显示 0（LC_ALL=C 正常）怎么处理？ → 拆新票修

## 背景

- 来源：ticket 11（Kylin 8091 真机复验，PR #12，`packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md` §8.3）发现的 P3。
- 现象：`packaging/build-delivery.sh` 的 `verify_manifest()` 用 `printf '%s\n' "$output" | grep -c ': OK$'` 统计校验通过数；中文 locale 下 `sha256sum -c` 输出「成功」而非 `: OK`，导致 `--check` 日志显示「0 个文件按顶层 SHA256SUMS 校验」（退出码仍为 0）。`LC_ALL=C` 实测 35/35 OK。
- 问题仅影响计数显示，不影响校验失败判定；但会误导操作员以为未校验文件。
- 证据目录：`/Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/`（`run-clean/delivery-rebuilt-sha256-check.log`、验证文档 §8.3）。

## 初步方向（未拍板）

- 修 `verify_manifest()`：在 `LC_ALL=C` 下执行 `sha256sum -c`（及 macOS `shasum`），或同时匹配中文本地化成功输出，使任意 locale 下都报告实际校验文件数；保留校验失败 fail-closed。
- 补 `packaging/tests/delivery.test.sh` 用例，在中文 locale（如 `LANG=zh_CN.UTF-8`）下断言计数非 0 且与实际文件数一致（若本机无中文 locale，可用 stub/环境覆盖验证）。
- 属 P3 小修，不改交付清单内容与产物。

## 交给 spec 的问题

- 按现有 slug/feature 拆一张 P3 小票（nanobot / install-webui），确认模块落点（`packaging/build-delivery.sh` + `packaging/tests/delivery.test.sh`）与可重复测试方式（不依赖本机是否安装 zh_CN locale）。

## 确认

- ack file: `20261221-1046-build-delivery-locale-count.ack`
