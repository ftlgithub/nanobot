# 08: 交付包重出 R3（07 卸载停网关修复 + 08 交付文档 + 扩展 zip 换新）

**What to build:** 12-23 已经出过两版交付包：R1（09:44，`ddef62b6…`，会话隔离重出）与 R2（10:24，`02b904d3…`，补 extras 的 `installed.json` 修复）。之后又合入两笔会影响交付内容的改动——安装器 07（卸载必须先停掉本栈网关、停不掉要非零退出，并新增被 source 的 `install-stack-gateway-stop.sh`）与交付文档 08（《测试验收指南》新增 4.2「已装组件先只读对账再决定是否重装」、《交付说明》《语音交付说明》同步）。本票以 07 合并后的 `sync/v0.4.2` head 为准重出第三版：刷新交付目录的脚本与文档、重算三级 `SHA256SUMS`、重打外层 `nanobot-delivery-v0.4.2.tar.gz` 并记下新 sha/大小；随后由 qa 用它更新送测单 964、替换 Kylin 上的交付目录并做真机复验（重点是「卸载不再留孤儿网关」这个场景）。本轮 `main/` 三个离线包与 TTS/ASR 两个包不重建（源码无改动，先证明再沿用），但 **`voice/dct-nanobot.zip` 必须换新**：交付包里那份还是 12-10 的构建（`9b2b4ba1…`、102,639,135 B、121 条目），包内 `listSessions` 无参、`user_id=` 出现 0 次，等于扩展侧没带用户隔离；含隔离 01–03 的新包由 chrome-extension `user-session-isolation/04` 从 `main` 重新构建产出。换包同时要更新 `packaging/docs/语音交付说明.md` 的 sha 与大小、`packaging/docs/交付说明.md` 的大小，再由 `build-delivery.sh` 重算 `voice/SHA256SUMS` 与顶层清单（不手工改清单、不手工往交付目录补拷）。

**Blocked by:** 07

**外部前置（跨仓，`ticket.sh` 解析不了，故不写进 `Blocked by`）：** chrome-extension `.scratch/user-session-isolation/issues/04-rebuild-release-zip.md` 必须已 `done`，且它交接里的新 zip sha256 与 `dct-nanobot/dist/dct-nanobot.zip` 实测一致——本票第一阶段第一件事就核对，不满足即置 `hold` 上报（理由：blocker 解析只在同一票目录内按编号或标题匹配，把跨仓路径写进 `Blocked by` 会让本票永远不可领取）。

**Surface:** backend

**Design:** n/a

**模块:** `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（交付目录）、`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（外层包）、`voice/dct-nanobot.zip`（换新）、`packaging/docs/语音交付说明.md`、`packaging/docs/交付说明.md`、`packaging/build-delivery.sh`（装配）、送测单 964（Orca item）、Kylin `192.168.12.26:/root/nanobot-delivery-v0.4.2`

**测试 seam:** `packaging/build-delivery.sh --check`（三级 `SHA256SUMS`，预期顶层 34 → 35、main 3、voice 3）、`bash packaging/tests/delivery.test.sh`（当前 head 40 条）、`unzip -p voice/dct-nanobot.zip content/session-api.js | grep -c 'user_id='`、Kylin 真机「装一个临时实例 → 卸载 → 进程与端口都消失」场景

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-delivery-recut-v0.4.2

> 🟢
**Status:** done
**Assignee:** @me

**MR:** #32 https://github.com/ftlgithub/nanobot/pull/32

## 第一阶段：重出交付包（本仓构建，交付执行人）

