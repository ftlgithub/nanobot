# 06: extras `installed.json` 的 CLI 版本与本机资产源不一致（发布前修）

**What to build:** 装完 extras 后，`<data-dir>/cli-apps/installed.json` 里记录的 CLI 版本必须等于**实际装进去的那个 wheel 的版本**，也就是 `pip show` 显示的版本——当前 `cli-anything-asset-historical-data` 实际装的是 0.1.1，而安装器把 0.1.2 写死进元数据，测试人员按元数据核对会以为装错了包，`alert-analysis` skill 读这个注册表时也会读到不存在的版本。修法是版本不再写死：装 pip 型 CLI 时以所装 wheel 的文件名解析版本再写进元数据，`chart` 这类本地脚本型 CLI 保持现有版本来源不变；同时把交付文档里写死的版本号改成与实际一致（或改成「与包内 wheel 一致」的表述），补一条能挡住回归的测试（staged wheel 版本与旧写死值不同时仍写实际版本）。改完按发布节奏重出 extras 包、刷新交付目录、重打外层整包，并把新 sha 回写到交付产物与票交接。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/extras/installer.py`、`packaging/tests/extras-installer.test.sh`（新增）、`packaging/docs/测试交付说明.md`

**测试 seam:** 直接 import `packaging/extras/installer.py`，用临时 data_dir + 伪 wheels 目录（wheel 文件名版本号故意与旧写死值不同）调种子化函数，断言写出的 `installed.json` 版本来自 wheel 文件名；不跑 pip、不联网、不读真实 `~/.nanobot`，可在 `packaging/tests/` 既有 shell 入口里执行（与 `delivery.test.sh` 同风格）。

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-extras-installed-json-version

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/28（head `94fac7427`，base `sync/v0.4.2`）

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
- 改动面：`packaging/extras/installer.py`（删写死 `0.1.2`，新增 `wheel_version()`）、`packaging/tests/extras-installer.test.sh`（新增）、`packaging/docs/测试交付说明.md`（3 文件 +112/−18；票面取 main 版）
- 修订：head 前进至 `94fac7427`，交付口径纠偏回 05 的 `.qa-nanobot-imc06-build`，docs 主包两行恢复 `ac6af7ca…`/`11caa234…`，只换 extras `1c46ce14…`
- 验收：6/6 证据核对通过；交付目录 34/3/3 全通，外层 tar `8,858,758,917B` `02b904d3…` 与 `.sha256` 一致，共享 checkout 旧混合整包改名 `*.rejected-stale-main`
- 复测：独立 worktree @ `94fac7427` → `extras-installer.test.sh` 7/0、`delivery.test.sh` 36/0、`install-stack.test.sh` 344/0；反证恢复写死 `0.1.2` 恰 3 红、还原复绿
- 风险/未覆盖：docs 表内 sha 与 `main/SHA256SUMS` 缺自动断言（建议修不阻塞）；无 CI（0 checks）；真实目标机 Node 18+ 系统目录安装与装后 pip show 复核交 QA
- MR 结论：APPROVE（建议），REST review `6472270345` COMMENTED @ `94fac7427`（取代 `6472143992` @ `676816679`），0 inline / 0 未解决线程，`review-gate.sh` pass
- QA 建议：full（非测试 2 文件 +60 行 > T0，产物重出与装后核对）

## 交接
- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/28（head `94fac7427`，base `sync/v0.4.2` `9b548ddbd`）；OPEN / 与 base 零冲突，review `6472270345` COMMENTED @ head，0 未解决线程，代码/文档/测试 3 文件 +112/−18，仓库无 CI
- QA 复核（本轮）：head 94fac7427 交付独立重算全过——外层 `02b904d3…`(8,858,758,917B) == 同名 `.sha256`、三级 34/3/3 全 OK、包内 extras `1c46ce14…`、main 两包 `ac6af7ca…`/`11caa234…` 含 `fork/user_session.py`（`_build_commit.txt=fa4dfb0ae`）；装后 `installed.json` == `pip show` == 包内 wheel（0.1.0/0.1.1/chart 0.2.0）
- 合并注意事项：本票面文件与 base 有冲突（仅 `.scratch` 票面，代码零冲突），按 merge-butler 常法规整
- 内网同源 MR：`cloud-ops/aiinfra/nanobot/projects/nanobot!2`（目标 `sync/v0.4.2`，worker 原报入口）。本舱 `glab` 只登录 gitlab.com，连不上 `git.dacentsoft.com:20443`，无法 API 复核；故把分支推到 github origin 并向 `sync/v0.4.2` 另开 PR #28 作为评审/合并入口（与 01–05 同口径）
- 修法：pip 型 CLI 的版本改为从 staged wheel 文件名解析（写死 `0.1.2` 删除），`chart` 仍走 local 策略 `0.2.0`
- 产物（gitignored，未进 MR）：统一落点 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 原地刷新，`build-delivery.sh --check --out <该目录>` → 顶层 34 / main 3 / voice 3 全通；`main/` 三包：linux-x64 `223,820,897B` `ac6af7ca0070eaee8f38e6c0f0566b61d6cea8761302f6755854b3d48078df90`、macos-arm64 `106,033,342B` `11caa2341c48d7f00653da789c29966e1bab3857dbb2bb0b46fe36c98097bb6d`（沿用 05 重出、含网关会话隔离，本票不动）、extras `6,331,936B` `1c46ce144b46379c747604778d7393aa8a28c56678fc81dd9f01d65c14b3208a`（包内 wheel 仅 `0.1.1`(815a6cf0…) 与 `0.1.0`(492291f4…)，无 stale `0.1.2`；`installer.py` `b79d83b5…` 与 head 一致）。外层 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz` 重打 `8,858,758,917B`、sha256 `02b904d3b8a32a6493a50575c483455a8ba1e09b8d24997a5ef86c0ff5fdd22c`（`.sha256` 已写，44 entry，内含 extras 实算一致）；05 原包留 `*.prev-05`，共享 checkout 旧主包混合整包已改名 `*.rejected-stale-main`
- 装后核对：从交付 extras 包解出的 `installer.py` 对包内 wheel 解析出 `installed.json` 版本 dct-north-cli `0.1.0` / cli-anything-asset-historical-data `0.1.1` / chart `0.2.0`，等于 `pip show` 0.1.0/0.1.1、也等于包内 wheel 文件名版本；`chart` 条目与修复前一致；`installed.json` 无 `0.1.2`
- 不阻塞建议：① `packaging/tests/delivery.test.sh:131` 补「docs 表内三个 sha == `main/SHA256SUMS`」断言（当前换回 stale `98e8d4e1…` 仍 36/0）；② PR #28 描述产物段仍写旧外层 sha `3fdbe4e8…`，应更新为 `02b904d3…` 与 `.qa-nanobot-imc06-build`
- 遗留风险：本机 node 装在 `~/.local/bin`，不在安装器固定的最小 PATH（`/usr/local/bin:/usr/bin:/bin`）内，装后核对时把 node 前置进子进程 PATH 才跑通；目标机把 Node 18+ 装到系统目录即可（非本票范围）。产物 8.3G/8.9G 属机外交付物，不在 MR 内
- QA: full

