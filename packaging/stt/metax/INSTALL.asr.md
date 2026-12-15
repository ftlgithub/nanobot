# nanobot ASR 离线包 — 安装说明（Linux x64 / Metax GPU）

内容：在沐曦（MetaX）加速卡上以 vLLM 提供 **Qwen3-ASR-0.6B** 语音识别服务，暴露 OpenAI 兼容接口 `/v1/audio/transcriptions`。包含启动管理脚本 `start-asr.sh`、音频解码依赖轮子（`wheelhouse/`）与本节说明；**不含**模型权重与 vLLM 镜像，二者需在目标机预先就位。

本包为 **Kylin V11 x86_64 + 沐曦加速卡** 专用，与 CPU 版 STT（whisper.cpp）和 NVIDIA CUDA 版 TTS 互不通用。

## 前置条件

- 系统：Kylin Linux Advanced Server V11 (Swan25) x86_64，glibc ≥ 2.28。
- 驱动：内核态驱动 KMD 为 3.8.1 系列；`/dev/mxcd` 需 root 或 `video` 组成员身份访问。
- Docker 已安装；厂商 vLLM 镜像已拉取（默认见下，可用 `ASR_IMAGE` 覆盖）：
  `cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64`
- 模型目录已就位，含 `config.json` 与顶层 `*.safetensors`（默认 `/data/models/Qwen3-ASR-0.6B`，可用 `ASR_MODEL_DIR` 覆盖）。
- 显卡：固定使用 GPU1（GPU0 已留给其他模型服务，可用 `ASR_GPU` 覆盖）。

## 目录结构

```
nanobot-asr-linux-x64-metax-v0.4.2/
├── start-asr.sh          # 启停/状态/日志管理脚本
├── wheelhouse/           # soundfile、av 等音频解码依赖（离线安装）
├── INSTALL.md            # 本文件
└── BUILD-INFO.txt        # 版本与来源溯源
```

## 安装

无需解压到固定位置，任意目录均可（脚本以自身目录定位 `wheelhouse/`）：

```bash
tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-asr-linux-x64-metax-v0.4.2
./start-asr.sh start      # 冷启动约 4–5 分钟（首次 torch.compile + 图捕获）
./start-asr.sh status
./start-asr.sh logs
./start-asr.sh stop      # 停止并删除容器
```

首次启动在容器内用 wheelhouse 离线安装 `soundfile`、`av`，随后启动 vLLM；容器设置为 `--restart unless-stopped`，宿主重启后会自动拉起。

## 验证

```bash
curl -s http://127.0.0.1:9100/health
curl -s http://127.0.0.1:9100/v1/models

curl -s -X POST http://127.0.0.1:9100/v1/audio/transcriptions \
  -F "file=@/tmp/sample.wav;type=audio/wav" \
  -F model=Qwen3-ASR-0.6B
# 期望：{"text":"...", "usage":{"type":"duration","seconds":N}}
```

## 接入 nanobot（把转写指向本服务）

编辑实例的 `config.json`：

```json
"transcription": {
  "enabled": true,
  "provider": "siliconflow",
  "model": "Qwen3-ASR-0.6B",
  "language": null,
  "maxDurationSec": 120,
  "maxUploadMb": 25
},
"providers": {
  "siliconflow": {
    "apiKey": "not-needed",
    "apiBase": "http://localhost:9100/v1"
  }
}
```

`apiBase` 填到 `/v1` 即可，nanobot 会自动拼接 `/audio/transcriptions`。修改后重启网关（例如 `nbctl.sh restart`）。

## 资源占用与行为

- 显存：约 9 GB（`--gpu-memory-utilization 0.14`，含 KV 预留），固定 GPU1。
- 启动：首次约 4–5 分钟（含 `torch.compile` 约 46 秒与图捕获）；有编译缓存时重启约 140 秒。
- 性能：实测 2.6 秒音频约 0.3 秒、28 秒音频约 0.8 秒（N260，约 34× 实时）。
- 日志中的 `thinker_config is None`、`Unrecognized keys in rope_parameters` 为无害告警。

## 已知限制

- 仅支持沐曦加速卡；NVIDIA 显卡请使用对应 CUDA 版语音组件。
- 依赖 KMD 3.8.1 系列；驱动升级后需重新确认兼容性。
- 容器内必须设置 `MACA_MPS_MODE=1`（脚本已内置），缺少时 vLLM 初始化可能挂死。
- 宿主端口仅绑定 `127.0.0.1`，如需局域网访问请自行改端口发布并加防火墙白名单（接口无鉴权）。
- 模型与镜像不入包，需单独准备；镜像约 25 GB。

## 停止与回滚

```bash
./start-asr.sh stop
# 如需把 nanobot 转写恢复为 CPU whisper-server：
#   providers.siliconflow.apiBase 改回 http://localhost:9090
#   transcription.model 改回 whisper-large-v3（或 whisper-1）
#   重启网关
```

本包不修改宿主系统配置，回滚无系统级残留。
