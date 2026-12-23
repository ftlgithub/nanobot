# 08: 交付文档补「已装组件先只读对账、再决定是否重装」

**What to build:** 交付文档里现在没有任何地方告诉测试人员：当真机上已装的某个组件（TTS/ASR、extras、或整个主包）看起来"不是本轮交付包的版本"时，应该先用只读对账证明它到底是不是，再决定要不要重装。结果是这类"看起来落后"的判断只能靠人回忆进程有没有重启、这轮发布装了哪几个组件，而 12 月就有一次真机复验因此差点按"落后两轮"重装（对账后 20730 个 TTS 文件与 9 个 ASR 文件全部与交付包一致，本来就是同一构建，重装纯属白做）。本票要在《测试验收指南》《交付说明》《语音交付说明》里补上这段可照着做的流程，并加一条文档断言防止它被后续改动悄悄删掉：校验交付包内对应清单 → 把已装目录与包内成员逐文件比哈希（流式读 tar，不落盘解包）→ 三条同时成立就算同版本、记录结论收口、不重装 → 不一致才停旧、备份成 `.prev-*`、解最终包重装并冒烟。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/docs/测试验收指南.zh-CN.md`、`packaging/docs/交付说明.md`、`packaging/docs/语音交付说明.md`、`packaging/tests/delivery.test.sh`

**测试 seam:** `bash packaging/tests/delivery.test.sh`（既有用例已用临时交付目录跑 `build-delivery.sh` 并断言 docs 源同步与"无内部痕迹"；新增一条断言解析验收指南正文即可，不需要新 harness）

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-version-reconcile-before-reinstall

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/30

- [x] 《测试验收指南.zh-CN.md》新增一节「已装组件与交付包是否同版本：先对账再重装」（接在 4.1 之后，编号 4.2），内容必须可照做：
      - **触发条件**：复验/升级/重装前，只要"看起来不是本轮交付包版本"（进程没重启、本轮只装了部分组件、`/opt` 目录时间早于交付目录……）就先对账，不凭推断。
      - **第一步·校验清单**：进交付目录对应子目录（如 `voice/`、`main/`）跑 `sha256sum -c SHA256SUMS`（macOS `shasum -a 256 -c`），清单是唯一真值，不以目录时间或进程启动时间为依据。
      - **第二步·逐文件对账**：对已装目录里每个文件算哈希，与包内同名成员比对，示例给出不落盘解包的写法（`tar -xOzf <包> <成员> | sha256sum` 对比 `<已装路径>/<成员>`），并明确排除 `__pycache__/`、`*.pyc`、`logs/`、`cache/` 以及服务运行期自写的文件，说明为什么要排除。
      - **第三步·判定**：三条同时成立才算"同版本"——① 包内顶层目录名与已装目录名相同；② 非运行时文件逐个哈希全等（数量与每项都等，`missing/extra/hash_diff` 都为 0）；③ 关键文件哈希一致（TTS：`ecosystem.tts.config.js`、`BUILD-INFO.txt`；ASR：`start-asr.sh`、`INSTALL.md`）。
      - **两种结局**：同版本 → 把比对结果写进报告/证据、说明无需重装，收口；不同版本 → 先停旧服务、旧目录 `mv` 成 `*.prev-*` 保留、解最终包、按《语音交付说明》装回并冒烟，失败可按 `.prev-*` 回滚。
- [x] 《交付说明.md》的「校验」小节补 3 行以内的指引：各子目录 `SHA256SUMS` 是版本真值；怀疑已装组件与交付包不一致时，按《测试验收指南》4.2 先做只读对账再重装，不要仅凭目录时间或进程启动时间判断。
- [x] 《语音交付说明.md》（`voice/` 目录那份）补一小段：TTS/ASR 重装前先对账，列出该包的三条判据（顶层目录名、非运行时文件哈希、`ecosystem.tts.config.js`/`BUILD-INFO.txt`/`start-asr.sh`/`INSTALL.md`），并说明 `install-voice.sh` 装回后按文末「验证」小节冒烟。
- [x] 三份文档都**不得出现内部痕迹**：不写机器绝对路径、内网 IP、票号、`.scratch/`、`packaging/` 之类；复验案例只写可公开的事实（例如"一次真机复验中该包 20730 个文件与 9 个文件逐文件全等，判定为同构建、无需重装"）。
- [x] `packaging/tests/delivery.test.sh` 新增一条断言：验收指南含该节标题与两个关键命令（`sha256sum -c` 或 `shasum -a 256 -c`、`tar -xOzf`），且含"排除/运行时产物"与"同版本/无需重装"的表述，防止后续被删或退化成空标题；断言风格与既有 `check "..."` 一致。
- [x] `bash packaging/tests/delivery.test.sh` 全绿（现有 36 条 + 新增），`delivery docs and guide contain no internal traces` 必须仍绿；如涉及 `build-delivery.sh` 的 docs 清单则一并确认源同步断言通过。
- [x] 只改文档与测试：不碰 `install-stack.sh`/`install-voice.sh`/产品代码，不重打交付包，不改任何真机。

**Part of:** `.scratch/user-session-isolation/spec.md`（06/07 同一批交付文档跟进）

## Out of Scope

- 把对账脚本打包进交付物（本票只写流程与命令；脚本属现场临时工具，不进交付目录）。
- 修改 `install-stack.sh --check`/安装向导的检测逻辑，让它自动判断组件版本。
- 重新生成或替换交付包、刷新任何真机上的交付目录。
- 06/07 已覆盖的「extras 版本来源」与「docs 表 sha 断言」。

## 风险

- `delivery.test.sh` 现有断言 `delivery docs and guide contain no internal traces` 用一个较宽的正则（含 `/Users/`、`192.168.`、票号、`.scratch/`、`packaging/`、`/root/dct-ai` 等）：写案例时任何一句带路径或网段都会把它打红，先按正则自检再提交。
- 三份文档是**源**（`packaging/docs/*`），交付目录里的同名文件由 `build-delivery.sh` 拷贝；直接改交付目录会被下一次刷新覆盖，也会触发"源同步"断言失败。
- 与 07（同为交付文档/断言、`review-approved` 待验收）在 `delivery.test.sh` 上有相邻改动：07 动的是 sha 断言，本票新增的是另一条 `check`，提交前 rebase 一次并跑全量，避免覆盖对方的断言。
- 论证要留在正文里（为什么不能凭进程启动时间判断），否则下一个人只会看到一堆命令而不知道何时该用。

## Review Digest
- 改动面：3 文档 + `delivery.test.sh`（4 文件 +72/−0）；指南新增 4.2「先对账再重装」+ 1 条同风格断言
- 风险点：4.2 全量逐文件对账示例每成员单独 `tar -xOzf`（7.8G 语音包单次 29.4s，20730 成员不可照抄，已记建议修）
- 证据：独立 worktree `delivery.test.sh` 40/0、`install-stack.test.sh` 344/0；反证改标题→39/1；合成 tarball 一致/篡改/删除/多余均与文档吻合
- 门禁：PR #30 head `b5795530c`，REST review `6473275472` COMMENTED；0 未解决线程、MERGEABLE/CLEAN、无 CI
- 建议先测：真机按 4.2 做一次只读对账（含运行期自写文件排除），确认同版本不重装流程与证据记录
- 已知未覆盖：单遍全量对账脚本未入交付（Out of Scope），按文档示例手工执行耗时
- QA 建议：full（非测试 3 文件 +70 行 > T0，涉及现场重装决策面）

## 交接

- 阶段：review → qa
- 结论：APPROVE（建议）；PR #30 head `b5795530c`，REST review `6473275472` COMMENTED @ head
- 验收：8/8 逐条核对通过；三份文档无内部痕迹；新增 `check` 反证承重；docs 源同步绿
- 建议修（不阻塞）：4.2 示例逐成员 `tar -xOzf` 对 7.8G/20730 文件语音包耗时数天，建议后续改单遍流式比对脚本
- 小问题：《语音交付说明》第 3 项「三条同时成立」措辞易与列表 1–3 混淆
- QA: full

## Worker Report

tests: `bash packaging/tests/delivery.test.sh` PASS=40 FAIL=0；`bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0
tdd: seam=`packaging/tests/delivery.test.sh`；先加 check → 红（4.2 标题未命中，PASS=36 FAIL=1），补 docs → 绿（PASS=37 FAIL=0），rebase 后全量 PASS=40 FAIL=0；4.2 对账命令另在临时 tarball 实跑：一致且含运行时日志改写时输出为空，篡改/删除/多余分别输出 hash_diff/missing/extra
design-delta: n/a（票面 Design 为 n/a；逐项通过：4.2 紧接 4.1、交付说明指引 3 行内、语音说明四条关键文件齐全、三份文档无内部痕迹、新增一条同风格 check、全绿、只改文档与测试）

## QA Evidence

- run `1798000597` · head `b5795530c` · 2026-12-23（full，预算 3600s，elapsed ≈900s）
- **结论：** PASS_WITH_RISK (full) **8/8** → ready-to-merge
- **范围：** full（隔离 worktree `/Users/ftl/.qa-nanobot-usi08-b5795530c`；基线 `7ae32dd06`；真实合并 `e93bc16f6` / tree `df5065f1d`，与 merge-tree 一致）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 验收指南 4.2 节（紧接 4.1）：触发条件 / 清单 / 逐文件+排除理由 / 三判据 / 两种结局 | ✅ | 4.2 位于 4.1 与 5 之间，5 子项齐备 |
| 2 | 交付说明「校验」小节 ≤3 行指引 | ✅ | 1 段 +2 行，指向 4.2、点明别凭目录/进程时间 |
| 3 | 语音说明补四条关键文件 + `install-voice.sh` 装回后按「验证」冒烟 | ✅ | 新增「重装前先对账」介于「安装顺序」与「验证」之间 |
| 4 | 三份文档无内部痕迹 | ✅ | `no internal traces` ok；手工复核无 `/Users/`、内网 IP、票号、`.scratch/`、`packaging/` |
| 5 | 新增一条同风格 `check`，6 个子断言 | ✅ | +2 行；6 个子断言逐个反证均恰 1 红 |
| 6 | `delivery.test.sh` 全绿 + no-traces + docs 源同步 | ✅ | head 40/0、合并树 40/0、三份 docs 源同步各 ok |
| 7 | 只改文档与测试，不碰安装脚本/产品代码/交付包 | ✅ | 4 文件 +72−0 |
| 8 | 论证留在正文（为何不认目录时间/进程启动时间） | ✅ | 4.2 首段：`tar` 保留 mtime、不重启不刷新目录时间 |

- 断言承重（`counter-evidence.sh` 7/7）：改标题 / `tar -xOzf` 占位 / 删 `shasum -a 256 -c` 行 / 去「运行时产物」/ 去「无需重装」各 **39/1**（唯一红=新 check）；调换「两种结局」顺序 **40/0**（钉内容不钉顺序）；植入 `/Users/…` **39/1**（红在 no-traces = 守卫罩住新增小节）
- 文档可照做实测（`doc-procedure-probe.sh` 11/11）：4.2 命令块逐字跑合成包——同版本空输出、篡改 `hash_diff`、删文件 `missing`、多文件 `extra`、`logs/`+`cache/`+`__pycache__`+`*.pyc` 全排除、顶层目录名不同 → 全 missing、改 `BUILD-INFO.txt` → `hash_diff`；macOS `shasum -a 256` 版同样空输出
- 真包实测：真 ASR 包（9 个非目录成员）对账空输出 → 篡改 `start-asr.sh` 现形 → 还原复空，`start-asr.sh`/`INSTALL.md` 哈希与包内一致；真实交付三级 `SHA256SUMS`（`voice` 3/3、`main` 3/3、顶层全 OK）用文档第一步命令原样通过；四个关键文件在真包顶层确实存在
- 门禁：PR #30 REST open / mergeable / clean / head 一致 / 0 inline / 0 issue comment / statuses 0（无 CI）；base `7ae32dd06` 已含 07 的 sha 断言，无相邻冲突
- 证据目录：`~/.orca/bots/qa-butler/evidence/qa-nb-usi08-b5795530c/`（`SUMMARY.md` 全文、`head|base|merge-delivery.log`、`counter-evidence.sh`+`cp-*.log`、`doc-procedure-probe.sh`、`real-package-probe.sh`、`tier-suggest.txt`、`tier-budget.log`、`pr30.diff`）

**遗留风险：** 无 P0/P1。**P2（建议修）** 4.2 逐成员 `tar -xOzf` 对真 TTS 包不可行：`tar` 取单个成员也要读完 8.4 GB gzip（实测列目录 33.3s、首成员 36.5s、末成员 34.6s，与位置无关 ≈35s/次），20 730 成员 ≈ 8 天，恰是本票动机案例；建议补单遍流式比对写法或至少标耗时量级，否则现场可能跑到一半放弃又回到凭感觉重装。P3×3：①第一步 `cd …/voice` 后第二步 `PKG=nanobot-delivery-v0.4.2/voice/…` 仍是相对父目录路径，照抄会找不到包；②交付目录现存三份 docs 是 12-23 10:19 旧构建、不含 4.2（Out of Scope 不重打包，合并后需再出包才对测试人员可见）；③仓库无 CI，可合并性以 merge-tree + 真实合并替代。

## Outcome

MR !30 merged by merge-butler at 170a388; tests: bash packaging/tests/install-stack.test.sh PASS
