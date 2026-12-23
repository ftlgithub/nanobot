# 08: 交付包重出 R3（07 卸载停网关修复 + 08 交付文档 + 扩展 zip 换新）

**What to build:** 12-23 已经出过两版交付包：R1（09:44，`ddef62b6…`，会话隔离重出）与 R2（10:24，`02b904d3…`，补 extras 的 `installed.json` 修复）。之后又合入两笔会影响交付内容的改动——安装器 07（卸载必须先停掉本栈网关、停不掉要非零退出，并新增被 source 的 `install-stack-gateway-stop.sh`）与交付文档 08（《测试验收指南》新增 4.2「已装组件先只读对账再决定是否重装」、《交付说明》《语音交付说明》同步）。本票以 07 合并后的 `sync/v0.4.2` head 为准重出第三版：刷新交付目录的脚本与文档、重算三级 `SHA256SUMS`、重打外层 `nanobot-delivery-v0.4.2.tar.gz` 并记下新 sha/大小；随后由 qa 用它更新送测单 964、替换 Kylin 上的交付目录并做真机复验（重点是「卸载不再留孤儿网关」这个场景）。本轮 `main/` 三个离线包与 TTS/ASR 两个包不重建（源码无改动，先证明再沿用），但 **`voice/dct-nanobot.zip` 必须换新**：交付包里那份还是 12-10 的构建（`9b2b4ba1…`、102,639,135 B、121 条目），包内 `listSessions` 无参、`user_id=` 出现 0 次，等于扩展侧没带用户隔离；含隔离 01–03 的新包由 chrome-extension `user-session-isolation/04` 从 `main` 重新构建产出。换包同时要更新 `packaging/docs/语音交付说明.md` 的 sha 与大小、`packaging/docs/交付说明.md` 的大小，再由 `build-delivery.sh` 重算 `voice/SHA256SUMS` 与顶层清单（不手工改清单、不手工往交付目录补拷）。

**Blocked by:** 07

**外部前置（跨仓，`ticket.sh` 解析不了，故不写进 `Blocked by`）：** chrome-extension `.scratch/user-session-isolation/issues/04-rebuild-release-zip.md` 必须已 `done`，且它交接里的新 zip sha256 与 `dct-nanobot/dist/dct-nanobot.zip` 实测一致——本票第一阶段第一件事就核对，不满足即置 `hold` 上报（理由：blocker 解析只在同一票目录内按编号或标题匹配，把跨仓路径写进 `Blocked by` 会让本票永远不可领取）。

**Surface:** backend

**Design:** n/a

**模块:** `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（交付目录）、`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（外层包）、`voice/dct-nanobot.zip`（换新）、`packaging/docs/语音交付说明.md`、`packaging/docs/交付说明.md`、`packaging/build-delivery.sh`（装配）、送测单 964（Orca item）、Kylin `192.168.12.26:/root/nanobot-delivery-v0.4.2`

**测试 seam:** `packaging/build-delivery.sh --check`（三级 `SHA256SUMS`，预期顶层 34 → 35、main 3、voice 3）、`bash packaging/tests/delivery.test.sh`（当前 head 40 条）、`unzip -p voice/dct-nanobot.zip content/session-api.js | grep -c 'user_id='`、Kylin 真机「装一个临时实例 → 卸载 → 进程与端口都消失」场景

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-delivery-recut-v0.4.2

> ✅
**Status:** review-approved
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

