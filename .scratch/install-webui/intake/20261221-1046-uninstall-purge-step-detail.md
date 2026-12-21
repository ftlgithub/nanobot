---
project: nanobot
from: dev-butler
via: item 100 owner 裁定（install-webui #11 真机复验遗留 P3）
urgency: normal
created: 2026-12-21T10:46+08:00
---

# 卸载执行屏 purge 步骤详情按实际卸载选择列出目录

## owner 原话

> P3 卸载执行屏 purge 步骤详情固定列 4 目录（实际按选择删除）怎么处理？ → 拆新票修

## 背景

- 来源：ticket 11（Kylin 8091 真机复验，PR #12，`packaging/docs/INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md` §8.2）发现的 P3。
- 现象：`packaging/install-stack-driver.sh` 的 `driver_step_detail()` 在 `purge` 分支固定打印 `程序目录：PREFIX、TTS_DIR、STT_DIR、ASR_DIR（数据目录：…）`，与用户本次实际选择的组件/保留项无关；真机截图 `uninstall-05-progress.png` 中仅卸载网关并保留 TTS/STT/ASR 时仍列出全部四个目录。
- 实际删除逻辑按 `UNINSTALL_PURGE` 只作用于所选组件，真机后验 TTS/ASR 目录与健康检查完好；问题仅限步骤详情文案误导操作员删除范围。
- 证据目录：`/Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/`（`run-clean/uninstall-05-progress.png`、验证文档 §8.2）。

## 初步方向（未拍板）

- 修 `driver_step_detail()` purge 分支，按本次 `UNINSTALL_PURGE` / 所选组件列出将被删除的目录（未选中的组件/保留项不出现），并补对应驱动测试断言。
- 属 P3 小修，不动卸载真实删除逻辑与 UI 设计。

## 交给 spec 的问题

- 按现有 slug/feature 拆一张 P3 小票（nanobot / install-webui），确认模块落点（应在 `packaging/install-stack-driver.sh` 及 `packaging/tests/`）与验收断言。

## 确认

- ack file: `20261221-1046-uninstall-purge-step-detail.ack`
