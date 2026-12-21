# vllm-omni 镜像验证记录（Kylin V11 + N260）

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 状态 | 已验证（TTS 推理成功；ASR 仅确认架构支持） |
| 日期 | 2026-12-18 |
| 主机 | Kylin V11 (Swan25)，192.168.12.26，2 × MetaX N260 |
| 驱动 | KMD 3.8.1；MACA 用户态在镜像内 |
| 镜像 | `cr.metax-tech.com/public-ai-release/maca/vllm-omni-metax:0.28.0-maca.ai3.8.2.404-torch2.10-py312-kylinv11-amd64` |
| 镜像 digest | `sha256:3c1222248c934440c61e34afeb5fb0b6c6760aa95e3a3a22655b6295c292acf2` |
| 镜像大小 | 26.9 GB |

来源：沐曦开发者软件下载页（`vllm-omni`，MXC500 分类）。页面说明该镜像基于 vllm-metax 后端适配 vllm-omni，支持 Qwen3-OMNI、Qwen3-TTS、Qwen3-ASR 等模型。镜像登录凭据由现场提供，本文不记录。

## 1. 结论摘要

- 镜像在**当前 KMD 3.8.1** 上可以初始化并完成真实推理，卡型识别为 `MetaX N260`。
- **Qwen3-TTS 推理成功**：服务启动后 `/v1/audio/speech` 返回 24 kHz 单声道 WAV。
- **Qwen3-ASR**：vLLM 注册表含 `Qwen3ASRForConditionalGeneration` 等架构；本次未单独起 ASR 服务（现有 ASR 已验证可用）。
- 存在一个需要厂家确认的警告：镜像按 MACA 3.9 构建，主机运行时为 3.8 系列。

## 2. 兼容性与镜像内容

启动时输出：

```text
WARNING: Release maca version incompatibility, building env maca=3.9, building env maca=3.8.
```

探测结果：

| 项 | 结果 |
|---|---|
| torch | 2.10.0+metax |
| `torch.cuda.is_available()` | True，device_count 1 |
| 设备名 | `MetaX N260` |
| vLLM | 0.28.0 |
| vllm-omni | 0.28.0 |
| `transformers` / `soundfile` / `av` | 已安装 |
| TTS 部署配置 | `qwen3_tts.yaml`、`qwen3_tts_high_concurrency.yaml`、`qwen3_tts_forced_aligner.yaml` |
| ASR 架构 | `Qwen3ASRForConditionalGeneration`、`Qwen3ASRRealtimeGeneration` 等 |

## 3. 启动方式

模型目录使用现有 TTS 包内的 `Qwen3-TTS-12Hz-1.7B-CustomVoice`：

```bash
docker run -d --name omni-tts --device /dev/mxcd --device /dev/dri --shm-size 8g \
  -e MACA_VISIBLE_DEVICES=1 -e CUDA_VISIBLE_DEVICES=1 -e MACA_MPS_MODE=1 \
  -e HF_HUB_OFFLINE=1 -e TRANSFORMERS_OFFLINE=1 \
  -v /opt/nanobot-tts-linux-x64-metax-v0.4.2/models/Qwen3-TTS-12Hz-1.7B-CustomVoice:/models/qwen3-tts:ro \
  -p 127.0.0.1:9200:9200 \
  <IMAGE> \
  bash -lc "vllm-omni serve /models/qwen3-tts --omni \
    --deploy-config /opt/conda/lib/python3.12/site-packages/vllm_omni/deploy/qwen3_tts.yaml \
    --host 0.0.0.0 --port 9200"
```

注意：必须带 `--omni`；否则 `--deploy-config` 不被识别。

## 4. 启动与推理记录

- 15:41 启动；stage 0（talker）加载，KV cache 13.64 GiB，图捕获完成；stage 1（code2wav）加载。
- 15:51 `/health` 返回 200，路由包含 `/v1/audio/speech`、`/v1/audio/speech/stream` 等。**启动约 10 分钟**。
- 首次合成：

```bash
curl -sS -X POST http://127.0.0.1:9200/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{"model":"/models/qwen3-tts","input":"你好，这是沐曦多模态推理测试。"}' -o /tmp/omni-tts.wav
```

| 指标 | 值 |
|---|---|
| HTTP | 200 |
| 响应类型 | `audio/wav` |
| 大小 | 169,004 bytes |
| 格式 | RIFF WAVE，16 bit，单声道，24 kHz |
| 耗时 | 2.55 秒 |
| 显存占用 | 未精确记录（测试时已停掉原有 TTS/ASR） |

## 5. 与现有自包含 TTS 方案对比

| 项 | 自包含 TTS 包 | vllm-omni 镜像 |
|---|---|---|
| 交付体积 | 8.4 GB | 26.9 GB（镜像） |
| 启动耗时 | 约 50 秒 | 约 10 分钟 |
| 宿主依赖 | 仅 KMD | KMD + 镜像 |
| TTS 能力 | 已验证 | 已验证（首次合成 2.55 秒） |
| ASR | 独立镜像 | 同一镜像支持 |
| 驱动要求 | KMD 3.8.1 | 推荐 MACA 3.8.2，实测 3.8.1 可运行（有警告） |

## 6. 待决策与风险

1. **驱动版本**：镜像按 MACA 3.9 构建，主机 3.8 系列；需厂家确认长期支持与是否需要升级驱动。
2. **芯片支持**：下载页面向 MXC500/MXC600；N260 实测可运行，但仍建议厂家书面确认。
3. **交付方式**：镜像 26.9 GB，需确认再分发/离线导入方式。
4. **是否替换**：可考虑用该镜像统一 TTS 与 ASR，同时保留自包含 TTS 包作为回退。
5. **启动时间**：约 10 分钟，对现场安装体验有影响，需要 PM2/docker 常驻后复用。
6. **模型预置**：TTS 权重约 4.3 GB（3.6 GB 主权重 + 0.65 GB 语音 tokenizer）、ASR 约 1.8 GB。已决定向厂家提出预置需求，目标机预置后交付包可只带脚本和扩展。
7. **服务预装**：进一步希望厂家像 Qwen3.6 一样把 TTS 与 ASR 服务预装/预部署好（镜像、模型、常驻、端口），我方交付只保留脚本、扩展与配置；需厂家确认服务形态与升级方式。

## 7. 测试后的环境恢复

测试容器 `omni-tts` 已删除；`nanobot-tts` 已重新上线（`/health` ok）；`qwen3-asr` 已恢复（约 45 秒就绪，转写返回 `你好，这是离线包合成测试。`）。