- [ ] **送测单 964**：用新 sha/字节数更新描述字段（只改描述、不改其它字段），更新后回读贴进交接。
- [ ] **Kylin 上传替换**：旧目录 `mv` 成 `/root/nanobot-delivery-v0.4.2.prev-20261223-r3`、旧外层包改名 `.prev-20261223-r2`（`02b904d3…`）保留作回滚点；上传新包到 `/root/nanobot-delivery-v0.4.2.tar.gz` 并解出同名目录，`sha256sum -c` 与交付内 `--check` 级校验全通过；上传包与目录测完不删。
- [ ] **真机复验·卸载孤儿网关（本轮核心）**：在 Kylin 上装一个**临时实例**（独立 `--prefix`/`--data-dir`/端口，不影响既有 19 个 PM2 应用与 8765/18790），启动网关后确认宿进程与端口归属，再执行卸载：断言进程消失、端口释放、目录删除干净、卸载返回 0；反向用例也要过——把端口占住再卸载，必须**非零退出且保留目录**，不得打印「什么都没做」还返回成功。证据留卸载日志与 `ss -ltnp`/`ps` 前后对照。
- [ ] **真机复验·交付包内的扩展 zip**：静态核对 `/root/nanobot-delivery-v0.4.2/voice/dct-nanobot.zip`：`content/session-api.js` 里 `listSessions` 带 `?user_id=`、`content/session-cache.js` 把 userId 透传给列表调用、`content/content.js` 的列表调用带当前用户（`grep -c 'user_id='` 应 ≥1，旧包为 0），且 sha 与本票第一阶段记录的新 zip 一致；条件允许时用解压后的未打包扩展连真实网关，两个账号各建会话验证列表互不可见（否则引用 chrome-extension `user-session-isolation/03` 的既有 e2e 证据 + 本次静态断言，并在交接写明是引用而非重跑）。
- [ ] **既有功能冒烟**：会话隔离（两个 `user_id` 互不可见）、删除清映射、无 `user_id` 的 WebUI 正常、extras 安装与 `installed.json` 版本可读；TTS/ASR **不重装**（这两个包没变），若怀疑版本先按交付包《测试验收指南》4.2 做只读对账再决定。
- [ ] **不回归与红线**：19 个既有 PM2 应用全 `online` 且名称/路径不变；不执行 `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`；`sha256sum /root/.pm2/dump.pm2` 前后一致（基线 `47668735…`）；18790/8765/8081/9100 正常；`df -h` 前后记录。
- [ ] **证据与结论**：新建证据目录（Kylin `/root/qa-evidence-<ts>-r3/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-r3-<sha前缀>/`），含上传与校验日志、卸载两种场景、冒烟输出、PM2/dump 对照；结论与回滚方法写进交接。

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

- 阶段：spec → dev（第一阶段）→ qa（第二阶段）
- 由来：owner 2026-12-23 决定「07 合并后统一重出一版交付包，把 07 修复 + 08 文档一起带上，用新 sha 更新送测单 964 与 Kylin」；同日 owner 又发现交付包里的 `voice/dct-nanobot.zip` 是 12-10 旧构建（不含用户隔离），要求一并换新，故本票同时承担换包与文档 sha/大小更新。
- 上游：chrome-extension `.scratch/user-session-isolation/issues/04-rebuild-release-zip.md`（新 zip 的 sha/大小/条目数与 `user_id=` 断言）。
- 轮次：12-23 第 3 版（R1 `ddef62b6…` 09:44、R2 `02b904d3…` 10:24、R3 本票）。第 1、2 版的产物与证据都在 `/Users/ftl/.qa-nanobot-imc06-build/`，保留不动。
- 为什么 `main/` 不重建：07 改的是 `packaging/install-stack.sh` 与新增的 `packaging/install-stack-gateway-stop.sh`（交付根目录脚本，随 `build-delivery.sh` 装配），08 只改 `packaging/docs/` 与 `packaging/tests/`；`nanobot/` 源码自 `fa4dfb0ae` 起零改动，因此 wheel 与三包 sha 应保持不变。
- 上一版的重出票 `user-session-isolation/05` 与本票同为「刷新交付目录 + 校验 + 外层包」；差别是本轮多一个必须进包的新脚本（`install-stack-gateway-stop.sh`）、一次扩展 zip 换包（连带两份文档的 sha/大小）和一次真机卸载场景复验。
- 需要对方：dev 只做第一阶段并在交接写明新 sha；qa 做第二阶段；不要把两段混在一次执行里。dev 开工时若 chrome-extension `04` 还没 `done`，停票 `hold` 上报，不要用旧 zip 凑一版。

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

