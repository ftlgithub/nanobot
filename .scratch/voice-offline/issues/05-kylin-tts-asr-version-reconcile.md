# 05: Kylin TTS/ASR 与最终交付包版本对账（不一致才重装）

**What to build:** 12-23 的发布只把 Kylin 的交付目录换成最终包、装了 main+extras 并复验了网关与会话隔离，TTS（`/opt` 上 PM2 `nanobot-tts`，8081）与 ASR（docker 容器 `qwen3-asr`，9100）仍然是 12-21 的旧进程，没被这次发布碰过。本票先做**纯只读对账**：把 `/opt` 上两个已装目录的文件指纹与最终交付包 `voice/SHA256SUMS` 指向的两个 tar.gz 逐个比，判定「在跑的就是交付版本」还是「不是」。一致时票面直接记录比对方法与结论、说明无需重装，收口；不一致时才进入重装（停旧 → 旧目录 `mv` 保留 → 解最终包 → `install-voice.sh` 装回 → 冒烟），并同样保证 19 个既有 PM2 应用与 `dump.pm2` 前后不变、上传包与备份都留着。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** n/a（真机执行与证据；若对账过程中发现脚本缺陷，回对应票或拆新票）

**测试 seam:** 真机（Kylin 192.168.12.26，`ssh kylin11`）：`tar -xOzf … | sha256sum` 与已装目录逐文件比对 + `pm2 jlist`/`sha256sum /root/.pm2/dump.pm2`/`ss -ltnp`/`mx-smi` 前后对照（仅在需要重装时）

**Assignee:** @qa

> 🔵
**Status:** ready-for-agent

**MR:** n/a（交付复验票，无代码改动）

## 第一阶段：只读对账（必做，做完即可收口）

- [ ] 记录前态：`/opt/nanobot-tts-*`、`/opt/nanobot-asr-*` 的目录名与 mtime；`pm2 describe nanobot-tts` 的 `script path`；`docker inspect qwen3-asr` 的镜像与创建时间；`ss -ltnp` 的 8081/9100；`mx-smi` 显存占用；`pm2 jlist` 与 `sha256sum /root/.pm2/dump.pm2`（基线 `47668735…`）。全部写进票面「交接」。
- [ ] 校验交付侧：以 `/root/nanobot-delivery-v0.4.2/voice/SHA256SUMS` 为**唯一真值**，现场 `cd /root/nanobot-delivery-v0.4.2/voice && sha256sum -c SHA256SUMS` 必须全通过；票面不写死 sha（完整值由执行人记进证据）。
- [ ] 比对方法（只读，不落盘解包）：对已装目录里的每个文件算 `sha256sum`，与 tar 内同名成员的流出哈希逐一对照，例如
      `tar -xOzf <tarball> <member> | sha256sum` 对比 `<已装路径>/<member>`，
      写成一段可重跑的脚本（`find <dir> -type f` + 排除运行时产物）并把脚本与输出留档。
- [ ] 排除项要在票面写清并固定：`__pycache__/`、`*.pyc`、`logs/`、`cache/`、以及服务自身运行期写入的文件（例如 TTS 的图缓存、ASR 的下载/临时目录）；这些不参与"是否同版本"的判定，但要列出来，说明为什么排除。
- [ ] 判定口径（三条同时成立才算"一致，无需重装"）：① 交付 tar 的顶层目录名与 `/opt` 下目录名相同；② 非运行时文件逐文件哈希全等（数量 + 每项）；③ 至少 3 个关键文件的哈希与 tar 内一致（TTS：`ecosystem.tts.config.js` 与包内说明/版本文件；ASR：`start-asr.sh` 与 `INSTALL.md`/版本文件）。
- [ ] 结论二选一写进「交接」：
      **一致** → 明确写「`/opt` 在跑的就是最终交付包版本（包 sha256 与 `voice/SHA256SUMS` 一致，逐文件比对 N/N 相同，排除 M 个运行时产物），无需重装」，并附脚本与输出路径；本票即可收口。
      **不一致** → 附差异清单（哪些文件不同、缺哪些文件、`/opt` 目录 mtime 与 tar 内时间戳），进入第二阶段。

## 第二阶段：仅在「不一致」时执行

