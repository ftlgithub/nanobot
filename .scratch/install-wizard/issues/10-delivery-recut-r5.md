# 10: 交付包重出 R5（把 09 的「装完即用」默认值带进交付包，更新 Kylin 与送测单 964）

**What to build:** 现在 Kylin 与送测单 964 上的是 R4（外层 `140f9cd8…`、8,858,756,181 B、45 条目；扩展 zip `b2690dad…`），R4 **不含** `install-wizard/09` 的安装默认值改动，所以拿 R4 全新安装后，扩展从另一台机器连网关仍然 `/webui/bootstrap` 403。本票在 09 `done` 后重出第五版：以 09 合并后的 `sync/v0.4.2` head 刷新 `.qa-nanobot-imc06-build` 交付目录的根脚本与文档、重算三级 `SHA256SUMS`、重打外层 `nanobot-delivery-v0.4.2.tar.gz` 并回填新 sha/大小；随后由 qa 用它更新送测单 964、替换 Kylin 上的交付目录，并在真机上验收「全新安装 → 扩展开箱即连（外部机器 `GET /webui/bootstrap` 200 + WS 可用）」与「`--lan off` 之后回到 403」。`main/` 三个离线包、TTS/ASR 两个包、扩展 zip 本轮都不重建（09 只改安装器与文档，源码与扩展都没动），但要先证明再沿用。

**Blocked by:** 09

**Surface:** backend

**Design:** n/a

**模块:** `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（交付目录）、`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（外层包）、`packaging/build-delivery.sh`（装配）、送测单 964（Orca item）、Kylin `192.168.12.26:/root/nanobot-delivery-v0.4.2`

**测试 seam:** `packaging/build-delivery.sh --check`（三级 `SHA256SUMS`，预期顶层 35、main 3、voice 3）、`bash packaging/tests/delivery.test.sh`（当前 head 40 条）、Kylin 真机「全新安装临时实例 → 外部机器 bootstrap 200 → `--lan off` 后 403」

**Worktree:** /Users/ftl/orca/workspaces/nanobot/10-delivery-recut-r5

> 🟢
**Status:** done
**Assignee:** @me

**MR:** n/a（本票无 repo 改动：交付物是 repo 外的交付目录与外层包，见 `## 交接` 第一阶段）

## 第一阶段：重出交付包（本仓构建，交付执行人）

