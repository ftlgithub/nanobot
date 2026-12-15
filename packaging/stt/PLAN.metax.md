# STT 迁移到 GPU（Metax N260）— 选型与实施建议

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 编写日期 | 2026-12-15 |
| 目标主机 | Kylin V11 (Swan25)，192.168.12.58，2 × MetaX N260 |
| 现状 | `whisper-server`（whisper.cpp CPU 版，端口 9090）；GPU0 给 Qwen3.6/Embedding/Reranker/MinerU，GPU1 跑 TTS 约 6 GB，剩余约 35 GB |
| 结论 | 主推 **Qwen3-ASR-0.6B**（vLLM-metax 容器，端口 9100）；轻量备选 **SenseVoice-Small**（torch 版，复用 TTS 的 torch metax 环境）；中文精度备选 **Fun-ASR-Nano / FireRedASR2**；Whisper 仅作回退 |

## 1. 为什么必须换

- 当前 `.58` 上的 STT 是 `packaging/stt` 的 Linux **CPU/ggml** 构建（`INSTALL.md` 写明：Linux 版为 CPU（OpenMP，包内自带 libgomp），GPU 需另行构建），没有使用显卡。
- `.58` 的 16 核被 vLLM（MACA 平台下引擎有忙等轮询）、TTS、FastGPT、MinerU 争用（load 二三十），medium 模型转写 2.6 秒音频实测约 **80 秒**（4 线程与 12 线程都约 60–85 秒量级）。
- nanobot 转写客户端在 `nanobot/providers/transcription.py` 中固定 `timeout=60.0`，80 秒会触发 `httpx.ReadTimeout`，走网关的语音转写不可用；另客户端中断后 whisper-server 可能卡在异常状态，需重启才恢复。
- 同一份 `ggml-medium.bin` 在用户 MacBook Air（Apple M4）上走 Metal GPU，速度正常；问题只在 `.58` 缺少 GPU 后端。

## 2. 镜像能力核实（2026-12-15，.58 实测）

在 `cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64` 内确认：

- vLLM 版本 `0.25.0`。
- 模型注册表支持语音相关架构：`Qwen3ASRForConditionalGeneration`、`Qwen3ASRRealtimeGeneration`、`FunASRForConditionalGeneration`、`FireRedASR2ForConditionalGeneration`、`WhisperForConditionalGeneration`、`Qwen2AudioForConditionalGeneration`、`Qwen3OmniMoeForConditionalGeneration` 等。
- 镜像自带 `vllm/entrypoints/speech_to_text/transcription/`，提供 **OpenAI 兼容的 `/v1/audio/transcriptions`**（`api_router.py` 注册路径），可直接替代现有 9090 接口。
- nanobot 侧无需改代码：`_resolve_transcription_url` 会在 `apiBase` 后拼接 `audio/transcriptions`，因此 `apiBase` 填 `http://localhost:<端口>/v1` 即得到 `/v1/audio/transcriptions`。

## 3. 候选模型对比

| 推荐 | 模型 | 中文能力 | 参数量 / 显存估算 | 部署方式 | 风险 / 说明 |
|---|---|---|---|---|---|
| **首选** | **Qwen3-ASR-0.6B**（更高精度可换 1.7B） | 30 语种 + 22 种中文方言/口音；2026-01 开源，Apache-2.0 | 0.6B 约 1.2 GB 权重，vLLM `gpu-memory-utilization 0.12` 约预留 8 GB；1.7B 约 3.4 GB / 预留约 12 GB | vLLM-metax 容器（端口 9100） | 架构在注册表内，但 MACA 上音频编码器算子需实测，先做 PoC |
| 备选一（最轻最快） | **SenseVoice-Small**（FunASR） | 中/粤/英/日/韩，带标点 ITN、情感事件，非自回归 | 234M，显存约 1–2 GB | 纯 PyTorch，可复用 TTS 包里的 `torch 2.10.0+metax` 环境起 FastAPI 服务；也可走 vLLM `FunASRForConditionalGeneration` | 不依赖 vLLM 音频算子且无需图捕获，落地最简单；精度略逊于 Qwen3-ASR 1.7B |
| 备选二（精度优先） | **Fun-ASR-Nano**（800M，SenseVoice 编码器 + Qwen3 解码，31 语种，vLLM 标称 340× 实时）或 **FireRedASR2** | 中文及方言/口音强，难例与专名更强 | 800M 约 1.7 GB 权重；FireRedASR2 更重 | vLLM（注册表支持） | 较新、资料少，显存高于 0.6B |
| 仅作回退 | Whisper large-v3-turbo | 中文可用，方言与口音明显弱于上面 | 809M | vLLM `WhisperForConditionalGeneration` | 仅在其它方案 MACA 上都跑不通时兜底 |