- [x] **基线记录**：写清 07 合并后的 `sync/v0.4.2` head（`git rev-parse --short`）、07 的 head 与 PR/MR 号、08 的合并点（`170a38892`，MR !30）；记下重出前的旧包：外层 `02b904d3…`（8,858,758,917 B，10:24）、`.prev-05` = `ddef62b6…`（8,858,758,744 B，09:44）；交付目录 `main/` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`、`voice/` = `3bb77712…`/`a7f4b417…`/`9b2b4ba1…`（扩展 zip 102,639,135 B、121 条目、12-10 09:31），顶层 `SHA256SUMS` 34 条。
- [x] **先证明 `main/` 不需重建**（不是假设）：离线包内的 wheel 来自 `nanobot/` 源码，构建期记录为 `_build_commit.txt = fa4dfb0ae`；确认自该 commit 起 `nanobot/` 树零改动：`git log --oneline fa4dfb0ae..HEAD -- nanobot/`（应为空）与 `git diff --stat fa4dfb0ae..HEAD -- nanobot/`（应为空）。若结果非空，**停票置 `hold`** 并在交接写清差异与「需要重建哪几个包」，不要带着旧 wheel 出包。本轮 07/08 的改动只落在 `packaging/`（安装器脚本与文档），不进 wheel。
- [x] **换扩展包（先做，再刷新目录）**：核对 chrome-extension `04` 已 `done` 且新 zip 存在：`dct-nanobot/dist/dct-nanobot.zip` 的 `shasum -a 256` 与其交接记录一致（不一致说明构建被重跑过，以实测为准并在交接写清）；把新 zip 覆盖到 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2/voice/dct-nanobot.zip`；在同一提交里更新 `packaging/docs/语音交付说明.md`（`dct-nanobot.zip` 行的 `SHA-256` 与大小，大小按字节折算 MB、与表内其它行同口径）与 `packaging/docs/交付说明.md`（`voice/dct-nanobot.zip` 行的大小）。**不要**手工改 `voice/SHA256SUMS` 或顶层 `SHA256SUMS`（下一步由脚本重算），也**不要**动旧 zip 备份与 `packaging/build/`。
- [x] **刷新交付目录**（不重建包、不换源）：`packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`；该脚本默认从 `--out` 自身取 `main/`、`voice/` 产物，因此三包与 TTS/ASR 原样保留、只刷新根目录脚本/WebUI/文档与三级清单（含刚换进来的扩展 zip）。**不要**在 `packaging/build/` 下构建，那里的 `nanobot-delivery-v0.4.2` 是旧混合态，仅作参照。
- [x] **逐项确认新内容真的进了交付目录**（`grep` 关键行留证）：根目录出现 `install-stack-gateway-stop.sh` 且 `install-stack.sh` 已改为调用停止链、`purge_files` 前有端口门禁；`测试验收指南.zh-CN.md` 含 4.2 节标题与 `sha256sum -c`、`tar -xOzf`、`无需重装` 等关键句；`交付说明.md`「校验」小节含 4.2 指引；`voice/语音交付说明.md` 含重装前先对账一段，且该文件与 `交付说明.md` 里 `dct-nanobot.zip` 的 sha/大小已是新值（与 `voice/SHA256SUMS` 一致）；`voice/dct-nanobot.zip` 的 sha 等于 chrome-extension `04` 的新构建。
- [x] **校验**：`packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 全通，输出条目数符合预期（顶层 35 = 34 + `install-stack-gateway-stop.sh`，`main/` 3、`voice/` 3）；`main/` 三个包与 TTS/ASR 两个包的 sha 与重出前一致（未重建的证明），`voice/dct-nanobot.zip` 变为新 sha（与 chrome-extension `04` 交接一致，且不等于 `9b2b4ba1…`）；`bash packaging/tests/delivery.test.sh` 全绿（合并后的 head 应为 **40 条**，含 `user-session-isolation/07` 的 docs sha 断言与 08 的对账章节断言；07 自己分支上看到的是 39 条，因为它的基线早于这两笔，别把 39 当基准）；注意它用临时交付目录跑 `build-delivery.sh`，耗时与磁盘按 8.8G 量级预留。
- [x] **重打外层包**：把新目录打成 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（沿用上次的打包口径，目录条目从交付目录根开始、不含外层目录名；先删 `.DS_Store`/`__pycache__`），把旧外层包改名保留为 `nanobot-delivery-v0.4.2.tar.gz.prev-20261223-2`（`02b904d3…`），`.prev-05`（`ddef62b6…`）一并保留；新 `sha256` 与字节数写入同名 `.sha256` 并回填票面交接。旧包与新包并存，**都不删**——清理留待 owner 拍板。
- [x] **留存**：`/Users/ftl/.qa-nanobot-imc06-build/` 下的交付目录、新外层包、两个 `.prev-*` 全部保留；记录打包前后 `df -h`。
- [x] **交回发布**：在交接写明新 sha/字节数、条目数、三级清单计数、`main/` 三包与 TTS/ASR 两个包 sha 未变 + 扩展 zip 变新 sha 的对照、关键文件 `grep` 结果与扩展 zip 的 `user_id=` 断言输出，并注明「第二阶段（964 + Kylin）由 qa 执行」。**dev 不要 ssh 真机、不要动 964**。

## 第二阶段：发布与真机复验（qa 执行，dev 完成后由 chief 派工）

- [x] **送测单 964**：用新 sha/字节数更新描述字段（只改描述、不改其它字段），更新后回读贴进交接。
- [x] **Kylin 上传替换**：旧目录 `mv` 成 `/root/nanobot-delivery-v0.4.2.prev-20261223-r3`、旧外层包改名 `.prev-20261223-r2`（`02b904d3…`）保留作回滚点；上传新包到 `/root/nanobot-delivery-v0.4.2.tar.gz` 并解出同名目录，`sha256sum -c` 与交付内 `--check` 级校验全通过；上传包与目录测完不删。
- [x] **真机复验·卸载孤儿网关（本轮核心）**：在 Kylin 上装一个**临时实例**（独立 `--prefix`/`--data-dir`/端口，不影响既有 19 个 PM2 应用与 8765/18790），启动网关后确认宿进程与端口归属，再执行卸载：断言进程消失、端口释放、目录删除干净、卸载返回 0；反向用例也要过——把端口占住再卸载，必须**非零退出且保留目录**，不得打印「什么都没做」还返回成功。证据留卸载日志与 `ss -ltnp`/`ps` 前后对照。
- [x] **真机复验·交付包内的扩展 zip**：静态核对 `/root/nanobot-delivery-v0.4.2/voice/dct-nanobot.zip`：`content/session-api.js` 里 `listSessions` 带 `?user_id=`、`content/session-cache.js` 把 userId 透传给列表调用、`content/content.js` 的列表调用带当前用户（`grep -c 'user_id='` 应 ≥1，旧包为 0），且 sha 与本票第一阶段记录的新 zip 一致；条件允许时用解压后的未打包扩展连真实网关，两个账号各建会话验证列表互不可见（否则引用 chrome-extension `user-session-isolation/03` 的既有 e2e 证据 + 本次静态断言，并在交接写明是引用而非重跑）。
- [x] **既有功能冒烟**：会话隔离（两个 `user_id` 互不可见）、删除清映射、无 `user_id` 的 WebUI 正常、extras 安装与 `installed.json` 版本可读；TTS/ASR **不重装**（这两个包没变），若怀疑版本先按交付包《测试验收指南》4.2 做只读对账再决定。
- [x] **不回归与红线**：19 个既有 PM2 应用全 `online` 且名称/路径不变；不执行 `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`；`sha256sum /root/.pm2/dump.pm2` 前后一致（基线 `47668735…`）；18790/8765/8081/9100 正常；`df -h` 前后记录。
- [x] **证据与结论**：新建证据目录（Kylin `/root/qa-evidence-<ts>-r3/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-r3-<sha前缀>/`），含上传与校验日志、卸载两种场景、冒烟输出、PM2/dump 对照；结论与回滚方法写进交接。

**Part of:** n/a（跨 spec 的发布执行票：`install-wizard/07` 修复 + `user-session-isolation/08` 文档；上一版重出见 `user-session-isolation/05`）

## Out of Scope

- 重建 `main/` 三个离线包与 TTS/ASR 两个包（除非第一阶段的源码证明为假，此时停票上报，不在本票里自行重建）；扩展 zip 只做「换包」，重新构建属 chrome-extension `user-session-isolation/04`。
- TTS/ASR 的安装、重装或升级（这两个包没变；版本判断走《测试验收指南》4.2 只读对账）。
- 产品代码与安装器逻辑改动（分别属 `install-wizard/07` 与 `user-session-isolation/08`，本票只装配与发布）。
- 删除任何旧包/旧目录（`ddef62b6…`、`02b904d3…`、`*.prev-*` 全部保留，等 owner 拍板）。
- 送测单 964 的其他字段、Kylin 上 19 个既有 PM2 应用与网关组件的任何改动。

## 风险

- 交付目录 8.8G、外层包 8.8G：刷新用 `cp -c`/reflink 可秒级，但重打 tar.gz 与 `delivery.test.sh` 的临时交付目录都要磁盘与时间，先 `df -h` 记录，别在 Kylin 上打包。
- `build-delivery.sh` 默认 `--artifacts` 读 `--out` 自身：如果误用了 `packaging/build/` 的旧混合态目录当 `--out`，会把上一次的 `install-stack.sh` 当新版一起打包；本票固定用 `.qa-nanobot-imc06-build/` 这份。
- 07 新增 `install-stack-gateway-stop.sh` 后，顶层清单条目从 34 变 35；若 `--check` 仍报 34 条或缺少该文件，说明 07 的装配改动没进 head（或没合全），停下来查，不要手工补拷。
- 扩展 zip 的依赖是**跨仓**的：`ticket.sh` 的 blocker 解析只在本票目录内按编号/标题匹配，把 chrome-extension 的票写进 `Blocked by` 会让本票永远不可领取，所以改成第一阶段第一步的 fail-closed 核对；如果 chrome-extension `04` 迟了，正确做法是停票 `hold` 并上报，不是拿旧 zip 先出包。
- `packaging/docs/语音交付说明.md` 里 `dct-nanobot.zip` 的 sha/大小是**手写**的，`build-delivery.sh` 只原样拷贝文档；漏改就会留下旧 sha（清单却有新 sha），所以第一步先改文档、再换包、最后跑脚本，顺序反了清单与文档会对不上。
- 新 zip 的大小要按字节折算成 MB 并与表内其它行同口径（旧值 98 MB 对应 102,639,135 B）；四舍五入差 1 MB 不算错，但 sha 必须逐字符正确。
- 外层包「可复现」不是本票要求，但要把打包命令与条目数写进交接，方便下轮比对；只比 sha 不比命令会让下一个人无法复现差异。
- 真机复验是唯一会碰 Kylin 的环节，qa 要按「自建临时实例」方式做卸载场景，**不要拿现场在用的实例做卸载试验**。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full）；PR #32 head `ffcc39b4e` / base `sync/v0.4.2`，MERGEABLE / CLEAN、0 未解决线程、无 CI
- 交付物 R4（按 head 重出）：外层 `140f9cd8457b7345aeebfd1cf5307c0444f0b1f1d008fc0a7b9b5be9416e5f57`、8,858,756,181 B、45 条目、AppleDouble 0；交付目录 `--check` 顶层 35 / main 3 / voice 3；`voice/dct-nanobot.zip` `b2690dad…` / 102,639,334 B / 121 条目 / `user_id=`≥1；根目录 4 个安装脚本与 docs 下 4 份文档与 head 逐字节一致
- 真机（Kylin `192.168.12.26`）：已把交付目录/外层包换成 R4，旧 R3 目录与包改名 `.prev-20261223-r3b` 保留（回滚点）；临时实例（`main`，`/root/qa-r4/prefix`，28790/28765）五轮矩阵全过——不带 `--keep` 卸载后宿主机 `nanobot-tts` 仍 online（同 pid、8081 200）、PM2 20/20 名称与路径不变、`dump.pm2` sha `47668735…` 全程未变；prefix 内 TTS（真 pm2 应用）照删；同名但 prefix 外的应用与目录按「不属于本栈，保留」；`--keep tts` 对照正常；外来进程占 28790 时非零退出且目录原样、不杀外来进程
- 送测单 964：已用 R4 的新 sha/大小更新描述（只改描述，基本信息块逐字回读未变）
- 合并注意：分支净改动 8 文件（3 个安装脚本 + `install-stack.test.sh` + 4 份文档），票面文件不在 diff；合并后无需再重出交付包——R4 已按 `ffcc39b4e` 打包并验过
- 回滚方法：`mv /root/nanobot-delivery-v0.4.2{.prev-20261223-r3b,}`、`mv /root/nanobot-delivery-v0.4.2.tar.gz{.prev-20261223-r3b,}`（两组都带同名 `.sha256`）
- 证据：`~/.orca/bots/qa-butler/evidence/qa-nb-iw08-r4-ffcc39b4e/`（Kylin 侧 `/root/qa-evidence-r4/`：`upload-verify.log`、`probe.log`、`supp.log`、`instances/`）

### 第一阶段执行结果（dev，2026-12-23 R3）

- 基线：07 合并后的 `sync/v0.4.2` head = `d634c7fab`；07 head = `325b20d17`（PR #31 / MR !31），08 合并点 = `170a38892`（MR !30）。重出前外层 `02b904d3b8a32a6493a50575c483455a8ba1e09b8d24997a5ef86c0ff5fdd22c`（8,858,758,917 B，10:24）、`.prev-05` = `ddef62b633ee4e4d597e73b742100768ed23a79d3d68074b32a7cdca8c128ece`（8,858,758,744 B，09:44）；`main/` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`、`voice/` = `3bb77712…`/`a7f4b417…`/`9b2b4ba1…`（扩展 zip 102,639,135 B、121 条目），顶层 `SHA256SUMS` 34 条。
- `main/` 不需重建的证明：两个离线包内 `nanobot_ai-0.4.2-py3-none-any.whl` 的 `nanobot/_build_commit.txt` 均为 `fa4dfb0aefff2a1a761abc88673f22ee14b7f0c9`；`git log --oneline fa4dfb0ae..HEAD -- nanobot/` 与 `git diff --stat fa4dfb0ae..HEAD -- nanobot/` 均为空；extras 包内 `installer.py` 与 HEAD 的 `packaging/extras/installer.py` 逐字节一致。
- 扩展 zip 换新：chrome-extension `user-session-isolation/04` 已 `done`，新包 sha256 `b2690dad6670bc2942c131df4c0c65351f5116f84ce97a203e96f0887061a68e`、102,639,334 B、121 条目，与 `dct-nanobot/dist/dct-nanobot.zip` 实测一致；已覆盖 `voice/dct-nanobot.zip`。`packaging/docs/语音交付说明.md` 的 SHA-256 更新为新值，大小按字节折算仍 98 MB（与表内同口径，四舍五入同值）；`packaging/docs/交付说明.md` 的 `voice/dct-nanobot.zip` 行同样仍为 98 MB，故无字节变化。
- 交付目录刷新：`bash packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`；顶层清单 35 条（34 + `install-stack-gateway-stop.sh`）、`main/SHA256SUMS` 3 条、`voice/SHA256SUMS` 3 条。
- 未重建对照：`main/` 三包 `ac6af7ca…`/`11caa234…`/`1c46ce14…` 与 TTS/ASR `3bb77712…`/`a7f4b417…` 与重出前逐字一致；`voice/dct-nanobot.zip` 由 `9b2b4ba1…` 变为 `b2690dad…`（不等于旧值，与 chrome-extension `04` 交接一致）。
- 关键文件 grep 留证（交付目录内）：根目录 `install-stack-gateway-stop.sh` 存在（4526 B）；`install-stack.sh` 第 13 行 source 停止模块、第 14 行缺模块时 fail-closed、`purge_files` 首行端口门禁（`gw_ports_taken`，第 1741 行）；`测试验收指南.zh-CN.md` 含「4.2 已装组件与交付包是否同版本：先对账再重装」、`sha256sum -c`、`tar -xOzf`、`无需重装`；`交付说明.md`「校验」小节含 4.2 指引；`voice/语音交付说明.md` 含「重装前先对账」段落，且 `dct-nanobot.zip` 行 sha 与 `voice/SHA256SUMS`、zip 实测三方一致。
- 扩展 zip `user_id=` 断言：`unzip -p voice/dct-nanobot.zip content/session-api.js | grep -c 'user_id='` → `1`（旧包 0）。
- `build-delivery.sh --check`：`OK: … 校验通过（35 个文件按顶层 SHA256SUMS 校验；main/ 3 个，voice/ 3 个按各自 SHA256SUMS 校验）`。
- 测试：`bash packaging/tests/delivery.test.sh` → `PASS=40 FAIL=0`；另跑 `install-stack.test.sh` 385/385、`extras-installer.test.sh` 7/7、`model-e2e.test.sh` 49 pass / 0 fail / 1 skip（需 `NANOBOT_E2E_PYTHON`）。
- 外层包 R3：`f90b7e67fec34f11d0aa9212905f9f22c575c95b9c4bea3dcfdf6f8985f66906`、8,858,756,034 B、45 个 tar 条目（44 + `install-stack-gateway-stop.sh`）；打包命令 `cd /Users/ftl/.qa-nanobot-imc06-build && tar -czf nanobot-delivery-v0.4.2.tar.gz nanobot-delivery-v0.4.2`（目录条目自 `nanobot-delivery-v0.4.2/` 起），`.sha256` 已写同名文件并 `shasum -a 256 -c` 通过。
- 保留与磁盘：新外层包、`.prev-20261223-2`（旧 R2 原名改名，连同同名 `.sha256`）、`.prev-05`（R1）均在；打包前 `df` 可用 47 GiB，打包后 38 GiB（8.8G 包体）。
- 分支与 MR：`feat/08-delivery-recut-v0.4.2` → PR #32（base `sync/v0.4.2`）；仓库侧唯一改动是 `packaging/docs/语音交付说明.md` 的一行 sha。
- 第二阶段（964 + Kylin）由 qa 执行；dev 未 ssh 真机、未动 964。
- 2026-12-23 MONITOR 收口：补报的九行 `report-classify` `class=done route=close`、`report-check` rc=0，按 `done` 收口；dev 侧复核新外层包 `f90b7e67…` 与同名 `.sha256` 一致（8,858,756,034 B）、`voice/dct-nanobot.zip` 实测 `b2690dad…`、两个 `.prev-*` 均保留；item 143（等 owner 授权按 done 收口）因补报到位已消解。评审/合并注意：本票票面只以 `sync/v0.4.2` 为准（PR 分支上的票面改动已撤回，避免与收口提交撞车），分支净改动仅 `packaging/docs/语音交付说明.md` 一行 sha。