- [x] **基线记录**：写清 09 合并后的 `sync/v0.4.2` head（`git rev-parse --short`）、09 的 MR/PR 与合并点；记下重出前的 R4：外层 `140f9cd8457b7345aeebfd1cf5307c0444f0b1f1d008fc0a7b9b5be9416e5f57`（8,858,756,181 B，45 条目）、`--check` 顶层 35 / main 3 / voice 3、`main/` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`、TTS `3bb77712…`、ASR `a7f4b417…`、扩展 zip `b2690dad6670bc2942c131df4c0c65351f5116f84ce97a203e96f0887061a68e`（102,639,334 B、121 条目）。
- [x] **先证明都不需重建**（不是假设）：09 的改动面必须只有安装器脚本/测试/文档——核对 `git diff --stat <R4 head>..HEAD -- nanobot/` 为空、`git diff --stat <R4 head>..HEAD -- packaging/extras/ packaging/build.sh packaging/build-bundle.sh` 为空；再确认扩展 zip 未变：`shasum -a 256 /Users/ftl/.nanobot/workspace/chrome-extension/dct-nanobot/dist/dct-nanobot.zip` 仍等于 `b2690dad…`。任一不符就**停票置 `hold`**并写清要重建什么，不要带旧产物出包。
- [x] **刷新交付目录**：`packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（默认从 `--out` 自身取包，`main/`、`voice/` 原样保留）；不要用 `packaging/build/` 那份旧混合态目录。
- [x] **确认 09 的内容真的进了交付目录**（`grep` 留证，dev 未附；review 已在交付目录独立复核，见 `## Review Digest`）：`install-stack.sh` 里 `websocketRequiresToken` 默认 `false`、`--lan` 默认开放（help/plan/summary 文案同步）、`--lan off` 收回分支完整（移除放行 + 键改回 `true`）；`packaging/docs/*` 对应四份文档与 head 一致，且都含「无鉴权、仅限可信内网」提示与「`--lan off` 收回」说明；07 的 `install-stack-gateway-stop.sh` 与停止链、08 的验收指南 4.2 节仍在。
- [x] **校验**：`packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 全通（顶层 35 / main 3 / voice 3）；`main/` 三包、TTS、ASR、扩展 zip 的 sha 与 R4 逐字一致（未重建的证明）；`bash packaging/tests/delivery.test.sh` 全绿（head 40 条 + 09 可能新增的文档断言，以实测为准）。
- [x] **重打外层包**：打成 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（沿用 R4 的口径：条目自 `nanobot-delivery-v0.4.2/` 起、无 `._*`/`.DS_Store`/`__pycache__`），旧包改名保留为 `.prev-20261224-r4`（连同同名 `.sha256`），R3/R2/R1 的 `.prev-*` 全部不动；新 `sha256` 与字节数写进同名 `.sha256` 并回填票面交接，记录打包前后 `df -h`。
- [x] **交回发布**：交接写明新 sha/字节数/条目数、三级清单计数、`main/`+TTS/ASR+扩展 zip 未变的对照、09 关键 `grep` 结果，并注明「第二阶段（964 + Kylin）由 qa 执行」。**dev 不要 ssh 真机、不要动 964**。

## 第二阶段：发布与真机复验（qa 执行）

- [x] **送测单 964**：用 R5 的新 sha/大小更新描述字段（只改描述、不改基本信息），更新后回读把关键行贴进交接。
- [x] **Kylin 上传替换**：旧目录改名 `/root/nanobot-delivery-v0.4.2.prev-20261224-r4`、旧外层包改名 `.prev-20261224-r4`（含 `.sha256`）保留作回滚点；上传 R5 并解出同名目录，`sha256sum -c` 与三级清单校验全通过；上传包与目录测完不删。
- [x] **真机复验·装完即用（本轮核心）**：在 Kylin 上用**临时实例**全新安装（独立 `--prefix`/`--data-dir`/端口，不影响既有 19 个 PM2 应用与 8765/18790），断言：`config.json` 里 `channels.websocket.websocketRequiresToken` 为 `false`、`http_utils.py` 带 LAN 放行标记、网关在放行后重启；从**另一台机器**（不是本机 loopback）`curl -sS -o /dev/null -w '%{http_code}' http://<kylin-ip>:<临时 WS 端口>/webui/bootstrap` 得 `200` 且响应含 `ws_url`；用解压后的未打包扩展或等价探针连一次 WS（`token` 取 bootstrap 返回值），确认能建立连接并收到会话列表/`new_chat` 回包。
- [x] **真机复验·`--lan off` 收回**：对同一临时实例跑 `--lan off`，断言放行标记消失、`websocketRequiresToken` 回到 `true`、网关重启；外部机器再取 bootstrap 得 `403`（或按 token 语义 `401`，以实际为准并写明），WS 不再免鉴权可用。
- [x] **不回归**：用同一临时实例跑一次卸载（不带 `--keep`，07 的停止链），断言进程消失、端口释放、目录删净、rc=0；宿主机 `nanobot-tts` 与 19 个既有 PM2 应用名字/路径/状态不变、`dump.pm2` sha 前后一致（基线 `47668735…`）、不执行 `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`；18790/8765/8081/9100 正常。
- [x] **证据与结论**：Kylin `/root/qa-evidence-<ts>-r5/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-r5-<sha前缀>/`，含上传与清单校验、全新安装日志、bootstrap 200 原始输出与 WS 探针日志、`--lan off` 前后对照、卸载与红线对照；结论与回滚方法写进交接。