判断：继续用 Whisper medium/large 意义不大——中文方言、专名和标点不如原生中文模型，走 vLLM 同样要面对音频算子适配，因此直接选更强的 Qwen3-ASR。

## 4. 为什么首推 Qwen3-ASR-0.6B

- 中文最强档：官方与社区横评中中文识别稳居第一梯队，覆盖普通话、方言与口音，明显优于 whisper-large-v3；0.6B 体积小、速度快，适合与 TTS/大模型共享显卡。
- 显存可控：GPU1 总量 64 GB，当前占用约 29 GB（三个 vLLM 引擎 + TTS 约 6 GB），剩余约 35 GB；ASR 预留 8–12 GB 足够，不挤压现有服务。
- 速度：预期单条 3 秒音频在 N260 上亚秒到数秒级，远好于当前 CPU 的约 80 秒，也不会触发 nanobot 的 60 秒超时。
- 接口零改造：vLLM 直接暴露 `/v1/audio/transcriptions`；只需把 `apiBase` 指向新端口，`transcription.model` 改成实际服务名，或给 vLLM 加 `--served-model-name` 保持原模型名不变。

## 5. 落地步骤

### 5.1 PoC（约 1 小时）

1. 在 `.58` 用 `vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64` 起临时容器：
   - 设备：`--device /dev/mxcd --device /dev/dri`，`MACA_VISIBLE_DEVICES=1`、`CUDA_VISIBLE_DEVICES=1`、`MACA_MPS_MODE=1`；
   - 模型：`Qwen/Qwen3-ASR-0.6B`（约 1.2 GB，从 ModelScope 或 hf-mirror 获取后挂载，保持离线可复用）；
   - vLLM 参数：`--gpu-memory-utilization 0.12`、端口 9100（避免与 8081/9090/33301 等冲突）。
2. 用中文样本（短句、方言/口音、长句各一条）调用 `POST http://127.0.0.1:9100/v1/audio/transcriptions`，记录转写文本正确性、单条耗时、`mx-smi --show-memory` 显存与 GPU0/GPU1 现有服务状态。
3. 通过标准：文本正确且含标点；单条 3 秒音频耗时 < 60 秒（目标 < 5 秒）；仅占 GPU1；现有 vLLM/TTS 服务无异常。

### 5.2 切换

1. `.58` 的 `/root/dct-ai/data/config.json`：
   - `providers.siliconflow.apiBase` 由 `http://localhost:9090` 改为 `http://localhost:9100/v1`（nanobot 自动拼 `audio/transcriptions`）；
   - `transcription.model` 改为实际服务名（如 `Qwen3-ASR-0.6B`，或在 vLLM 启动时设 `--served-model-name`）；
   - 保留 `apiKey: "not-needed"`。
2. 重启网关，验证扩展语音转写端到端；原 9090 `whisper-server` 停用但保留离线包作回退。
3. 若需长期交付，再按 TTS 的模式整理成 `packaging/stt` 的 Metax GPU 版本与安装说明。

### 5.3 退路