### dev 返工 #1 收口（2026-12-23，qa FAIL P1 归属判定）

- 阶段：qa → dev 返工 #1 → review（P1 修复完成，交 review 增量复评；第二阶段真机复验仍归 qa）
- MR：GitHub PR #32 head `ffcc39b4e` / base `sync/v0.4.2`，OPEN / MERGEABLE / CLEAN、0 未解决线程；净改动 8 文件 +143/−64（`install-stack-gateway-stop.sh`、`install-stack.sh`、`install-stack-driver.sh`、`install-stack.test.sh` + 4 份文档），票面文件已回退 base 版、diff 无 `.scratch`（分支按票面要求 rebase，与远端旧历史分叉，已 `--force-with-lease` 推送并锁定旧 head `c0487a35f`）
- 修复点：`install-stack-gateway-stop.sh` 新增 `instance_owns_path` / `pm2_app_owned`（路径必须落在本实例 `${PREFIX}/` 下；`PREFIX=/` 或判不明一律视为不属于本栈），`uninstall_one` 的 `tts`/`stt` 与 `purge_files` 的 TTS/STT 目录都先判归属，非本栈打印「不属于本栈，保留」并整体 `rc=0`
- 回归：`install-stack.test.sh` 400/0（基线 385，新增 11a/11b/11c/11d 共 15 条：宿主 TTS 保留且 pm2 未 delete、本栈 TTS 照删、宿主 STT 保留、driver purge 计划不列宿主目录）；`delivery.test.sh` 40/0；`build-delivery.sh --check` 顶层 35 / main 3 / voice 3
- 交付物 R4：外层包 `140f9cd8…`、8,858,756,181 B、45 条目、`tar -tzf` 断言 `._*` 条目 0、同名 `.sha256` 自检 OK；R3 `f90b7e67…`（8,858,756,034 B）改名 `.prev-20261223-3` 保留，R2/R1 两份 `.prev-*` 不动；`main/` 三包 `ac6af7ca…`/`11caa234…`/`1c46ce14…` 与 `voice/` 的 TTS `3bb77712…`、ASR `a7f4b417…`、扩展 zip `b2690dad…` 全部未变
- 行为变化（已写入《测试验收指南》《交付说明》《INSTALL-STACK》）：TTS/STT 装在 `--prefix` 之外（含 `init_defaults` 默认的 `/opt/nanobot-tts-…`）时卸载一律保留——即票面要求的 fail-closed；`--keep tts` 且 TTS 在 prefix 内时 `purge gateway` 会连带删 prefix，属既有语义未改；systemd 单元仍按名称处理（票面只点名 PM2 应用与目录）
- 复验建议（qa）：仍需按上一轮 P1 场景复跑——临时实例（`main` 即可）→ `--uninstall`（不带 `--keep`）→ 断言宿主 `nanobot-tts` 仍在、8081 健康、19 个既有 PM2 应用与 `dump.pm2` 不变；再跑 `--keep tts` 对照；额外可加一条 prefix 内 TTS 的正向用例（本栈 TTS 照删）
- 遗留：第二阶段「不回归与红线」「送测单 964」仍未勾，qa 复验后回填；964 待 owner 登录禅道（`cd.dacentsoft.com:1443`）补描述，新 sha 为 R4 `140f9cd8…` / 8,858,756,181 B

