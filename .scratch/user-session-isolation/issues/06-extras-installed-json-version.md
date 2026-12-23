# 06: extras `installed.json` 的 CLI 版本与本机资产源不一致（发布前修）

**What to build:** 装完 extras 后，`<data-dir>/cli-apps/installed.json` 里记录的 CLI 版本必须等于**实际装进去的那个 wheel 的版本**，也就是 `pip show` 显示的版本——当前 `cli-anything-asset-historical-data` 实际装的是 0.1.1，而安装器把 0.1.2 写死进元数据，测试人员按元数据核对会以为装错了包，`alert-analysis` skill 读这个注册表时也会读到不存在的版本。修法是版本不再写死：装 pip 型 CLI 时以所装 wheel 的文件名解析版本再写进元数据，`chart` 这类本地脚本型 CLI 保持现有版本来源不变；同时把交付文档里写死的版本号改成与实际一致（或改成「与包内 wheel 一致」的表述），补一条能挡住回归的测试（staged wheel 版本与旧写死值不同时仍写实际版本）。改完按发布节奏重出 extras 包、刷新交付目录、重打外层整包，并把新 sha 回写到交付产物与票交接。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/extras/installer.py`、`packaging/tests/extras-installer.test.sh`（新增）、`packaging/docs/测试交付说明.md`

**测试 seam:** 直接 import `packaging/extras/installer.py`，用临时 data_dir + 伪 wheels 目录（wheel 文件名版本号故意与旧写死值不同）调种子化函数，断言写出的 `installed.json` 版本来自 wheel 文件名；不跑 pip、不联网、不读真实 `~/.nanobot`，可在 `packaging/tests/` 既有 shell 入口里执行（与 `delivery.test.sh` 同风格）。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-extras-installed-json-version

> 🟣
**Status:** in-review
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/28（head 已从 `676816679` 前进到本轮修复提交，base `sync/v0.4.2`）

- [x] pip 型 CLI 的版本统一从实际 wheel 文件名解析：`installed.json` 的 `version` 等于包内 wheel 版本（当前 `cli-anything-asset-historical-data` `0.1.1`、`dct-north-cli` `0.1.0`），安装器里不再有写死的 pip CLI 版本常量；`chart` 仍为 `0.2.0`、版本来源不变（`local` 策略）。
- [x] 新增测试：伪 wheels 目录放版本号与旧写死值不同的 wheel（例如 `9.9.9`），断言种子化后 `installed.json` 写 `9.9.9`；断言只需单轮 `bash packaging/tests/extras-installer.test.sh` 即可跑绿，且不依赖本机 pip 环境。
- [x] 交付文档的版本表述与实际一致，不再出现 `0.1.2`：CLI 清单写明 `dct-north-cli` `0.1.0` / `cli-anything-asset-historical-data` `0.1.1` / `chart` `0.2.0`，验收点改为「`installed.json` 版本 == `pip show` 版本 == 包内 wheel 版本」。
- [x] 重出的 `nanobot-extras-v0.4.2.tar.gz` 含新版安装器与资产源当前版本 wheel（`0.1.1`；不得带共享 checkout 里 12-08 的 stale `0.1.2` wheel），包内 wheel 清单与 sha256 写进交接。
- [x] 交付目录经 `build-delivery.sh` 原地刷新、外层 `nanobot-delivery-v0.4.2.tar.gz` 重打，新 sha256 写进同名 `.sha256` 文件与票交接；顶层与 `main/`、`voice/` 三级 `SHA256SUMS` 校验全通。
- [x] 装后核对（临时 prefix + 临时 data_dir）：三个 pip CLI 的 `installed.json` 版本都等于 `pip show` 版本、也等于包内 wheel 版本；`chart` 条目与修复前一致。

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

## Review Digest
- ⚠️ 本轮复核在 review-approved 之后又改了交付落点与包清单（`4e9f474d7`），head 已不是 `676816679`；下面这条 digest 判的是旧 head 与旧交付快照（共享 checkout 里主包为 12-08/12-20 旧构建的那份 8,882,522,664B 整包），按新 head 需重跑 review 复核。
- 改动面：`packaging/extras/installer.py`（删写死 `0.1.2`，新增 `wheel_version()` 从唯一 staged wheel 文件名取版本并前置校验）、`packaging/tests/extras-installer.test.sh`（新增）、`packaging/docs/测试交付说明.md`（3 文件 +114/−20）
- 验收：6/6 逐条证据核对通过；交付包 wheel 清单与 `METADATA` Version、`installed.json` 实跑交叉一致（0.1.0 / 0.1.1 / chart 0.2.0），docs 表内三个包大小与 sha 与实文件一致，三层 `SHA256SUMS` 与外层 tar sha 全部复核通过
- 复测：独立 worktree @ `676816679` → `extras-installer.test.sh` 7/0、`delivery.test.sh` 36/0、`install-stack.test.sh` 344/0；反证 ×2（回退 base 6 红、仅恢复写死 `0.1.2` 恰 3 红）均承重
- 风险点：wheel 文件名与 `METADATA` 版本未运行时比对（票面 Out of Scope，实测一致）；本机 node 在 `~/.local/bin` 不在最小 PATH
- 已知未覆盖：无 CI（0 checks）；真实目标机 Node 18+ 系统目录安装与装后 pip show 复核交 QA
- MR 结论：APPROVE（建议），REST review `6472143992` COMMENTED @ `676816679`，0 inline / 0 未解决线程，`review-gate.sh` pass
- QA 建议：full（非测试 2 文件 +64 行 > T0，产物重出与装后核对）

## 交接
- 阶段：review（dev 复核纠偏后回到 in-review，2026-12-23；上一轮 review 判的 head `676816679` 已前进）
- MR：https://github.com/ftlgithub/nanobot/pull/28（head `676816679`，base `sync/v0.4.2`）；OPEN / MERGEABLE / CLEAN，review `6472143992` COMMENTED @ head，0 未解决线程，改动 3 文件 +114/−20，仓库无 CI
- 内网同源 MR：`cloud-ops/aiinfra/nanobot/projects/nanobot!2`（目标 `sync/v0.4.2`，worker 原报入口）。本舱 `glab` 只登录 gitlab.com，连不上 `git.dacentsoft.com:20443`，无法 API 复核；故把分支推到 github origin 并向 `sync/v0.4.2` 另开 PR #28 作为评审/合并入口（与 01–05 同口径）
- 修法：pip 型 CLI 的版本改为从 staged wheel 文件名解析（写死 `0.1.2` 删除），`chart` 仍走 local 策略 `0.2.0`
- 产物（gitignored，未进 MR）：交付口径沿用 05 的 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`，原地刷新后顶层 34 / main 3 / voice 3 三级 `SHA256SUMS` 全通。`main/` 三包：linux-x64 `223,820,897B` `ac6af7ca…`、macos-arm64 `106,033,342B` `11caa234…`（沿用 05 重出、含网关会话隔离，本票不动）、extras `6,331,936B` sha256 `1c46ce144b46379c747604778d7393aa8a28c56678fc81dd9f01d65c14b3208a`（包内 wheel 仅 `0.1.1`(815a6cf0…) 与 `0.1.0`(492291f4…)，无 stale `0.1.2`）。外层整包 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz` 重打为 `8,858,758,917B`、sha256 `02b904d3b8a32a6493a50575c483455a8ba1e09b8d24997a5ef86c0ff5fdd22c`，同名 `.sha256` 已写；05 的原包保留为 `*.prev-05`（`ddef62b6…`）。交付说明 `main/测试交付说明.md` 的 CLI 清单为 `0.1.0`/`0.1.1`/`0.2.0`，全文无 `0.1.2`
- 装后核对：临时 prefix + 临时 data_dir 实装重出的包 → `installed.json` 版本 dct-north-cli `0.1.0` / cli-anything-asset-historical-data `0.1.1` / chart `0.2.0`，等于 `pip show` 0.1.0/0.1.1、也等于包内 wheel 文件名版本；`chart` 条目与修复前一致；`installed.json` 无 `0.1.2`
- 遗留风险：本机 node 装在 `~/.local/bin`，不在安装器固定的最小 PATH（`/usr/local/bin:/usr/bin:/bin`）内，装后核对时把 node 前置进子进程 PATH 才跑通；目标机把 Node 18+ 装到系统目录即可（非本票范围）。产物 8.3G/8.9G 属机外交付物，不在 MR 内
- QA: full

## Worker Report

tests: `bash packaging/tests/extras-installer.test.sh` PASS=7 FAIL=0（新）；`bash packaging/tests/delivery.test.sh` PASS=36 FAIL=0；`bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0
tdd: seam=`packaging/tests/extras-installer.test.sh`（伪 wheels 目录放 `9.9.9` + 临时 data_dir/prefix，直接调种子化函数，不跑 pip/不联网）；先红=断言拿到写死值 `0.1.2`（缺 wheel 报错、旧值消失两条同轮红）；修复后绿=PASS=7 FAIL=0
design-delta: n/a（票面 Design: n/a；实现只落 `packaging/extras/installer.py` + 新增 `packaging/tests/extras-installer.test.sh` + `packaging/docs/测试交付说明.md`，未越模块、未改 assets ignore、未改验收标准）

## 收口复核（dev-butler）

- 交付物落点纠偏：worker 的 `676816679` 把共享 checkout `packaging/build/nanobot-delivery-v0.4.2`（12-08/12-20 旧主包 + 新 extras 的混合目录）当成交付现值，包清单里主包 sha 写成 `98e8d4e1…`/`f8f5d41e…`。按 05 最终交付口径回到 `.qa-nanobot-imc06-build`，主包行恢复 `ac6af7ca…`/`11caa234…`，只保留 extras 新值 → `4e9f474d7`。
- 复核实算：交付目录 `build-delivery.sh --check` → 顶层 34 / main 3 / voice 3 全通；extras 包 sha256 实算 `1c46ce14…`；从交付 extras 包解出的 `installer.py` 对包内 wheel 解析出 `0.1.0`/`0.1.1`；`extras-installer.test.sh` PASS=7 FAIL=0、`delivery.test.sh` PASS=36 FAIL=0；外层 tar 44 个 entry、内含 extras 为 `1c46ce14…`。
- 共享 checkout 里那份 `8,882,522,664B`、主包为 12-08/12-20 旧构建的整包已改名 `*.rejected-stale-main`，不再当作交付产物。