**Part of:** `.scratch/install-wizard/spec.md`（09 的发布跟进）

## Out of Scope

- 重建 `main/` 三个离线包、TTS/ASR 两个包、扩展 zip（除非第一阶段的证明为假，此时停票上报）。
- 安装器默认值与文档本身的修改（属 `install-wizard/09`，本票只装配与发布）。
- 改网关产品默认或用 `tokenIssueSecret` 做局域网鉴权（属产品票，不在本票）。
- 删除任何旧包/旧目录（R4、R3、R2、R1 与各自 `.prev-*` 全部保留，清理等 owner 拍板）。
- 送测单 964 的其他字段、Kylin 上 19 个既有 PM2 应用与在跑网关的任何改动。

## 风险

- 09 若在文档里改了「`--lan` 默认开放」的措辞但漏改某一处，`--check` 不会红（它只比文件哈希），必须按上面的 `grep` 清单逐条看，尤其是《交付说明》与《测试验收指南》里的安全提示。
- `install-stack.sh` 行数守卫是 2000（09 要在里面加配置默认值步骤）：如果 09 收口时接近上限，本票不要顺手改安装器去「腾地方」，那是 09 的事；本票只装配。
- 扩展 zip 本轮**不应**变（`b2690dad…`）；如果 dev/qa 发现它变了，先查是不是误拿了新的 chrome-extension 构建——那会连带需要更新两份文档的 sha。
- 真机复验必须用临时实例：拿现场在跑的实例做 `--lan off` 会把正在用的访问方式打断（那台机器上 8765 有在用）。
- `--lan off` 后 bootstrap 到底是 403 还是 401 取决于是否配置了 secret：验收按实际结果记录，但必须证明「不再免鉴权可用」，不能只看状态码。
- 外层包 8.8G：先 `df -h`，别在 Kylin 上打包。

## 交接

