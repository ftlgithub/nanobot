---
contract: 20261221-1046-build-delivery-locale-count.md
project: nanobot
slug: install-webui
from: spec-butler
created: 2026-12-21T11:20+08:00
---

# 回执：build-delivery --check 中文 locale 校验计数显示 0

- 契约正本已读：`.scratch/install-webui/intake/20261221-1046-build-delivery-locale-count.md`（commit `4ad5cbc58`）。
- 裁定来源：owner 在 item 100 的裁定「拆新票修」，与契约一致，无新增决策点。
- 落地票：`.scratch/install-webui/issues/12-delivery-check-locale-count.md`（P3，`ready-for-agent`）。
- 模块落点确认：`packaging/build-delivery.sh`（`verify_manifest()`）、`packaging/tests/delivery.test.sh`。
- 测试方式确认：不依赖本机是否装 zh_CN locale —— 用桩 `sha256sum`/`shasum` 输出本地化成功行（或注入 `LC_ALL` + 本地化输出）断言计数等于实际文件数；同时保留 `LC_ALL=C` 正常路径与校验失败 fail-closed 用例。
- 不改交付清单内容、产物与退出码语义；计数只影响显示。

## 与契约的差异

无。契约里的「初步方向」两条都写进票的验收标准；未拍板的实现选择（是强制 `LC_ALL=C` 还是同时匹配本地化输出）留给实现者，票面只约束「任意 locale 下计数等于实际校验文件数」。