- [ ] **前置核对（缺失即停，不动旧服务）**：`/data/models/Qwen3-ASR-0.6B` 就位且含 `config.json` 与 `*.safetensors`；ASR 用的厂商 vLLM 镜像 tag 在 `docker images` 里存在且与交付说明一致。任一缺失时：把票 `Status` 置 `hold`，「交接」写清缺什么、由谁补，服务与目录一律不动（前态照旧可用），不要为了重装去下模型或拉镜像。
- [ ] 停旧：`pm2 delete nanobot-tts`（只删这一个）、旧 ASR 用 `/opt/nanobot-asr-linux-x64-metax-v0.4.2/start-asr.sh stop` + `docker rm -f qwen3-asr`；旧目录 `mv` 成 `*.prev-20261223` 保留（回滚用，不删）。全程**不执行** `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`，其余 PM2 应用一个都不停。
- [ ] 解最终包到 `/opt/`（`tar -xzf /root/nanobot-delivery-v0.4.2/voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/`，ASR 同理），解完再复算一次关键文件哈希，确认落盘的就是交付版本。
- [ ] 用交付包自带的 `install-voice.sh` 装回：`tts install`（`TTS_NAME`/`TTS_DIR`/`TTS_PORT=8081`/`TTS_HOST`）与 `asr install`；不碰 gateway 组件。
- [ ] TTS 冒烟：`curl -s http://127.0.0.1:8081/health` → `{"status":"ok"}`；`POST /v1/audio/speech`（`{"input":"设备点检正常","stream":true,"language":"auto"}`）返回非空音频；`pm2 restart nanobot-tts` 后仍健康；只占 GPU1、显存与交付说明同量级（约 6G）。
- [ ] ASR 冒烟：`POST /v1/audio/transcriptions`（`model=Qwen3-ASR-0.6B`，一段中文 wav）返回文本与音频内容一致；素材可用 TTS 合成音回环（先 8081 合成、再喂 9100），不依赖外部录音文件；冷启动 4–5 分钟量级；容器只占 GPU1（约 9G）。
- [ ] 网关侧端到端：`config.json` 的 `transcription`/`providers.siliconflow.apiBase` 指向 `http://localhost:9100/v1`，发一条语音能正确转写回来；网关 `/health` 仍为 v0.4.2 / `fa4dfb0ae`。
- [ ] 不回归：`pm2 jlist` 中 19 个既有应用全 `online` 且名称/路径不变；`/root/.pm2/dump.pm2` sha 与重装前一致（`47668735…`）；上传的 `/root/nanobot-delivery-v0.4.2.tar.gz`、`.sha256`、`*.prev-20261223` 全在；`df -h` 前后记录。
- [ ] 证据与结论：新建证据目录（如 `/root/qa-evidence-<ts>-voice/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-voice-<sha前缀>/`），含对账输出、重装日志、冒烟输出、失败项（无则写"无"）；「交接」写结论与回滚方法。

**Part of:** `.scratch/voice-offline/spec.md`

## 为什么要先对账

- 12-23 只跑了 `install-stack.sh --components main,extras`，`voice/*.tar.gz` 只解到交付目录、没跑 `install-voice.sh`，所以"`/opt` 上是 12-21 版本"目前是**推断**（来自进程未重启与发布范围），没有做过文件级比对。
- TTS/ASR 在 `voice/` 里独立分发、由 `install-voice.sh` 安装，与主包/网关无调用依赖，可以独立判定与独立重装。
- 重装 TTS 要解 7.9G 包、占一份新磁盘、重启 GPU 服务；若无必要不动，先证明"确实不是交付版本"，避免为了对齐版本号做一次有风险的现场操作。

## Out of Scope

- 主包与网关（12-23 已复验 v0.4.2 / `fa4dfb0ae`）。
- NVIDIA CUDA 版 TTS 包、CPU STT（v0.3.5，已退役）。
- ASR 模型文件（`/data/models/Qwen3-ASR-0.6B`）与厂商 vLLM 镜像的**升级/替换**：本票只核对它们是否就位（重装的前置），不换版本、不拉镜像。
- 19 个既有 PM2 应用的任何改动、`pm2 save`/`dump.pm2` 的任何重写。
- 删除上传包或备份（保留到下一轮发布确认后由 release 负责人清理）。
- 12-23 复验里另一项 LAN `/webui/bootstrap` 403：owner 2026-12-23 明确不动、不出票、不改 Kylin 配置。

## 风险

- 逐文件比对会撞上运行时产物：TTS/ASR 运行期会写 `__pycache__`、日志、缓存，不做排除会把"一致"误判成"不一致"，进而触发一次不必要的重装。
- 显存：TTS 约 6G + ASR 约 9G 都在 GPU1；若同卡还有别的负载，按交付说明的先停后起顺序操作，避免 OOM 被误判成"新包有问题"。
- `pm2 delete nanobot-tts` 不改 `dump.pm2`，但**任何 `pm2 save` 都会改写它**并破坏"前后不变"的验收；如有自动化脚本带 `pm2 save`，先关掉。
- 只读对账也要有人登录 Kylin 并读 `/opt`（root 权限）：本票只读，不写任何文件，比对脚本与输出放 `/root/qa-evidence-*`。

## 交接

- 阶段：spec → qa（在 Kylin 执行；不经 dev 派工，故票面已登记 `Assignee: @qa`）
- 前态证据：`/root/qa-evidence-20261223-111029/` 与本地 `.orca/bots/qa-butler/evidence/kylin-delivery-02b904d3/`（`ports-before.txt`：8081 由 python pid 3374960、9100 由 docker-proxy 3376948 监听；`pm2-before.json`；`dump-before.sha256` = `47668735…`）
- 前一轮结论：item 138 —— 交付目录已换成最终包 `02b904d3…`，main+extras 装好、网关与会话隔离 25/25 通过，**TTS/ASR 原进程未动**
- 交付说明：`/root/nanobot-delivery-v0.4.2/voice/语音交付说明.md`（安装顺序、验证命令、停止与回滚）
- 需要对方：先给对账结论（一致 / 不一致 + 差异清单），再谈要不要动现场
