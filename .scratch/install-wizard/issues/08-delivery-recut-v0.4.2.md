# 08: 交付包重出 R3（带上 07 卸载停网关修复 + 08 交付文档）

**What to build:** 12-23 已经出过两版交付包：R1（09:44，`ddef62b6…`，会话隔离重出）与 R2（10:24，`02b904d3…`，补 extras 的 `installed.json` 修复）。之后又合入两笔会影响交付内容的改动——安装器 07（卸载必须先停掉本栈网关、停不掉要非零退出，并新增被 source 的 `install-stack-gateway-stop.sh`）与交付文档 08（《测试验收指南》新增 4.2「已装组件先只读对账再决定是否重装」、《交付说明》《语音交付说明》同步）。本票以 07 合并后的 `sync/v0.4.2` head 为准重出第三版：刷新交付目录的脚本与文档、重算三级 `SHA256SUMS`、重打外层 `nanobot-delivery-v0.4.2.tar.gz` 并记下新 sha/大小；随后由 qa 用它更新送测单 964、替换 Kylin 上的交付目录并做真机复验（重点是「卸载不再留孤儿网关」这个场景）。`main/` 三个离线包与 `voice/` 三个包本轮不重建（源码无改动，先证明再沿用），语音侧不重装。

**Blocked by:** 07

**Surface:** backend

**Design:** n/a

**模块:** `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（交付目录）、`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（外层包）、`packaging/build-delivery.sh`（装配）、送测单 964（Orca item）、Kylin `192.168.12.26:/root/nanobot-delivery-v0.4.2`

**测试 seam:** `packaging/build-delivery.sh --check`（三级 `SHA256SUMS`，预期顶层 34 → 35、main 3、voice 3）、`bash packaging/tests/delivery.test.sh`（当前 head 40 条）、Kylin 真机「装一个临时实例 → 卸载 → 进程与端口都消失」场景

> 🔵
**Status:** ready-for-agent

**MR:**

## 第一阶段：重出交付包（本仓构建，交付执行人）

- [ ] **基线记录**：写清 07 合并后的 `sync/v0.4.2` head（`git rev-parse --short`）、07 的 head 与 PR/MR 号、08 的合并点（`170a38892`，MR !30）；记下重出前的旧包：外层 `02b904d3…`（8,858,758,917 B，10:24）、`.prev-05` = `ddef62b6…`（8,858,758,744 B，09:44）；交付目录 `main/` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`、`voice/` = `3bb77712…`/`a7f4b417…`/`9b2b4ba1…`，顶层 `SHA256SUMS` 34 条。
- [ ] **先证明 `main/` 不需重建**（不是假设）：离线包内的 wheel 来自 `nanobot/` 源码，构建期记录为 `_build_commit.txt = fa4dfb0ae`；确认自该 commit 起 `nanobot/` 树零改动：`git log --oneline fa4dfb0ae..HEAD -- nanobot/`（应为空）与 `git diff --stat fa4dfb0ae..HEAD -- nanobot/`（应为空）。若结果非空，**停票置 `hold`** 并在交接写清差异与「需要重建哪几个包」，不要带着旧 wheel 出包。本轮 07/08 的改动只落在 `packaging/`（安装器脚本与文档），不进 wheel。
- [ ] **刷新交付目录**（不重建包、不换源）：`packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`；该脚本默认从 `--out` 自身取 `main/`、`voice/` 产物，因此三包原样保留、只刷新根目录脚本/WebUI/文档与三级清单。**不要**在 `packaging/build/` 下构建，那里的 `nanobot-delivery-v0.4.2` 是旧混合态，仅作参照。
- [ ] **逐项确认新内容真的进了交付目录**（`grep` 关键行留证）：根目录出现 `install-stack-gateway-stop.sh` 且 `install-stack.sh` 已改为调用停止链、`purge_files` 前有端口门禁；`测试验收指南.zh-CN.md` 含 4.2 节标题与 `sha256sum -c`、`tar -xOzf`、`无需重装` 等关键句；`交付说明.md`「校验」小节含 4.2 指引；`voice/语音交付说明.md` 含重装前先对账一段。
- [ ] **校验**：`packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 全通，输出条目数符合预期（顶层 35 = 34 + `install-stack-gateway-stop.sh`，`main/` 3、`voice/` 3）；`main/`、`voice/` 的 sha 与重出前一致（未重建的证明）；`bash packaging/tests/delivery.test.sh` 全绿（合并后的 head 应为 **40 条**，含 `user-session-isolation/07` 的 docs sha 断言与 08 的对账章节断言；07 自己分支上看到的是 39 条，因为它的基线早于这两笔，别把 39 当基准）；注意它用临时交付目录跑 `build-delivery.sh`，耗时与磁盘按 8.8G 量级预留。
- [ ] **重打外层包**：把新目录打成 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（沿用上次的打包口径，目录条目从交付目录根开始、不含外层目录名；先删 `.DS_Store`/`__pycache__`），把旧外层包改名保留为 `nanobot-delivery-v0.4.2.tar.gz.prev-20261223-2`（`02b904d3…`），`.prev-05`（`ddef62b6…`）一并保留；新 `sha256` 与字节数写入同名 `.sha256` 并回填票面交接。旧包与新包并存，**都不删**——清理留待 owner 拍板。
- [ ] **留存**：`/Users/ftl/.qa-nanobot-imc06-build/` 下的交付目录、新外层包、两个 `.prev-*` 全部保留；记录打包前后 `df -h`。
- [ ] **交回发布**：在交接写明新 sha/字节数、条目数、三级清单计数、`main/`+`voice/` sha 未变的对照、四个关键文件的 `grep` 结果，并注明「第二阶段（964 + Kylin）由 qa 执行」。**dev 不要 ssh 真机、不要动 964**。