## 交接（review → qa）

- 阶段：review → qa（第一阶段交付包 R3 评审通过，交 QA 执行第二阶段 964 + Kylin 真机复验；review 侧不合并）
- MR：GitHub PR #32，head `c0487a35f` / base `sync/v0.4.2`；仓库侧唯一有效改动 `packaging/docs/语音交付说明.md:11` 的 zip sha `9b2b4ba1…` → `b2690dad…`（PR 分支票面旧版按 `scratch-ticket` 取 main 版，由 merge-butler 归一）
- 结论：首评 **APPROVE（建议）**，第一阶段 9/9 验收通过；GitHub review `6476130838`（COMMENTED @ head，0 inline/0 未解决线程），无 CI、MERGEABLE/CLEAN、`review-gate.sh` pass
- 独立复核：`build-delivery.sh --check` 顶层 35 / main 3 / voice 3；`voice/dct-nanobot.zip` 实测 `b2690dad…` / 102,639,334 B / 121 条目、`user_id=`=1，与 chrome-extension 04 交接及 `dct-nanobot/dist/dct-nanobot.zip` 逐字节一致；外层包 `f90b7e67…` / 8,858,756,034 B / 45 条目，`.sha256` OK、两版 `.prev-*` 保留；隔离 worktree `delivery.test.sh` 40/0
- 遗留不阻塞：`delivery.test.sh` 未钉住语音说明中的 zip sha（反证改回旧值仍 40/0，靠 `--check` 顶层文档哈希 + 三方比对兜底）；票面第 33 行「不含外层目录名」与实际 45 条目自 `nanobot-delivery-v0.4.2/` 起相左，以 dev 交接第 89 行为准
- QA: full（第二阶段含 964 更新与 Kylin 真机卸载/扩展 zip 复验）

## Review Digest
- 改动面：仓库侧 1 文件 +1/−1（`packaging/docs/语音交付说明.md:11`）+ 票面旧版 1 文件 +33/−10；PR #32 head `c0487a35f` / base `sync/v0.4.2`
- 风险点：仅文档 sha 一行入仓，交付目录/外层包在仓外，需 QA 按新 sha 替换 Kylin 与送测单 964
- 证据：`--check` 35/3/3、zip `b2690dad…` 三方一致、外层 `f90b7e67…` 45 条目、隔离 worktree `delivery.test.sh` 40/0、0 未解决线程
- 建议先测：Kylin 临时实例「停网关后卸载 rc=0」与「端口占住卸载非零保留目录」两侧；`voice/dct-nanobot.zip` 静态 `user_id=` 与 sha
- 已知未覆盖：`delivery.test.sh` 无语音说明 zip sha 断言；第二阶段真机操作不在 PR 内
- 建议结论：APPROVE（建议），GitHub PR #32 review `6476130838`
- QA 建议：full（第二阶段含 964 + Kylin 真机卸载复验）

## Worker Report

tests: delivery.test.sh 40/0；install-stack.test.sh 385/0；extras-installer.test.sh 7/0；model-e2e.test.sh 49/0（1 skip，缺 `NANOBOT_E2E_PYTHON`）；`build-delivery.sh --check` 顶层 35 / main 3 / voice 3 全通过
tdd: 红→绿按票面 seam：刷新前 `build-delivery.sh --check` 报「缺少必需文件：install-stack-gateway-stop.sh」、旧 `语音交付说明.md` 的 zip sha `9b2b4ba1…` 与新 zip `b2690dad…` 不符；改后 `--check` 顶层 35/main 3/voice 3 通过，文档 sha == `voice/SHA256SUMS` == zip 实测，`delivery.test.sh` 40/40
design-delta: n/a（票面 `**Design:**` 为 n/a）
