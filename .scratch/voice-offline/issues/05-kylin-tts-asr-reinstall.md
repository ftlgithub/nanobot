# 05: Kylin 用最终交付包重装 TTS/ASR 并冒烟（QA 执行）

**What to build:** 12-23 的发布只把 Kylin 的交付目录换成最终包、装了 main+extras 并复验了网关与会话隔离，TTS 与 ASR 仍是 12-21 装在 `/opt` 上的旧版本、原进程没动过。本票要在一台真机上把这两个服务也追到最终交付包的版本：用交付包里 `voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz`（7.9G）与 `voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz`（45M）重装 TTS/ASR，跑通各自冒烟与网关侧转写，并证明 19 个既有 PM2 应用与 `dump.pm2` 前后不变、上传的 tar.gz 与回滚备份都留着。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** n/a（真机执行与证据；若过程中发现脚本缺陷，回对应票或拆新票）

**测试 seam:** 真机（Kylin 192.168.12.26，`ssh kylin11`）：`pm2 jlist`/`sha256sum /root/.pm2/dump.pm2`/`ss -ltnp`/`mx-smi` 前后对照 + `curl` 冒烟 + 网关端到端转写

**Assignee:** @qa

> 🔵
**Status:** ready-for-agent

**MR:** n/a（交付复验票，无代码改动；若必须走 MR 流程则在票面说明）

- [ ] **重装前如实记录**：`/opt/nanobot-tts-*`、`/opt/nanobot-asr-*` 的目录名与 mtime、`pm2 describe nanobot-tts` 的 `script path`、`docker inspect qwen3-asr` 的镜像与创建时间、`ss -ltnp` 的 8081/9100、`mx-smi` 显存占用、`pm2 jlist` 与 `dump.pm2` sha——写进票面「交接」，作为"旧版本确实不是交付版本"的依据。
- [ ] **校验交付包**：`sha256sum -c voice/SHA256SUMS`（TTS `3bb7771214…`、ASR `a7f4b417f6…`、扩展 `9b2b4ba1…`），与 `/root/nanobot-delivery-v0.4.2/` 内文件一致；解包目标目录名与包内顶层目录一致。
- [ ] **停旧 → 移旧 → 解新**：`pm2 delete nanobot-tts`（只删这一个）、`/opt/nanobot-asr-linux-x64-metax-v0.4.2/start-asr.sh stop` + `docker rm -f qwen3-asr`；旧目录 `mv` 成 `*.prev-20261223` 保留；两个交付包 `tar -xzf … -C /opt/`。全程**不执行** `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`，其余 PM2 应用一个都不停。
- [ ] **按交付说明装回**：`install-voice.sh tts install`（`TTS_NAME`/`TTS_DIR`/`TTS_PORT=8081`/`TTS_HOST`）与 `install-voice.sh asr install`；不要碰 gateway 组件。
- [ ] **TTS 冒烟**：`curl -s http://127.0.0.1:8081/health` 返回 `{"status":"ok"}`；`POST /v1/audio/speech`（`{"input":"设备点检正常","stream":true,"language":"auto"}`）返回非空音频；`pm2 restart nanobot-tts` 后仍可取到健康响应；只占 GPU1、显存与交付说明的量级相符（约 6G）。
- [ ] **ASR 冒烟**：`POST /v1/audio/transcriptions`（`model=Qwen3-ASR-0.6B`，一段中文 wav）返回文本与音频内容一致；冷启动耗时与交付说明（4–5 分钟）同量级；容器只占 GPU1（约 9G）。
- [ ] **网关侧端到端**：`config.json` 的 `transcription`/`providers.siliconflow.apiBase` 指向 `http://localhost:9100/v1`，通过 WebUI 或 WS 发一条语音，转写文本回来正确；网关 `/health` 与上一轮一致（v0.4.2，构建 `fa4dfb0ae`）。
- [ ] **不回归**：`pm2 jlist` 中 19 个既有应用全 `online` 且名称/路径不变；`/root/.pm2/dump.pm2` sha 与重装前一致（`47668735…`）；`ss -ltnp` 只剩本栈端口（18790/8765/8081/9100）变化；上传的 `/root/nanobot-delivery-v0.4.2.tar.gz`、`.sha256`、`*.prev-20261223` 全部保留。
- [ ] **证据与结论回写**：新建证据目录（如 `/root/qa-evidence-<ts>-voice/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-voice-<sha前缀>/`），含前后对照、冒烟输出、失败项（无则写"无"）；票面「交接」写清结论与回滚方法。

**Part of:** `.scratch/voice-offline/spec.md`

## 为什么必须重装（而不是就地沿用）

- 12-23 发布只执行了 `install-stack.sh --components main,extras`，`voice/*.tar.gz` 只解到交付目录，没有跑 `install-voice.sh`，所以 `/opt` 下的 TTS/ASR 仍是 12-21 的包，与最终交付包的 sha256 不同（交付版本 TTS `3bb77712…`、ASR `a7f4b417…`）。
- TTS 是 PM2 常驻（`nanobot-tts`，8081），ASR 是 docker 容器（`qwen3-asr`，9100），两者都在 `voice/` 里分发、由 `install-voice.sh` 安装，与主包/网关无调用依赖，可以独立重装。
- 若不重装，现场"交付了什么版本"与"跑的是什么版本"长期不一致，下一轮复验会继续继承这个偏差。

## Out of Scope

- 主包与网关（12-23 已复验 v0.4.2 / `fa4dfb0ae`）。
- NVIDIA CUDA 版 TTS 包、CPU STT（v0.3.5，已退役）。
- ASR 模型文件（`/data/models/Qwen3-ASR-0.6B`）与厂商 vLLM 镜像的升级。
- 19 个既有 PM2 应用的任何改动、`pm2 save`/`dump.pm2` 的任何重写。
- 删除上传包或备份（保留到下一轮发布确认后由 release 负责人清理）。

## 风险

- 磁盘：TTS 包 7.9G，解包后 `/opt` 再占一份；重装期间新旧目录并存，Kylin 当前 `/` 约 622G 可用，够用但要在票面记录前后 `df -h`。
- 显存：TTS 约 6G + ASR 约 9G 都在 GPU1；若同卡上还有别的负载，按交付说明的先停后起顺序操作，避免 OOM 被误判成"新包有问题"。
- `pm2 delete nanobot-tts` 不会改 `dump.pm2`，但**任何 `pm2 save` 都会改写它**并破坏"前后不变"的验收；如有自动化脚本带 `pm2 save`，先关掉。
- 回滚只有旧目录：若新包起不来，按 `pm2 delete nanobot-tts` + 旧目录 `mv` 回来的方式回滚，并在票面记下失败输出，别删旧目录。

## 交接

- 阶段：spec → qa（在 Kylin 执行；不经 dev 派工，故票面已登记 `Assignee: @qa`）
- 前态证据：`/root/qa-evidence-20261223-111029/` 与本地 `.orca/bots/qa-butler/evidence/kylin-delivery-02b904d3/`（`ports-before.txt` 显示 8081 由 python pid 3374960、9100 由 docker-proxy 3376948 监听；`pm2-before.json`、`dump-before.sha256` = `47668735…`）
- 前一轮结论：item 138 —— 交付目录已换成最终包 `02b904d3…`，main+extras 装好、网关与会话隔离 25/25 通过，**TTS/ASR 原进程未动**
- 交付说明：`/root/nanobot-delivery-v0.4.2/voice/语音交付说明.md`（安装顺序、验证命令、停止与回滚）
- 需要对方：重装后对照「前后」两栏，确认交付包版本真的在跑，而不是只换了目录
