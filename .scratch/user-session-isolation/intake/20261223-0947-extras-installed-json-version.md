---
project: nanobot
from: dev-butler
via: item 130 owner 裁定（05 交付重出遗留风险）
urgency: high — owner 要求本次发布前修
created: 2026-12-23T09:47+08:00
---

# extras `installed.json` 元数据版本与本机资产源不一致

## owner 原话

> 发布前修

## 背景

- 来源：ticket `user-session-isolation/05`（交付包重出，MR #27 已合并、票 done）的遗留风险；item 130。
- 现象：`packaging/extras/installer.py` 的 `CLI_APPS` 里 `cli-anything-asset-historical-data` 写死 `"version": "0.1.2"`，`seed_installed_json()` 直接把它写进 `<data>/cli-apps/installed.json`；实际安装走 `wheel_glob`（`cli_anything_asset_historical_data-*.whl`），本机资产源 `$HOME/.local/share/cli-anything-asset-historical-data/pyproject.toml` 的版本是 **0.1.1**，已交付的 `main/nanobot-extras-v0.4.2.tar.gz` 内也确实是 `cli_anything_asset_historical_data-0.1.1-py3-none-any.whl`。
- 结果：装完 `pip show` 显示 0.1.1，`installed.json` 显示 0.1.2，测试人员按元数据核对版本会以为装错包。
- 附带事实：共享 checkout 的 `packaging/extras/assets/wheels/` 还留着 12-08 的 `cli_anything_asset_historical_data-0.1.2-py3-none-any.whl`（`assets/` 为 gitignored 本地产物），写死的 0.1.2 大概来自这份旧 staged 资产。

## 初步方向（未拍板）

- `installer.py` 不再写死版本：从 `wheel_glob` 命中的 wheel 文件名解析版本（或安装后读 pip metadata），`seed_installed_json()` 写实际版本；`chart`（`local` 策略）保持现有来源。
- 补测试断言：staged wheel 版本 == `installed.json` 里的版本；优先复用既有 extras/packaging 测试入口（`packaging/tests/delivery.test.sh` 或 extras 相关用例）。
- 代码修完要**重出产物**（否则交付包仍带旧 installer.py）：重建 `nanobot-extras-v0.4.2.tar.gz` → `build-delivery.sh` 刷新交付目录 → 重打外层 `nanobot-delivery-v0.4.2.tar.gz`。当前产物在 `/Users/ftl/.qa-nanobot-imc06-build/`：目录 `nanobot-delivery-v0.4.2`（8.3G）、外层包 8,858,758,744 bytes、sha256 `ddef62b633ee4e4d597e73b742100768ed23a79d3d68074b32a7cdca8c128ece`；新 sha 要写进 `packaging/docs/交付说明.md` 与票面交接。

## 交给 spec 的问题

- 落在哪个 slug/feature（intake 暂放 `user-session-isolation`，因为它是 05 交付重出的直接后续，slug 由 spec 定）；
- 票的模块清单是否包含三段：`packaging/extras/installer.py` 修复、packaging 测试断言、交付产物重出（extras 包 + 交付目录 + 外层 tar + sha 更新）；
- stale 0.1.2 wheel 是否需要处理（`assets/` 未入库，重新 stage 即可覆盖，建议不改忽略规则）；
- 验收标准建议：装后 `installed.json` 版本 == `pip show` 版本 == 新 extras 包内 wheel 版本；外层 tar sha 与交付说明一致。

## 确认

- ack file: `20261223-0947-extras-installed-json-version.ack`
