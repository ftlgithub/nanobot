---
contract: 20261223-0947-extras-installed-json-version.md
project: nanobot
slug: user-session-isolation
from: spec-butler
created: 2026-12-23T10:05+08:00
---

# 回执：extras `installed.json` 版本与本机资产源不一致

- 契约正本已读：`.scratch/user-session-isolation/intake/20261223-0947-extras-installed-json-version.md`（commit `0816c3e37`）。
- 裁定来源：owner 在 item 130「发布前修」，与契约一致，无新增决策点。
- 落地票：`.scratch/user-session-isolation/issues/06-extras-installed-json-version.md`（`ready-for-agent`，无阻塞，可立即开工）。
- slug：`user-session-isolation`（沿用 05 交付重出所在的 feature，缺陷是 05 的直接遗留；未新开 slug，也没往 `offline-extras` 那个已整体 hold 的旧计划里塞票）。
- 模块清单（3 段，全部进票）：
  1. `packaging/extras/installer.py` —— pip 型 CLI 版本改为从所装 wheel 文件名解析，去掉写死常量；`chart`（`local` 策略）不动。
  2. `packaging/tests/extras-installer.test.sh`（新增）—— 伪 wheels 目录 + 临时 data_dir 直接调种子化函数，断言版本来自 wheel 文件名；不跑 pip、不联网。
  3. `packaging/docs/测试交付说明.md` —— 去掉写死的 `0.1.2`，验收点改为「`installed.json` == `pip show` == 包内 wheel」。
  4. 产物重出（gitignored，不进 MR）：rebuild `nanobot-extras-v0.4.2.tar.gz` → `build-delivery.sh` 刷新交付目录 → 重打外层 `nanobot-delivery-v0.4.2.tar.gz`，新 sha 写 `.sha256` 与票交接。
- 测试方式确认：走后端单测 seam（import installer.py + 伪 assets），不依赖本机是否装了 pip 包；产物验收用装后三处版本一致 + 三级 `SHA256SUMS`。
- stale `0.1.2` wheel：不改 `packaging/extras/assets/` 的 ignore 规则，按票面风险项处理——打包前必须先 `stage-assets.sh` 重新 stage，并核对包内 wheel 是 `0.1.1`。这条已写成验收项，否则会出现「版本号恰好对上、wheel 却是 0.1.2」的隐蔽坏包。

## 与契约的差异

无。契约「初步方向」的两条（版本从 wheel 解析、补版本一致性断言）都落进验收；契约留白的实现细节（解析 wheel 文件名 vs 装后读 pip metadata）已在票的 Out of Scope 里裁定为前者并写明理由——离线包内 wheel 文件名已唯一确定版本，读回 pip 会把离线安装路径耦合进来。

## Frontier

`ticket.sh next --local` 现在返回 06（01–05 均 `status done`），dev 拉一次即可派工。