## QA Evidence

- run 1797992664 · head `94fac7427` · 2026-12-23 11:0x
- **结论：** PASS_WITH_RISK
- **范围：** full（`qa-tier.sh suggest` → T1 / review_suggest=full / 非测试 2 文件 64 行；预算 3600s，elapsed ≈ 1300s 未超）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | pip CLI 版本取自实际 wheel 文件名、无写死常量、`chart` 仍 local 0.2.0 | ✅ | `installer.py` diff（删常量 + `wheel_version()` 前置校验）；反证放回写死 `0.1.2` → 恰 4 红 |
| 2 | 新测试伪 wheel `9.9.9`、单轮绿、不跑 pip/联网 | ✅ | `extras-installer.test.sh` PASS=7 FAIL=0 |
| 3 | 交付文档不再出现 `0.1.2`、三 CLI 版本与验收点一致 | ✅ | 28 个刷新文件与 head 逐字节同；交付文本 `grep 0.1.2` 0 命中 |
| 4 | 重出 extras 含新安装器与 `0.1.1` wheel（无 stale `0.1.2`） | ✅ | 包内 `installer.py` sha `b79d83b5…`==head；wheel 仅 `0.1.1`/`0.1.0`，METADATA 一致；包 sha `1c46ce14…` |
| 5 | 交付刷新 + 外层重打 + sha 写 `.sha256` 与交接、三级清单全通 | ✅ | 外层 `02b904d3…`(8,858,758,917B) == `.sha256`；三层 34/3/3 独立重算全 OK；包内 `main/SHA256SUMS` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`，抽出的 extras 实算 `1c46ce14…`；main 含 `fork/user_session.py` |
| 6 | 装后核对 `installed.json` == `pip show` == 包内 wheel、`chart` 不变 | ✅ | 临时 prefix+data_dir 实装：`0.1.0`/`0.1.1`/`chart 0.2.0`（local，entry 不变），无 `0.1.2`，二次安装幂等 |

- 复测（隔离 worktree @ `94fac7427`）：`extras-installer.test.sh` 7/0、`delivery.test.sh` 36/0；`install-stack.test.sh` 344/0（在 `676816679` 跑，两 head 间生产/测试代码 `git diff` 为空）
- 过程留档：开工时票面 head `676816679` 的交付口径（共享 checkout `packaging/build/`）外层包已被改名 `*.rejected-stale-main`、其 `main/` 主包为 12-07/12-20 旧构建（无 `fork/user_session.py`）而文档称「本轮重建包含」→ 旧口径下 #5 不成立；dev 已在新 head 纠偏，按新 head 判 6/6
- 证据：`~/.orca/bots/qa-butler/evidence/qa-usi06-676816679/`（SUMMARY.md / new-head-delivery-verify.log / delivery-sums.log / delivery-vs-head.log / outer-tar-members.log / extras-tar-verify.log / post-install-check.log / cp-hardcoded-0.1.2.log / install-stack-head.log / stale-main-finding.log / pr-28-state.log）

**遗留风险：**
- `packaging/build/nanobot-delivery-v0.4.2/` 仍留旧主包（`98e8d4e1…`/`f8f5d41e…`）+ `*.rejected-stale-main` 整包，目录名与交付目录同名，按其刷新会再次回退（建议改名/删除）
- `delivery.test.sh` 未断言「docs 表内三 sha == `main/SHA256SUMS`」，把主包行换回 stale 值仍 36/0
- `wheel_version()` 未运行时比对 wheel `METADATA`（票面 Out of Scope，实测一致）；本机 node 在 `~/.local/bin` 不在安装器最小 PATH；重装刷新 `installed_at`；仓库无 CI

## Worker Report

tests: `bash packaging/tests/extras-installer.test.sh` PASS=7 FAIL=0（新）；`bash packaging/tests/delivery.test.sh` PASS=36 FAIL=0；`bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0
tdd: seam=`packaging/tests/extras-installer.test.sh`（伪 wheels 目录放 `9.9.9` + 临时 data_dir/prefix，直接调种子化函数，不跑 pip/不联网）；先红=断言拿到写死值 `0.1.2`（缺 wheel 报错、旧值消失两条同轮红）；修复后绿=PASS=7 FAIL=0
design-delta: n/a（票面 Design: n/a；实现只落 `packaging/extras/installer.py` + 新增 `packaging/tests/extras-installer.test.sh` + `packaging/docs/测试交付说明.md`，未越模块、未改 assets ignore、未改验收标准）