- 阶段：merge → done（纯产物票 MR n/a，按 owner 拍板 QA PASS 直接收口）
- 结论：PASS_WITH_RISK（full）；本票 repo 零 diff（MR `n/a`），交付物为 R5（外层 `fa6fa0ff…` / 8,858,759,926 B / 46 条目），两阶段全部验收项通过
- 由来：owner 2026-12-24 在 chief item 147 选 A——09 `done` 后立即重出（R5）并更新 Kylin 与送测单 964。
- 轮次：12-24 第 5 版（R1 `ddef62b6…`、R2 `02b904d3…`、R3 `f90b7e67…`、R4 `140f9cd8…`、R5 本票）；所有历史包与 `.prev-*` 都在 `/Users/ftl/.qa-nanobot-imc06-build/` 与 Kylin 上保留。
- 上游：`install-wizard/09`（安装默认关闭认证）；默认值口径与验收项以 09 票面为准，本票不重新定义。
- 与上一版差别（QA 实测复核）：R5 相对 R4 的唯一增量是 09 的安装器默认值；交付目录 delta 仅 8 文件 + 3 个 `SHA256SUMS`（`install-stack.sh`、`install-stack-config.sh`(新)、`install-stack-driver.sh`、4 份文档、`webui/app/state.js`），`main/` 三包 `ac6af7ca…`/`11caa234…`/`1c46ce14…`、TTS `3bb77712…`、ASR `a7f4b417…`、扩展 zip `b2690dad…` 与 R4 逐字一致（未重建，实测非假设）。
- 送测单 964：已用 R5 的新 sha/大小更新描述（只改描述；`fa6fa0ff…` ×2、`8,858,759,926` ×1，旧值 0）；基本信息（名称「【AI】耘智管家安装与功能测试」/负责人 huangjianli/优先级 0/起止 2026-12-21~12-22）回读未变。
- Kylin 换包：旧三件（目录、外层包、`.sha256`）改名 `*.prev-20261224-r4` 保留作回滚点，R3/R2/R1 的 `.prev-*` 未动；R5 已到位——外层包 `sha256sum -c` 成功（`fa6fa0ff…`、8,858,759,926 B、46 条目、`._*`/DS_Store/`__pycache__` = 0），目录三级清单 36 / 3 / 3 全 OK，包内 `SHA256SUMS` 与目录逐字节一致。
- 真机（Kylin `192.168.12.26`，临时实例 prefix `/root/qa-r5/prefix`、data `/root/qa-r5/data`、GW 28790 / WS 28765，manual 常驻）：**装完即用** 全新安装 rc=0、`websocketRequiresToken=false`、`http_utils.py` 带 LAN 放行标记、网关在打补丁后重启；**另一台机器**（macOS `192.168.12.33`，非 loopback）`GET /webui/bootstrap` = **200** 且含 `ws_url`/`ws_path`/`token`/`expires_in=300`，用该 token 连 WS 拿到 `ready`(chat_id) → `new_chat` 回新 `chat_id` 的 `attached`/`session_updated`；**`--lan off` 收回** rc=0、标记消失、`websocketRequiresToken=true`、网关重启，外部机器 bootstrap = **403 `bootstrap is localhost-only`**，不带 token 的 WS 握手被拒；**不回归** 不带 `--keep` 卸载 rc=0、28790/28765 释放、prefix+data 删净，宿主机 `nanobot-tts` 同 pid 存活 + 8081 200、现场 18790/8765 不变、PM2 20/20 名称/路径/状态逐行一致、`dump.pm2` `47668735…` 与基线同（未执行 `pm2 save/kill/resurrect/startup`）。
- 回滚方法：`mv /root/nanobot-delivery-v0.4.2{.prev-20261224-r4,}`、`mv /root/nanobot-delivery-v0.4.2.tar.gz{.prev-20261224-r4,}`、`mv /root/nanobot-delivery-v0.4.2.tar.gz.sha256{.prev-20261224-r4,}`（本地同名三件同法）；Kylin 上传包与目录按票面要求测完不删。
- 证据：`~/.orca/bots/qa-butler/evidence/kylin-r5-fa6fa0ff/`（Kylin 侧 `/root/qa-evidence-r5/`、`/root/qa-r5/`），探针 `qa-r5-probe.sh`（Kylin）+ `ws-probe.mjs`（外部机器）。
- 合并注意：分支无提交、无 MR，`review-gate.sh --ticket` 返回 `no-mr`（无 review thread 可未解决），不代表跳过门禁；合并后无需再重出交付包。

### 第一阶段执行结果（dev，2026-12-24 R5）