若 vLLM-metax 在音频编码器算子上报不支持或结果异常：改用 **SenseVoice-Small + 复用 TTS 包内的 torch metax 环境**，写一个小的 FastAPI 服务暴露 `/v1/audio/transcriptions`，显存更小、只依赖已被 TTS 验证过的 torch 兼容层。

## 5.4 PoC 结果（2026-12-15，.58 实测）

- 部署：`vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64` + `Qwen3-ASR-0.6B`，`MACA_VISIBLE_DEVICES=1`、`MACA_MPS_MODE=1`、`--gpu-memory-utilization 0.14 --max-model-len 8192`，宿主仅发布 `127.0.0.1:9100`。容器需设 `--restart unless-stopped`。
- 启动：首次含 `torch.compile`（约 46 s）与图捕获，约 4–5 分钟就绪；重启（编译缓存保留）约 140 s。
- 转写：
  - 短句 2.59 s 音频 → `{"text":"你好，这是离线包合成测试。"}`，耗时 **0.31 s**；
  - 长句 28.2 s 音频（451k 采样）→ 全文正确，耗时 **0.83 s**（约 34× 实时）。
- 显存：GPU1 占用由 45.6% 升至 59.4%（TTS 约 6 GB + ASR 约 9 GB，含 KV 预留），GPU0 不变。
- 网关端到端：`/root/dct-ai/data/config.json` 已改为 `providers.siliconflow.apiBase=http://localhost:9100/v1`、`transcription.model=Qwen3-ASR-0.6B`；用 `nanobot` 自身的 `resolve_transcription_config` + `transcribe_audio_file` 验证短句与长句均正确（两次合计 1.5 s）。
- 已知事项：容器内需 `soundfile`、`librosa`、`av`（vLLM 的音频解码依赖），本次通过 `docker exec pip install` 临时安装；若要长期使用应固化为启动脚本或自建镜像。容器启动时 `vllm serve --host 0.0.0.0`（容器内），宿主端口仍只绑 127.0.0.1。
- 原 9090 `whisper-server`（CPU）保留作回退。

## 5.5 固化交付（2026-12-15）

PoC 已固化为正式交付物：

- `packaging/stt/metax/start-asr.sh`：`start|stop|restart|status|logs`，自动校验镜像/模型、离线安装 `soundfile`/`av`（wheelhouse）、绑定 GPU1、宿主端口仅 `127.0.0.1:9100`、`--restart unless-stopped`、等待 `/health`。
- `packaging/stt/metax/INSTALL.asr.md`：前置条件、安装、验证、接入 nanobot、资源占用、限制与回滚。
- `packaging/build-asr.sh`：组包为 `nanobot-asr-linux-x64-metax-v0.4.2.tar.gz`（45 MB，含 wheelhouse）。
- 安装包位于 `packaging/build/voice-delivery-v0.4.2/`，SHA-256 `a7f4b417f6905dc944aaa382ae8df2d95d114f90983b7beabb934fdb0971f230`。
- 实测：从交付包启动成功，短句 2.59 s 音频 0.42 s、28.2 s 长句 0.81 s，文本正确，仅占 GPU1。

## 6. 风险与注意事项

- vLLM 注册表包含架构不等于 MACA kernel 全部支持；必须先 PoC，失败时收集 traceback 与算子名交沐曦。
- vLLM 容器需沿用现有 vLLM 容器的启动参数（`MACA_MPS_MODE=1`、设备节点、库路径），否则可能无法初始化或挂死。
- GPU1 同时跑多个 vLLM 实例时注意显存配额之和；ASR 建议 `gpu-memory-utilization` 从 0.12 起，勿挤压现有引擎。
- 模型文件需提前落盘可离线复用；`.58` 可访问 ModelScope（200）与 hf-mirror（200）。
- 切换后原 `whisper-server`（CPU）建议停用，避免同时监听 9090 造成混淆；防火墙只放行必要的本机回环访问。