## Outcome

MR !28 merged by merge-butler at af7857eb2 (head 4ac6acd5b); tests: bash packaging/tests/install-stack.test.sh PASS=344 FAIL=0 (clean detached worktree @ merge commit); MR note issuecomment-7977008118

### 2026-12-23 发布：Kylin 交付目录替换（跨 05/06 两轮）

合并后复核整包未变（`8,858,758,917B`，`shasum -a 256` == `.sha256` == `02b904d3…`），按 owner 12-23 发布决定与 chief 指示（`msg_ac4d5eb91769`）在 `kylin11`（root@192.168.12.26）执行替换，顺序为「备份 → 传输 → 校验 → 解包 → 三级校验」：

| 项 | 旧（→ `*.prev-20261223`） | 新（现值） |
|---|---|---|
| `/root/nanobot-delivery-v0.4.2.tar.gz` | `8,882,507,105B` `3df7881540f4285906047d3bd92af1985ca6047d83815d7253ab732b69068dd0`（12-21 16:37） | `8,858,758,917B` `02b904d3b8a32a6493a50575c483455a8ba1e09b8d24997a5ef86c0ff5fdd22c`（12-23 11:05） |
| `/root/nanobot-delivery-v0.4.2.tar.gz.sha256` | 内容为旧 sha | 内容为新 sha |
| `/root/nanobot-delivery-v0.4.2/` | 8.3G；`main/` = linux `98e8d4e1…`(12-08) / macos `f8f5d41e…`(12-20) / extras `25df576b…`(12-08) | 8.3G；`main/` = linux `ac6af7ca…` / macos `11caa234…` / extras `1c46ce14…` |

- 备份：tar、`.sha256`、目录分别 `mv` 为 `nanobot-delivery-v0.4.2.tar.gz.prev-20261223`、`…tar.gz.sha256.prev-20261223`、`nanobot-delivery-v0.4.2.prev-20261223`（回滚点，安装验收通过前不删）；旧 tar 重算 sha 仍为 `3df78815…`，备份内容完好
- 传输与校验：`scp` rc0 → `sha256sum -c nanobot-delivery-v0.4.2.tar.gz.sha256` → `nanobot-delivery-v0.4.2.tar.gz: 成功`；`tar xzf` 解包出同名目录（仅 `LIBARCHIVE.xattr.com.apple.*` 扩展头告警，无害）
- 三级清单：顶层 `SHA256SUMS` 34/34 OK、`main/SHA256SUMS` 3/3 OK、`voice/SHA256SUMS` 3/3 OK（`LC_ALL=C`）
- 跨轮说明：本次替换同时补上 05 的网关会话隔离主包（`ac6af7ca…`/`11caa234…`）与 06 的 extras 修复（`1c46ce14…`），Kylin 由 12-21 版本跨两轮追平
- 磁盘：替换后 `/` 305G 已用 / 622G 可用（新旧 tar + 新旧目录并存仍有余量）
- 待办（不在本票）：964 描述由 qa-butler item 113 写成新 sha/大小与 extras 版本说明；安装验收通过后再删 `*.prev-20261223`