## 第二阶段：发布与真机复验（qa 执行，dev 完成后由 chief 派工）

- [ ] **送测单 964**：用新 sha/字节数更新描述字段（只改描述、不改其它字段），更新后回读贴进交接。
- [ ] **Kylin 上传替换**：旧目录 `mv` 成 `/root/nanobot-delivery-v0.4.2.prev-20261223-r3`、旧外层包改名 `.prev-20261223-r2`（`02b904d3…`）保留作回滚点；上传新包到 `/root/nanobot-delivery-v0.4.2.tar.gz` 并解出同名目录，`sha256sum -c` 与交付内 `--check` 级校验全通过；上传包与目录测完不删。
- [ ] **真机复验·卸载孤儿网关（本轮核心）**：在 Kylin 上装一个**临时实例**（独立 `--prefix`/`--data-dir`/端口，不影响既有 19 个 PM2 应用与 8765/18790），启动网关后确认宿进程与端口归属，再执行卸载：断言进程消失、端口释放、目录删除干净、卸载返回 0；反向用例也要过——把端口占住再卸载，必须**非零退出且保留目录**，不得打印「什么都没做」还返回成功。证据留卸载日志与 `ss -ltnp`/`ps` 前后对照。
- [ ] **既有功能冒烟**：会话隔离（两个 `user_id` 互不可见）、删除清映射、无 `user_id` 的 WebUI 正常、extras 安装与 `installed.json` 版本可读；语音侧**不重装**（`voice/` 未变），若怀疑版本先按交付包《测试验收指南》4.2 做只读对账再决定。
- [ ] **不回归与红线**：19 个既有 PM2 应用全 `online` 且名称/路径不变；不执行 `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`；`sha256sum /root/.pm2/dump.pm2` 前后一致（基线 `47668735…`）；18790/8765/8081/9100 正常；`df -h` 前后记录。
- [ ] **证据与结论**：新建证据目录（Kylin `/root/qa-evidence-<ts>-r3/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-r3-<sha前缀>/`），含上传与校验日志、卸载两种场景、冒烟输出、PM2/dump 对照；结论与回滚方法写进交接。

**Part of:** n/a（跨 spec 的发布执行票：`install-wizard/07` 修复 + `user-session-isolation/08` 文档；上一版重出见 `user-session-isolation/05`）

## Out of Scope

- 重建 `main/` 三个离线包与 `voice/` 三个包（除非第一阶段的源码证明为假，此时停票上报，不在本票里自行重建）。
- TTS/ASR 的安装、重装或升级（`voice/` 未变；版本判断走《测试验收指南》4.2 只读对账）。
- 产品代码与安装器逻辑改动（分别属 `install-wizard/07` 与 `user-session-isolation/08`，本票只装配与发布）。
- 删除任何旧包/旧目录（`ddef62b6…`、`02b904d3…`、`*.prev-*` 全部保留，等 owner 拍板）。
- 送测单 964 的其他字段、Kylin 上 19 个既有 PM2 应用与网关组件的任何改动。

## 风险

- 交付目录 8.8G、外层包 8.8G：刷新用 `cp -c`/reflink 可秒级，但重打 tar.gz 与 `delivery.test.sh` 的临时交付目录都要磁盘与时间，先 `df -h` 记录，别在 Kylin 上打包。
- `build-delivery.sh` 默认 `--artifacts` 读 `--out` 自身：如果误用了 `packaging/build/` 的旧混合态目录当 `--out`，会把上一次的 `install-stack.sh` 当新版一起打包；本票固定用 `.qa-nanobot-imc06-build/` 这份。
- 07 新增 `install-stack-gateway-stop.sh` 后，顶层清单条目从 34 变 35；若 `--check` 仍报 34 条或缺少该文件，说明 07 的装配改动没进 head（或没合全），停下来查，不要手工补拷。
- 外层包「可复现」不是本票要求，但要把打包命令与条目数写进交接，方便下轮比对；只比 sha 不比命令会让下一个人无法复现差异。
- 真机复验是唯一会碰 Kylin 的环节，qa 要按「自建临时实例」方式做卸载场景，**不要拿现场在用的实例做卸载试验**。

## 交接

- 阶段：spec → dev（第一阶段）→ qa（第二阶段）
- 由来：owner 2026-12-23 决定「07 合并后统一重出一版交付包，把 07 修复 + 08 文档一起带上，用新 sha 更新送测单 964 与 Kylin」。
- 轮次：12-23 第 3 版（R1 `ddef62b6…` 09:44、R2 `02b904d3…` 10:24、R3 本票）。第 1、2 版的产物与证据都在 `/Users/ftl/.qa-nanobot-imc06-build/`，保留不动。
- 为什么 `main/` 不重建：07 改的是 `packaging/install-stack.sh` 与新增的 `packaging/install-stack-gateway-stop.sh`（交付根目录脚本，随 `build-delivery.sh` 装配），08 只改 `packaging/docs/` 与 `packaging/tests/`；`nanobot/` 源码自 `fa4dfb0ae` 起零改动，因此 wheel 与三包 sha 应保持不变。
- 上一版的重出票 `user-session-isolation/05` 与本票同为「刷新交付目录 + 校验 + 外层包」；差别是本轮多一个必须进包的新脚本（`install-stack-gateway-stop.sh`）和一次真机卸载场景复验。
- 需要对方：dev 只做第一阶段并在交接写明新 sha；qa 做第二阶段；不要把两段混在一次执行里。