## 交接（review → qa）

- 阶段：review → qa（第一阶段交付包 R3 评审通过，交 QA 执行第二阶段 964 + Kylin 真机复验；review 侧不合并）
- MR：GitHub PR #32，head `c0487a35f` / base `sync/v0.4.2`；仓库侧唯一有效改动 `packaging/docs/语音交付说明.md:11` 的 zip sha `9b2b4ba1…` → `b2690dad…`（PR 分支票面旧版按 `scratch-ticket` 取 main 版，由 merge-butler 归一）
- 结论：首评 **APPROVE（建议）**，第一阶段 9/9 验收通过；GitHub review `6476130838`（COMMENTED @ head，0 inline/0 未解决线程），无 CI、MERGEABLE/CLEAN、`review-gate.sh` pass
- 独立复核：`build-delivery.sh --check` 顶层 35 / main 3 / voice 3；`voice/dct-nanobot.zip` 实测 `b2690dad…` / 102,639,334 B / 121 条目、`user_id=`=1，与 chrome-extension 04 交接及 `dct-nanobot/dist/dct-nanobot.zip` 逐字节一致；外层包 `f90b7e67…` / 8,858,756,034 B / 45 条目，`.sha256` OK、两版 `.prev-*` 保留；隔离 worktree `delivery.test.sh` 40/0
- 遗留不阻塞：`delivery.test.sh` 未钉住语音说明中的 zip sha（反证改回旧值仍 40/0，靠 `--check` 顶层文档哈希 + 三方比对兜底）；票面第 33 行「不含外层目录名」与实际 45 条目自 `nanobot-delivery-v0.4.2/` 起相左，以 dev 交接第 89 行为准
- QA: full（第二阶段含 964 更新与 Kylin 真机卸载/扩展 zip 复验）