- 基线：09 合并后的 `sync/v0.4.2` head = `3cea0cddc`；09 的 PR #33（merge `df6915846`）带 `install-stack-config.sh` 新文件 + `install-stack.sh` 默认值 + 4 份文档 + 测试。
- 今日重出前 R4：外层 `140f9cd8457b7345aeebfd1cf5307c0444f0b1f1d008fc0a7b9b5be9416e5f57`（8,858,756,181 B，45 条目），已改名 `.prev-20261224-r4`（连同同名 `.sha256`）留作回滚点；R3/R2/R1 的 `.prev-*` 未动。
- 交付目录刷新：`bash packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`，`main/`、`voice/` 原样保留。
- 未重建的证明（实测一致，不是假设）：`git diff --stat` 对 `nanobot/` 与 `packaging/extras/`、`packaging/build.sh`、`packaging/build-bundle.sh` 均为空；`main/` 三包 `ac6af7ca…`/`11caa234…`/`1c46ce14…`、TTS `3bb77712…`、ASR `a7f4b417…`、扩展 zip `b2690dad6670bc2942c131df4c0c65351f5116f84ce97a203e96f0887061a68e` 与 R4 逐字一致。
- 校验：`packaging/build-delivery.sh --check` 通过——顶层 36 / `main` 3 / `voice` 3；`bash packaging/tests/delivery.test.sh` 41/41；`bash packaging/tests/install-stack.test.sh` 436/436；项目 `test_cmd` `bash packaging/tests/install-stack.test.sh` 全绿。
- 计数与票面预期的差异（dev 侧对账，非产物异常）：票面写的「顶层 35 / delivery.test.sh 40 条」是 R4 口径；09 的 PR #33 新增 `packaging/install-stack-config.sh`（顶层 +1 → 36）并给 `packaging/tests/delivery.test.sh` 补了断言（40 → 41）。两处差异都能由 09 的 diff 逐条解释。
- 外层包 R5：`fa6fa0ffb8c8200f65489cdc2646d3468f95c81f6d7756d7d74a4fb30f674c66`、8,858,759,926 B、46 条目（45 + `install-stack-config.sh`），`.sha256` 已写同名文件；条目自 `nanobot-delivery-v0.4.2/` 起。
- 分支与 MR：`feat/10-delivery-recut-r5` 相对 `sync/v0.4.2` 无提交（09 已把装配脚本改动落地），`gh` 以 "No commits between" 拒绝开 MR——本票没有可评审的代码 diff，`**MR:**` 记 `n/a`。
- 待办：第二阶段（送测单 964 + Kylin 真机「装完即用 / `--lan off` 收回 / 卸载不回归」）由 qa 执行；dev 未 ssh 真机、未动 964。
- 收口进度（2026-12-24 MONITOR 补报）：worker 原回报缺九行契约里的 `status:` / `tdd:` / `design-delta:`，已按最小补报动作向原 dispatch `ctx_fc600f2316bd` 发一次性 follow-up（`ctx_5aec174f161d`）；补报已到位（`class=done route=close`、`report-check` rc=0），本票按 `dev:pass → in-review` 收口交评审。
- 评审留意（第一阶段第 4 项「grep 留证」未附）：worker 回报与交接均未贴 09 关键内容的 `grep` 输出（`websocketRequiresToken` 默认 false / help·plan·summary 文案 / `--lan off` 收回分支 / 四份文档安全提示）；装配取自 09 合并后 head 且 `--check` 全通，事实层面无异常迹象，是否要求补证由 review 判定，故该项验收框保持未勾。

## Worker Report

- tests: `packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` OK（36 个文件按顶层 SHA256SUMS 校验；main 3 / voice 3）；`delivery.test.sh` PASS=41 FAIL=0；`install-stack.test.sh` PASS=436 FAIL=0

tdd: skipped — 本票是交付产物重建，未新增或修改代码行为（09 已落地装配改动，仓库零 diff），无新红→绿循环；最接近的可执行验证：`packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 实测 OK（36 个文件按顶层 SHA256SUMS 校验；main/ 3 个，voice/ 3 个），`bash packaging/tests/delivery.test.sh` 实测 PASS=41 FAIL=0，`bash packaging/tests/install-stack.test.sh` 实测 PASS=436 FAIL=0（含 default install patches LAN bootstrap、lan off restores the token requirement、lan off removes the patch、行数守卫 1918<=2000）
design-delta: n/a（票面 Design 为 n/a）

## Review Digest
- 改动面：repo 零 diff（MR n/a）；交付目录 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` + 外层 R5 `fa6fa0ffb8c8200f65489cdc2646d3468f95c81f6d7756d7d74a4fb30f674c66`（8,858,759,926 B、46 条目 = R4 + `install-stack-config.sh`），`.prev-20261224-r4` 与 R3/R2/R1 未动
- 验收：第一阶段 7 项逐条核对通过；dev 未附的第 4 项 grep 留证由 review 在交付目录独立复核（`install-stack-config.sh:17-36,125-138,140-235` 默认 `false`/open、`--lan off` 移除放行补丁 + 键改回 `true` + 重启；`install-stack.sh:283,1054,1086-1088,1097` help/菜单/plan/summary 同步；4 份文档 sha 与 head 一致且均含「无鉴权、仅限可信内网」「`--lan off`」；`install-stack-gateway-stop.sh` 5046 B 与验收指南 4.2 节在）
- 产物：`--check` 顶层 36 / main 3 / voice 3；R4→R5 顶层清单仅 8 处哈希变化，与 09 合并 `df6915846` 的 diff 逐条对应；`main/` 三包 `ac6af7ca…`/`11caa234…`/`1c46ce14…`、`voice/` TTS `3bb77712…`/ASR `a7f4b417…`、扩展 zip `b2690dad…` 与 R4 逐字一致；`df6915846..HEAD` 对 `nanobot/`、`packaging/extras/`、`build.sh`、`build-bundle.sh` diff 为空
- 测试（review 实跑）：`bash packaging/tests/delivery.test.sh` 41/0；`bash packaging/tests/install-stack.test.sh` 436/0
- 风险点：默认开放无鉴权（仅限可信内网），`--lan off` 收回须在第二阶段真机验证；MR n/a 故 `review-gate.sh` 的 `no-mr` 不适用（无 review thread 可 unresolved）
- 建议结论：APPROVE（建议），无 Blocker，交 QA；QA 建议：full（8.8G 包 + Kylin 真机新装/外部 bootstrap 200/`--lan off` 403/卸载不回归，无 CI/MR）

