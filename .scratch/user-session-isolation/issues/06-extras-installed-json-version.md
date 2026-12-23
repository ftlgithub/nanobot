# 06: extras `installed.json` 的 CLI 版本与本机资产源不一致（发布前修）

**What to build:** 装完 extras 后，`<data-dir>/cli-apps/installed.json` 里记录的 CLI 版本必须等于**实际装进去的那个 wheel 的版本**，也就是 `pip show` 显示的版本——当前 `cli-anything-asset-historical-data` 实际装的是 0.1.1，而安装器把 0.1.2 写死进元数据，测试人员按元数据核对会以为装错了包，`alert-analysis` skill 读这个注册表时也会读到不存在的版本。修法是版本不再写死：装 pip 型 CLI 时以所装 wheel 的文件名解析版本再写进元数据，`chart` 这类本地脚本型 CLI 保持现有版本来源不变；同时把交付文档里写死的版本号改成与实际一致（或改成「与包内 wheel 一致」的表述），补一条能挡住回归的测试（staged wheel 版本与旧写死值不同时仍写实际版本）。改完按发布节奏重出 extras 包、刷新交付目录、重打外层整包，并把新 sha 回写到交付产物与票交接。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/extras/installer.py`、`packaging/tests/extras-installer.test.sh`（新增）、`packaging/docs/测试交付说明.md`

**测试 seam:** 直接 import `packaging/extras/installer.py`，用临时 data_dir + 伪 wheels 目录（wheel 文件名版本号故意与旧写死值不同）调种子化函数，断言写出的 `installed.json` 版本来自 wheel 文件名；不跑 pip、不联网、不读真实 `~/.nanobot`，可在 `packaging/tests/` 既有 shell 入口里执行（与 `delivery.test.sh` 同风格）。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-extras-installed-json-version

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] pip 型 CLI 的版本统一从实际 wheel 文件名解析：`installed.json` 的 `version` 等于包内 wheel 版本（当前 `cli-anything-asset-historical-data` `0.1.1`、`dct-north-cli` `0.1.0`），安装器里不再有写死的 pip CLI 版本常量；`chart` 仍为 `0.2.0`、版本来源不变（`local` 策略）。
- [ ] 新增测试：伪 wheels 目录放版本号与旧写死值不同的 wheel（例如 `9.9.9`），断言种子化后 `installed.json` 写 `9.9.9`；断言只需单轮 `bash packaging/tests/extras-installer.test.sh` 即可跑绿，且不依赖本机 pip 环境。
- [ ] 交付文档的版本表述与实际一致，不再出现 `0.1.2`：CLI 清单写明 `dct-north-cli` `0.1.0` / `cli-anything-asset-historical-data` `0.1.1` / `chart` `0.2.0`，验收点改为「`installed.json` 版本 == `pip show` 版本 == 包内 wheel 版本」。
- [ ] 重出的 `nanobot-extras-v0.4.2.tar.gz` 含新版安装器与资产源当前版本 wheel（`0.1.1`；不得带共享 checkout 里 12-08 的 stale `0.1.2` wheel），包内 wheel 清单与 sha256 写进交接。
- [ ] 交付目录经 `build-delivery.sh` 原地刷新、外层 `nanobot-delivery-v0.4.2.tar.gz` 重打，新 sha256 写进同名 `.sha256` 文件与票交接；顶层与 `main/`、`voice/` 三级 `SHA256SUMS` 校验全通。
- [ ] 装后核对（临时 prefix + 临时 data_dir）：三个 pip CLI 的 `installed.json` 版本都等于 `pip show` 版本、也等于包内 wheel 版本；`chart` 条目与修复前一致。

**Part of:** `.scratch/user-session-isolation/spec.md`（05 交付重出的遗留缺陷，owner 2026-12-23 裁定「发布前修」）

## Out of Scope

- 网关与扩展代码、会话隔离行为本身（01–05 已完成）。
- 改成运行时读 pip metadata 取版本：离线包内 wheel 文件名已经唯一确定版本，读回 pip 会把离线安装路径耦合进来。
- CLI 自身升级（本次只统一「版本从哪来」，不把 asset `0.1.1` 升成 `0.1.2`）。
- 送测单 964 与 Kylin 交付目录的更新（属发布流程，产物交付后另办）。
- 改 `packaging/extras/assets/` 的 ignore 规则：`assets/` 保持不入库，重新 stage 即覆盖。

## 风险

- 共享 checkout 的 `packaging/extras/assets/wheels/` 还留着 12-08 的 `cli_anything_asset_historical_data-0.1.2-py3-none-any.whl`：不先跑 `stage-assets.sh` 重新 stage 就打包，会把 0.1.2 的 **wheel** 装进包里——此时版本号恰好「等于」旧写死值，看元数据看不出问题，实际装的是资产源里不存在的版本。打包前必须重新 stage，并核对包内 wheel 版本。
- 产物重出是重量级操作：extras 包数十 MB、交付目录 8.3G、外层 tar 8.6G+，需要足够磁盘与时间；正式打包不要用 `ALLOW_DIRTY=1`，`build-extras.sh` 会写入 `source_commit` 供追溯。
- `installed.json` 不是纯展示：`alert-analysis` skill 把它当 CLI 注册表读（`run_cli_app` 按版本找入口），写错版本会让该链路读到不存在的版本。