## QA Evidence

- run 2 · head `ffcc39b4e` · 2026-12-23 18:56 CST · tier full（`qa-tier.sh suggest` = T1 + review `full`，只升不降；预算 3600s，elapsed ≈1 700s）
- **结论：** PASS_WITH_RISK
- **范围：** full（上轮 P1 复验 + 本机 R4 交付物核对 + Kylin 上传替换 R4 + 临时实例卸载五轮矩阵 + 送测单 964 + 红线）
- 复验对象：上轮 run 1（`c0487a35f`）P1「临时实例卸载删宿主机 `nanobot-tts`」，dev 返工 #1 按 `${PREFIX}/` 归属 fail-closed 修复（8 文件 +143/−64）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 交付目录 `--check` 顶层 35 / main 3 / voice 3 | ✅ | `local-check.txt` |
| 2 | 外层包 R4 `140f9cd8…` / 8,858,756,181 B / 45 条目、无 `._*`/DS_Store | ✅ | `local-r4-tar.txt` |
| 3 | 扩展 zip `b2690dad…` / 102,639,334 B / 121 条目 / `user_id=`≥1、三方一致 | ✅ | `local-zip-docs.txt` |
| 4 | 交付目录脚本/文档与 PR head 逐字节一致（3 脚本 + 4 文档） | ✅ | shell diff（`install-stack*.sh`、`docs/*.md`、`voice/语音交付说明.md` 全 YES） |
| 5 | `delivery.test.sh` @ head / `install-stack.test.sh` @ head | ✅ 40/0 · 400/0 | `delivery-test-head.log`、`brief.txt` |
| 6 | Kylin 上传替换 R4（旧目录/旧包改名为 `.prev-20261223-r3b`、`sha256sum -c`、三级 35/3/3、AppleDouble 0） | ✅ | `kylin/upload-verify.log` |
| 7 | **P1 复验**：临时实例 `--uninstall`（不带 `--keep`）→ 宿主机 `nanobot-tts` 仍 online、8081 200、同 pid、日志「不属于本栈，保留」 | ✅ | `kylin/probe.log` K2、`kylin/instances/uninstall-k2.log`、`supp.log` S4 |
| 8 | 临时实例自身删净且 rc=0（07 网关停止链不回归） | ✅ | K2/K6：进程消失、28790/28765 释放、prefix+data 删除 |
| 9 | 归属正向：prefix 内 TTS（真 pm2 应用 `qa-r4-tts`）照删 | ✅ | K3、`instances/uninstall-k3.log` |
| 10 | 归属反向：同名应用/目录在 prefix 外保留 | ✅ | K4、`instances/uninstall-k4.log` |
| 11 | `--keep tts` 对照仍跳过 tts | ✅ | K5 |
| 12 | 反向端口：外来进程占 28790 → 非零退出、目录原样、不杀外来；释放后重跑 rc=0 | ✅ | K6/K6b、`instances/uninstall-k6*.log` |
| 13 | 包内扩展 zip 静态（Kylin 实测 sha/条目/`user_id=`/文档三方） | ✅ | K7 |
| 14 | 既有功能冒烟（会话隔离两用户互不可见、删除清映射、无 `user_id` WebUI、extras `installed.json`） | ✅（引用） | 上轮 `qa-nb-iw08-r3/qa-r3/usi-probe.log` 25/25；本轮 `main/` 三包与 `voice/` TTS/ASR/zip 的 sha 与那轮逐字相同（`main/SHA256SUMS`、`voice/SHA256SUMS` 两轮相同），gateway 二进制未变 |
| 15 | 红线：PM2 20/20 名称/路径/状态不变、`dump.pm2` sha `47668735…` 不变、18790/8765/8081 正常、未执行 `pm2 save/kill/resurrect/startup` | ✅ | K8、`kylin/qa-r4/pm2-diff.txt`（空）、`df-before/after.txt` |
| 16 | 送测单 964 用 R4 新 sha/大小更新描述（只改描述） | ✅ | `964-view-verify.json`（新 sha ×2、新大小 ×1、旧值 0、`约 8.3 GB` 保留）、`964-view-after.png`；基本信息块与更新前逐字相同 |