## 交接（review → qa）

- 阶段：review → qa
- 结论：APPROVE（建议），第一阶段 7/7 通过；原缺口「grep 留证」已由 review 独立复核补齐，无 Blocker；第二阶段（送测单 964 + Kylin 真机）交 qa 执行
- 复核证据：`--check` 36/3/3；R5 外层 `fa6fa0ff…` 8,858,759,926 B / 46 条目；R4→R5 差异仅 09 涉及的 8 个文件（`install-stack-config.sh` 新增 + `install-stack.sh`、`install-stack-driver.sh`、`webui/app/state.js`、四份文档），三包/TTS/ASR/扩展 zip 均未重建；`delivery.test.sh` 41/0、`install-stack.test.sh` 436/0
- 提醒：票面 `**MR:** n/a`，`review-gate.sh --ticket` 返回 `no-mr`（无 review thread），故本票以裸状态形式置 `review-approved`，非跳过门禁
- QA: full


## QA Evidence

- run 1 · head `42901b34f` · 2026-12-24 14:21 CST · tier full（`qa-tier.sh suggest` = T1 + review `full`，只升不降；预算 3600s，elapsed ≈1 500s）
- **结论：** PASS_WITH_RISK
- **范围：** full（第一阶段交付物独立复核 + 送测单 964 + Kylin 上传替换 + 真机「装完即用 / `--lan off` 收回 / 卸载不回归」）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 基线记录（09 head `3cea0cddc` / PR #33 `df6915846` / R4 `140f9cd8…`） | ✅ | 本地 `.prev-20261224-r4` 实测 sha = `140f9cd8…`（`tarball-sha-local.txt`） |
| 2 | 三个离线包 / TTS / ASR / 扩展 zip 不需重建 | ✅ 6/6 SAME | Kylin 上 R4 目录 vs R5 目录逐包 sha：`ac6af7ca…`/`11caa234…`/`1c46ce14…`/`3bb77712…`/`a7f4b417…`/`b2690dad…` |
| 3 | 交付目录刷新 + `--check` 三级清单 | ✅ 36 / 3 / 3 | `delivery-check.log` |
| 4 | 09 内容真进了交付目录 | ✅ | `install-stack-config.sh`（默认 `false`、LAN 标记追加、`--lan off` awk 截断 + 重启）、`install-stack.sh:283/1088` help·plan 文案、4 份文档与 head 逐字节同且含「无鉴权/可信内网/`--lan off`」 |
| 5 | `bash packaging/tests/delivery.test.sh` @ head | ✅ 41/0 | `delivery-test.log` |
| 6 | 重打外层包（口径与 R4 一致） | ✅ | `fa6fa0ff…` / 8,858,759,926 B / 46 条目 / `._*`·DS_Store·`__pycache__` = 0 |
| 7 | 交回发布：交接写明新 sha | ✅ | 票 `### 第一阶段执行结果` |
| 8 | 送测单 964 描述更新（只改描述） | ✅ | `964-desc-before.html` → 保存 → 回读 `964-desc-readback.html`（新 sha ×2、新大小 ×1、旧值 0；基本信息未变） |
| 9 | Kylin 上传替换 + 三级清单 + `sha256sum -c` | ✅ | `tarball-verify-remote.log`（`成功`、46 条目、junk 0、包内 `SHA256SUMS` 与目录逐字节同） |
| 10 | 真机「装完即用」（本轮核心） | ✅ 7/7 + 外部 5/5 | `kylin/k1-install-probe.log`、`k1-external-probe.log` |
| 11 | 真机 `--lan off` 收回 | ✅ 6/6 + 外部 2/2 | `kylin/k2-lanoff-probe.log`、`k2-external-deny.log`（403 `bootstrap is localhost-only` + 无 token WS 被拒） |
| 12 | 不回归：卸载 + 宿主机红线 | ✅ 12/12 | `kylin/k3-uninstall-probe.log`、`pm2-baseline.txt` vs `pm2-after-uninstall.txt`、`dump.pm2` `47668735…` |
| 13 | 证据与结论落盘 | ✅ | 本地 `evidence/kylin-r5-fa6fa0ff/`（`SUMMARY.md`）、Kylin `/root/qa-evidence-r5/` |

