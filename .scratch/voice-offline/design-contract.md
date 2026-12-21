# Design Contract · voice-offline（后端）

- Feature: 语音服务离线包（STT + TTS 独立分包，`.scratch/voice-offline/spec.md`）
- Surface: **backend**（无 UI；离线 tarball + 独立 HTTP 服务 + PM2 配置，无页面、无设计 token、无原型）
- 性质：接口/模块契约，不改需求与验收。

## 1. 模块边界

| 模块 | 职责 |
|---|---|
| `packaging/build-stt.sh` | STT 双平台 tarball 构建（`macos\|linux\|all`）+ `SHA256SUMS`；产物 git-ignored |
| `packaging/stt/start-whisper.sh` | whisper-server 启动脚本（端口/主机/模型路径参数） |
| `packaging/stt/ecosystem.stt.config.js` | PM2 进程配置（`name=whisper-server`，可用 `STT_NAME` 覆盖） |
| `packaging/stt/INSTALL.md`、`RELEASES.md` | 安装说明与发版记录 |
| `packaging/build-tts.sh` | TTS tarball 构建（`macos\|linux\|metax`）+ `SHA256SUMS`；产物 git-ignored |
| `packaging/tts/ecosystem.tts.config.js` | PM2 进程配置（`name=nanobot-tts`，可用 `TTS_NAME` 覆盖；`uvicorn main:app --host 127.0.0.1 --port 8081`） |
| `packaging/tts/requirements-*.txt`、`INSTALL*.md`、`RELEASES.md` | 依赖锁、安装说明、发版记录 |

服务源码 TTS 取自 `chrome-extension/tts-server/`（`main.py` + `llm_bridge.py`/`mlx_guard.py`/`text_chunk.py`/`tts_budget.py`/`warmup.py`/`requirements.txt`），随包拷贝、不在仓库内重写。**不改 fork 代码**：STT 靠配置重定向接入，TTS 本来就独立。

## 2. STT 包契约（票 01）

- **产物**：`nanobot-stt-macos-arm64-v<ver>.tar.gz`、`nanobot-stt-linux-x64-v<ver>.tar.gz`，各带 `SHA256SUMS`、`BUILD-INFO.txt`（来源/版本）。
- **包内布局**：`bin/whisper-server`（macOS arm64 与 Linux x64 各一份预编译）、`start-whisper.sh`、`ggml-medium.bin`（跨平台通用，sha256 固定）、`ecosystem.stt.config.js`、`INSTALL.md`。
- **服务接口**：OpenAI 兼容 `POST http://127.0.0.1:9090/audio/transcriptions`（multipart 音频 → 中文文本）；启动参数 `--port 9090 --inference-path /audio/transcriptions`（默认 `127.0.0.1`，可用 `STT_HOST`/`STT_PORT` 覆盖）。
- **接入契约**：只写配置，不改代码 —— nanobot `transcription.provider: siliconflow` + `providers.siliconflow.apiBase: http://localhost:9090`（沿用生产现行重定向）。
- **进程管理**：沿用 PM2（`whisper-server`）；install 脚本只装文件，不管进程。

## 3. TTS macOS 包契约（票 02）

- **产物**：`nanobot-tts-macos-arm64-v<ver>.tar.gz`，带 `SHA256SUMS`、`BUILD-INFO.txt`（来源 commit/日期）。
- **包内布局**：`service/`（`chrome-extension/tts-server/` 现状源码）、`python/`（重建的 standalone Python + wheels，非 conda）、`models/Qwen3-TTS-12Hz-1.7B-CustomVoice`（`mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit`，约 2.5GB）、`ecosystem.tts.config.js`、`INSTALL.md`。
- **服务接口**：`POST http://127.0.0.1:8081/v1/audio/speech`（OpenAI 兼容 TTS 请求体）→ 可播放音频（非空、时长/采样率正常）。
- **进程管理**：沿用 PM2（`nanobot-tts`，与现有 `tts-server` 管理方式一致）；TTS 独立于 nanobot，扩展直连 `:8081`。

## 4. 测试 seam（公共可观察边界）

1. **运行中服务的 HTTP 接口**（单一最高层）：
   - STT：`POST http://127.0.0.1:9090/audio/transcriptions` 上传一段中文测试音频 → 返回非空中文文字；macOS 实机 + Linux（`docker --platform linux/amd64`）各跑一次。
   - TTS：`POST http://127.0.0.1:8081/v1/audio/speech` → 返回可播放音频（非空文件、时长/采样率正常）。
2. **包与进程产物**：`build-stt.sh` / `build-tts.sh` 产出 tarball + `SHA256SUMS`（校验通过）+ `BUILD-INFO.txt`；PM2 可 start/restart/stop 两个服务；`siliconflow.apiBase` 配置落盘为 `http://localhost:9090`。

## 5. 约束与不做

- 不换 TTS 引擎（Linux 也同引擎同音色）；不做 STT large 系列模型；不把语音并入主包或 extras 包；不改 fork 代码；不验云端 ASR 回退与内网 API 连通性。
- 本契约只描述后端模块与接口，不涉及任何 UI 设计（Design=n/a 的实质落点即本文件）。