**P1 复验结论：** 上轮 P1 已修复。同一条卸载命令（`--uninstall --yes --purge --purge-data`，不带 `--keep`）现在打印 `TTS 不属于本栈（/opt/nanobot-tts-linux-x64-metax-v0.4.2），保留`，宿主机 `nanobot-tts` 保持同 pid online、8081 `/health` 200、PM2 20/20、`dump.pm2` sha 未变；同时本栈 prefix 内 TTS 仍能被删（真 pm2 应用 `qa-r4-tts`），归属判定两个方向都成立。

**其它（P3 / 未覆盖）**

- P3 · 卸载确认页仍打印「将删除组件：gateway tts」，而同页随后打印「TTS 不属于本栈，保留」——文案与实际动作略有出入（行为正确）
- P3 · `delivery.test.sh` 仍未钉住《语音交付说明》里的 zip sha（review 已记；靠 `--check` 顶层文档哈希 + 三方比对兜底）
- P3 · 未在真机覆盖：systemd 同名单元归属、`PREFIX=/` 与相对前缀卸载（review 已知未覆盖，单测已钉 fail-closed）
- 说明 · ASR/9100 在本班开工前就未运行（`/opt/nanobot-asr-…` 早在 14:14 改名 `*.prev-20261223`，非本班操作），红线按「基线即未运行」记录