**P3 / 未覆盖**

- ASR / 9100：宿主未安装 ASR（`/opt` 仅 TTS、无 `qwen3-asr` 容器、卸载日志无 asr 步骤，与 R4 轮「not running（pre-existing）」一致），红线项按「未安装／状态不变」记录；开工基线瞬间曾见 `127.0.0.1:9100` 有监听随后消失，非本栈进程。
- 外部机器直连需防火墙放行 ws 端口：宿主 firewalld 只放行 `8765/tcp`、`18790/tcp`，28765 默认外部不可达；本轮临时加 `192.168.12.33/32 → 28765` rich rule 完成「另一台机器」验证，测完已删除还原（rich rules 回到原 4 条）。文档只提示「配合防火墙来源白名单」，未给具体命令 —— 现场部署若要外部直连需自行放行。
- 探针自身两个口径 bug（marker 计数重复 echo、幂等重跑误断言必须重启）已在第二轮修正，非产品缺陷；为拿干净序列，临时实例做过一次「卸载 → 全新安装 → `--lan off` → 卸载」完整循环。

**遗留风险：** 无阻塞项。回滚：Kylin 与本地均为 `mv <三件>{.prev-20261224-r4,}`；R4/R3/R2/R1 的 `.prev-*` 全部保留，清理待 owner 拍板。

## Outcome

MR n/a（纯产物票，无源码/脚本改动、分支 feat/10-delivery-recut-r5 相对 sync/v0.4.2 零 diff、产物在 repo 外）。按 owner 2026-12-23 拍板（纯产物票不必等 MR，按 QA PASS 直接收口）置 done。交付物 R5：外层 /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz，sha256 fa6fa0ffb8c8200f65489cdc2646d3468f95c81f6d7756d7d74a4fb30f674c66 / 8,858,759,926 B / 46 条目；交付目录三级 SHA256SUMS 36/3/3，main 三包 + TTS/ASR + 扩展 zip b2690dad… 与 R4 逐字一致。QA Evidence（full，13/13 PASS_WITH_RISK，无阻塞项）：送测单 964 描述已更新，Kylin 已换 R5，真机验证「装完即用」（外部机器 bootstrap 200 + WS 可用）、「--lan off 收回」（403）、「卸载不回归」（PM2 20/20、dump.pm2 47668735… 同基线）；回滚方法与证据路径见 ## 交接。
