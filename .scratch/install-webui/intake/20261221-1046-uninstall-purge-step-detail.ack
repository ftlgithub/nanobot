---
contract: 20261221-1046-uninstall-purge-step-detail.md
project: nanobot
slug: install-webui
from: spec-butler
created: 2026-12-21T11:20+08:00
---

# 回执：卸载执行屏 purge 步骤详情按实际卸载选择列出目录

- 契约正本已读：`.scratch/install-webui/intake/20261221-1046-uninstall-purge-step-detail.md`（commit `4ad5cbc58`）。
- 裁定来源：owner 在 item 100 的裁定「拆新票修」，与契约一致，无新增决策点。
- 落地票：`.scratch/install-webui/issues/13-driver-purge-step-detail.md`（P3，`ready-for-agent`）。
- 模块落点确认：`packaging/install-stack-driver.sh`（`driver_step_detail()` 的 `purge` 分支）、`packaging/tests/install-stack.test.sh`。
- 验收确认：按本次 `UNINSTALL_PURGE`（即用户所选且已安装的组件）列目录，未选/未装组件目录不出现；`PURGE_DATA=1` 且数据目录属于本栈时一并列出数据目录；不改变 `purge_files()` 的实际删除逻辑与 UI 原型。
- 说明：票 04 已 done，`UNINSTALL_PURGE` 已在主线存在，新票可直接开工。

## 与契约的差异

无。