**遗留风险：** 无阻塞项；上述 P3 不阻塞合并。Kylin 保留 R4 与 R3/R2/R1 三份 `.prev-*`（回滚点），清理待 owner 拍板。

## Review Digest
- 改动面：8 文件 +143/−64（非测试 7 文件 +29/−16）；PR #32 head `ffcc39b4e` / base `sync/v0.4.2`，diff 无票面文件
- 风险点：QA P1「临时实例卸载删宿主 `nanobot-tts`」已按 `${PREFIX}/` 归属 fail-closed 修复；`PREFIX=/` 与相对路径同样 fail-closed，systemd 单元仍按名称
- 证据：`install-stack-gateway-stop.sh:16` `instance_owns_path`/`pm2_app_owned`，`install-stack.sh:1676/1731/1753`、`install-stack-driver.sh:231-232`；隔离 worktree `install-stack.test.sh` 400/0、`delivery.test.sh` 40/0；反证改 `instance_owns_path` 返回 0 → 383/17（8 条 P1 断言全红），还原 400/0
- 交付物 R4 `--check` 顶层 35 / main 3 / voice 3；外层 `140f9cd8…` / 8,858,756,181 B / 45 条目无 `._*`；zip `b2690dad…` / `user_id=`=1；3 个安装脚本与 head 逐字节一致；0 未解决线程、无 CI、MERGEABLE/CLEAN
- 建议先测：Kylin 临时实例 `--uninstall`（不带 `--keep`）→ 宿主 `nanobot-tts`/8081/19 PM2/`dump.pm2` 不变 + `--keep tts` 对照；`--purge` 宿主 TTS 目录保留
- 已知未覆盖：systemd 同名单元归属、`PREFIX=/` 与相对前缀卸载、送测单 964（待 owner 登录禅道）
- 建议结论：APPROVE（建议），GitHub PR #32 review `6477370293` @ `ffcc39b4e`
- QA 建议：full（第二阶段含 964 + Kylin 真机卸载复验）

## 交接（review → qa）

- 阶段：review → qa（dev 返工 #1 的 P1 归属修复复评通过，交 QA 按复验建议重跑第二阶段；review 侧不合并）
- MR：GitHub PR #32 head `ffcc39b4e` / base `sync/v0.4.2`，OPEN / MERGEABLE / CLEAN、0 未解决线程、无 CI
- 结论：增量复评 **APPROVE（建议）**，无 Blocker；GitHub review `6477370293`（COMMENTED @ `ffcc39b4e`，0 inline）
- 独立复核：隔离 worktree `install-stack.test.sh` 400/0、`delivery.test.sh` 40/0；反证仅 `instance_owns_path` 末行 `return 1`→`return 0` 得 383/17（11a/11b/11c/11d 中 8 条 P1 断言全红）、还原复绿；`build-delivery.sh --check` 35/3/3；R4 外层 `140f9cd8…` / 8,858,756,181 B / 45 条目、无 `._*`、`.sha256` OK，三份 `.prev-*` 保留；`voice/dct-nanobot.zip` `b2690dad…` / 102,639,334 B / `user_id=`=1；交付目录 3 脚本与 head 逐字节一致，`install-stack.sh` 1998 行
- 不阻塞小问题：`PREFIX=/` 与相对路径 fail-closed（刻意保守）；`remove_unit` 仍按单元名（票面只点名 PM2 应用与目录）
- 复验建议（qa）：临时实例（`main` 即可）→ `--uninstall`（不带 `--keep`）→ 断言宿主 `nanobot-tts` 仍在、8081 健康、19 个既有 PM2 应用与 `dump.pm2` 不变；再跑 `--keep tts` 对照；可加 prefix 内 TTS 正向用例（本栈 TTS 照删）；送测单 964 待 owner 登录禅道补描述（新 sha R4 `140f9cd8…` / 8,858,756,181 B）
- QA: full

## Worker Report

tests: bash packaging/tests/install-stack.test.sh -> PASS=400 FAIL=0（基线 385，新增 11a/11b/11c/11d 共 15 条）；bash packaging/tests/delivery.test.sh -> PASS=40 FAIL=0；bash packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2 -> OK（顶层 35 / main 3 / voice 3）
tdd: 入口 packaging/tests/install-stack.test.sh；先加 11a/11b/11c 后运行得 FAIL host tts preserve message / host tts app not deleted / host tts dir kept / host stt 同三条（宿主 tts 与 stt 被删、目录被 purge、无保留文案），修复后全绿；最终 400/0，install-stack.sh 行数守卫 1998 <= 2000
design-delta: n/a（票面 Design 为 n/a）

## Outcome

MR !32 merged by merge-butler at 0cbb707; tests: bash packaging/tests/install-stack.test.sh PASS
