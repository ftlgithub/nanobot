# 耘智管家语音栈安装手册（人工版）

> 说明：本文示例主机 IP 统一用 `10.0.0.10`，平台地址示例用 `10.0.0.20`（均为占位，请替换为实际环境地址）。

## 1. 文档信息

| 项 | 内容 |
|---|---|
| 适用版本 | 主包 v0.4.2、extras v0.4.2、TTS-Metax v0.4.2、ASR-Metax v0.4.2（CPU STT v0.3.5 已退役） |
| 已实测平台 | Linux：Kylin Linux Advanced Server V11 (Swan25)，x86_64，2 × MetaX N260（KMD 3.8.1）；macOS 27.0 arm64（Apple M4，24 GB）：主程序 + extras |
| 理论支持平台 | macOS arm64/x86_64（主程序、extras）；其他 x86_64 glibc 发行版：主包/extras 需 glibc ≥ 2.17；TTS/ASR（Metax）需 glibc ≥ 2.28 且具备 MetaX 显卡与对应驱动，未实测 |
| 不适用 | musl 发行版（Alpine）、Linux arm64、Windows；macOS 不支持 TTS/ASR |
| 更新日期 | 2026-12-20 |

> 建议先读 `OVERVIEW-STACK.zh-CN.md`，理清各组件的运行方式与 PM2/docker 的分工，再按本文安装。

本文覆盖三类组件：耘智管家主程序（网关 + WebUI + 扩展）、TTS（语音合成）、ASR（GPU 语音识别）。CPU STT（whisper.cpp）自 2026-12-16 起退役，不再交付。NVIDIA CUDA 平台的 TTS 不在本文范围。

> 2026-12-16 起：CPU STT（whisper.cpp，v0.3.5）已退役，不再交付；语音转写统一使用 ASR-Metax v0.4.2。文中 STT 相关章节仅作历史参考。

## 2. 这套系统是什么

```text
┌──────────────┐   HTTP/WebSocket    ┌─────────────────────────────┐
│ Chrome 扩展 / │ ──────────────────▶ │ 耘智管家网关                │
│ WebUI        │   :8765 (WS)        │  HTTP :18790 / WS :8765      │
└──────┬───────┘                     │  Agent 运行、会话、工具、记忆  │
       │                             └──────────────┬──────────────┘
       │ 直连语音端口（不经网关）                     │ OpenAI 兼容 /v1
       │                                            ▼
       │        ┌──────────────────┐        ┌──────────────────┐
       ├──────▶ │ TTS  :8081 (GPU1) │        │ 本地/云端 LLM      │
       └──────▶ │ ASR  :9100 (GPU1) │        └──────────────────┘
                └──────────────────┘
```

- **主程序**：通常部署在应用服务器；AI 主机可只装 TTS/ASR（主程序可选）。
- **可选**：TTS、ASR 按需安装。
- 语音服务与网关解耦：扩展直接访问本机（或局域网）语音端口；网关只负责对话与语音转写请求的转发。

## 3. 前置条件

| 检查项 | 要求 |
|---|---|
| 操作系统 | Linux：Kylin V11 x86_64 已实测，其他 glibc x86_64 发行版见第 1 节；macOS 27.0 arm64（Apple M4）已实测主程序/extras |
| libc | Linux：`ldd --version`，主包 ≥ 2.17，TTS/ASR ≥ 2.28；macOS 使用 Apple libc，不适用 glibc |
| 驱动 | 使用 MetaX 显卡（TTS/ASR）时：内核态驱动 KMD 3.8.1 系列；`mx-smi` 可用；`/dev/mxcd` 需 root 或 `video` 组 |
| GPU | 语音服务固定用 GPU1（GPU0 通常已部署大模型）；安装前用 `mx-smi --show-memory` 确认 GPU1 余量 ≥ 20 GB |
| 磁盘 | 主包解压约 1 GB；TTS 包 7.9 GB（解压约 13 GB）；ASR 45 MB + 模型 1.8 GB |
| 内存 | TTS 常驻约 11 GB，ASR 容器约数 GB，建议 ≥ 32 GB |
| 端口 | 18790、8765（网关）；TTS（默认 8081，可用 `TTS_PORT` 覆盖）、9100（ASR）需空闲 |
| 工具 | `tar`、`curl`、`pm2`（宿主，TTS 用）、`docker`（ASR 用） |
| 网络 | 安装全程可离线；ASR 需提前准备模型与厂商镜像 |

## 4. 交付物清单

| 文件 | 说明 |
|---|---|
| `nanobot-offline-linux-x64-v0.4.2.tar.gz` | 耘智管家主包（Linux x64） |
| `nanobot-offline-macos-arm64-v0.4.2.tar.gz` | 耘智管家主包（macOS arm64） |
| `nanobot-extras-v0.4.2.tar.gz` | 内部资产 extras（skill / CLI / MCP，跨平台） |
| `nanobot-tts-linux-x64-metax-v0.4.2.tar.gz` | TTS（Metax 版） |
| `nanobot-asr-linux-x64-metax-v0.4.2.tar.gz` | ASR（GPU，Qwen3-ASR） |
| `dct-nanobot.zip` | 浏览器扩展（Chrome ≥ 116，未打包扩展） |
| `SHA256SUMS` | 校验清单 |

先校验再安装：

```bash
shasum -a 256 -c SHA256SUMS     # macOS
sha256sum -c SHA256SUMS         # Linux
```

体积差异说明：TTS 包约 8.4 GB，是自包含包（模型、MACA 用户态、torch、Python 都在内）；ASR 包只有 45 MB，是薄包（启动脚本 + 离线依赖），运行环境依赖主机已有的厂商 vLLM 镜像（约 25 GB）与 `/data/models/Qwen3-ASR-0.6B`（约 1.8 GB）。详见 `OVERVIEW-STACK.zh-CN.md` 第 8 节。

## 5. 安装方式与顺序

**优先使用 TUI 安装向导**：它会做环境检测、参数校验、摘要确认，并在结束时生成报告，比手工执行更简单、更不容易出错。

### 5.1 TUI 安装向导（`install-stack.sh`）

```bash
cd <交付目录>
./install-stack.sh
```

在交付根目录运行（`install-stack.sh` 位于根目录）：脚本会自动在 `main/`、`voice/` 中查找对应的安装包。

向导流程：

```text
欢迎 → 环境检测（继续/重新检测/退出）
     → 组件选择（主程序 / extras / TTS / ASR）
     → 路径与端口（安装目录、数据目录、18790/8765）
     → 语音选项（TTS 目录与绑定地址、ASR 目录/模型/GPU/端口、常驻方式、局域网开放）
     → 模型配置（仅主程序：模型服务 URL、可选 API Key、获取/改选/手填/暂不配置）
     → 摘要确认（开始安装 / 返回修改 / 退出）
     → 执行（进度、失败可重试/跳过/查看日志/中止）
     → 结果与报告
```

常用非交互用法（AI/自动化）：

```bash
./install-stack.sh --check                       # 只做环境检测
./install-stack.sh --yes --components main,tts,asr --pm2 \
  --platform-url http://10.0.0.20    # 全自动安装（网关局域网访问默认开放）

# 非交互同时配置默认模型（API Key 只经环境变量传入，不进 argv）
NANOBOT_MODEL_API_KEY='<模型服务 key>' ./install-stack.sh --yes \
  --components main --model-api-base http://10.0.0.10:8000/v1 --model-id qwen3-32b
```

常用参数：`--components`、`--pm2`、`--prefix`、`--data-dir`、`--gw-port`、`--ws-port`、`--tts-host`、`--asr-gpu`、`--asr-port`、`--model-api-base`、`--model-id`、`--lan on|off`、`--platform-url`、`--resident pm2|manual`、`--report-dir`。完整列表见 `./install-stack.sh --help` 或 `INSTALL-WIZARD.zh-CN.md`。

说明：

- 向导只编排本交付内的安装包，不下载模型或镜像；ASR 需要的厂商镜像与模型目录须提前准备。
- 模型配置（仅主程序）：向导在语音屏之后出现模型配置屏，可填 OpenAI 兼容模型服务 URL（如 `http://10.0.0.10:8000/v1`）、可选 API Key（`NANOBOT_MODEL_API_KEY` 环境变量传入，留空保留已有 key），点「获取模型列表」后选择默认模型；失败可重试、手填或「暂不配置」，不阻塞安装。非交互用 `--model-api-base` / `--model-id`，未提供时按已有配置默认值或未配置继续；安装的 `model` 步骤把选择合并写入目标 `config.json`（`providers`、`modelPresets`、`agents.defaults`），写前备份、内容相同不写。
- macOS 上环境检测使用 `sw_vers` / `sysctl` / `system_profiler` / `lsof`，自动选择 `nanobot-offline-macos-arm64-v*.tar.gz`；`main` 与 `extras` 可安装，`tts` / `asr` 会标明 macOS 不支持及所需 Linux + MetaX 条件。
- 无 `whiptail` 时自动降级为纯文本问答，Ubuntu/Kylin 均可运行。
- 不会触碰主机上其他 PM2 应用。安装默认关闭网关认证：新配置写入 `"websocketRequiresToken": false`，并默认开放局域网访问（接口无鉴权，仅限可信内网，请配合防火墙来源白名单），网关在放行后重启，扩展装完即可从另一台机器连接。已有配置只在键缺失时补 `false`（写前备份为 `config.json.bak-install-stack-<时间戳>`，其它键不动）；键已是 `true` 时保留现场值，并在摘要/报告里提示改法。`--lan on` 强制开放（把 `true` 改为 `false`，改前备份）并确保放行补丁存在；`--lan off` 完整收回：移除放行补丁并把该键改回 `true`，回到「仅本机、需 token」。
- 结束后终端会给出报告路径（默认 `/tmp/install-report-<时间戳>.md`），内含服务地址、扩展配置值与转写配置片段。

### 5.2 手工安装顺序（向导不可用时）

```text
1. 校验交付物
2. 安装耘智管家主包（~2 分钟）
3. （可选）安装 extras
4. 写配置并启动网关
5. （可选）安装语音组件：TTS → ASR
6. 把网关转写指向语音服务
7. 验证清单
8. 安装浏览器扩展并配置（gatewayHost / ttsServerUrl）
9. （可选）PM2 常驻：`install-voice.sh gateway/tts install`
```

## 6. 安装耘智管家

### 6.1 安装主包

```bash
# Linux x64；macOS arm64 用 nanobot-offline-macos-arm64-v0.4.2.tar.gz，步骤相同
tar -xzf nanobot-offline-linux-x64-v0.4.2.tar.gz -C /opt/
bash /opt/nanobot-offline/install.sh ~/dct-ai
export PATH="$HOME/dct-ai/bin:$PATH"
nanobot --version      # 🐈 nanobot v0.4.2
```

安装目录就是第一个参数，可任意指定（默认当前登录用户的 `~/dct-ai`；root 登录时 `~` 即 `/root`，安装目录为 `/root` 下的 `dct-ai`）。注意程序目录与数据目录是分开的：数据目录默认 `~/.nanobot`；若希望数据也放在 `<prefix>/data`，用交互式安装指定，或启动时设 `NANOBOT_DATA_DIR=~/dct-ai/data`（`nbctl.sh` 会自动探测 `<prefix>/data`）。

也可用交互式安装（会询问安装目录、数据目录、网关与 WS 端口）：

```bash
bash /opt/nanobot-offline/install-interactive.sh
```

安装脚本把包内独立 Python 与依赖装到目标目录，全程离线；失败会整体退出，不会留半截环境，删除目录重装即可。

### 6.2 安装 extras（可选）

```bash
tar -xzf nanobot-extras-v0.4.2.tar.gz
bash nanobot-extras-v0.4.2/install-extras.sh ~/dct-ai ~/dct-ai/workspace --data-dir ~/.nanobot
```

- 第二个参数是 workspace（skill 装到 `<workspace>/skills/`）；多实例场景务必显式传。
- 使用非默认数据目录时必须加 `--data-dir`。
- 脚本幂等，可重跑；改 `config.json` 前自动备份。
- 某个 CLI 的 JS Bridge 需要 Node.js 18+，Node 不在 PATH 时用 `NODE_BIN` 指定。

### 6.3 配置与启动

最小配置 `~/.nanobot/config.json`：

```json
{
  "gateway": {"host": "0.0.0.0", "port": 18790},
  "channels": {"websocket": {"enabled": true, "host": "127.0.0.1", "port": 8765, "websocketRequiresToken": false}}
}
```

安装器默认生成上面的配置（`websocketRequiresToken: false`），并给安装目录里的 `nanobot/webui/http_utils.py` 追加局域网 bootstrap 放行补丁（标记 `nanobot-install-stack: LAN bootstrap`）。两处必须同时生效，扩展才能从另一台机器先 `GET /webui/bootstrap` 拿到 `ws_url`/`api_token` 再连 WebSocket。需要局域网访问时，把 `channels.websocket.host` 改成主机当前 IP（或 `0.0.0.0`），并在防火墙放行端口；此时接口无鉴权，仅限可信内网。`--lan off` 会移除放行补丁并把该键改回 `true`，回到仅本机、需 token。

模型二选一：云端 LLM 填 provider 与 key；本地模型填 OpenAI 兼容地址，例如：

```json
"providers": { "custom-local": { "apiBase": "http://localhost:33301/v1", "apiKey": null } },
"modelPresets": { "local": { "model": "Qwen3.6-27B-W8A8", "provider": "custom-local" } }
```

启动与检查：

```bash
bash ~/dct-ai/nbctl.sh start
bash ~/dct-ai/nbctl.sh status
bash ~/dct-ai/nbctl.sh health
curl http://127.0.0.1:18790/health      # ok
```

两个端口分工：**18790 管“机器”**（健康检查、网关启停），**8765 管“说话”**（WebUI、扩展、消息收发）。`/health` 返回 503 表示 WS 频道未运行，应查网关日志。

### 6.4 PM2 常驻（可选，与其他应用共存的主机推荐）

目标主机上如果已有其他 PM2 应用（由别的安装脚本管理），用 `install-voice.sh` 把网关/TTS 纳入 PM2 常驻。它遵循与 Node-RED 安装脚本相同的隔离原则：

- 只启动、停止、删除**它自己创建的应用**（按应用名 + 脚本路径双重校验，同名外部应用直接拒绝）；
- **绝不**执行 `pm2 save`、`pm2 resurrect`、`pm2 kill`、`pm2 delete all`、`pm2 update`、`pm2 startup`，不改动 `dump.pm2`；
- 开机自启为每个应用单独建一个 systemd 单元（`nanobot-gateway.service` 等），开机时只执行 `pm2 start <配置文件> --only <应用名>`；
- 不需要某个组件就不安装，互不影响。

```bash
cd <交付目录>/voice
bash install-voice.sh gateway install     # 网关进 PM2（会接管现有 nbctl 守护进程）
bash install-voice.sh tts install         # TTS 进 PM2
bash install-voice.sh asr install         # ASR（docker，非 PM2）
bash install-voice.sh status             # PM2 列表 + 端口健康 + systemd 单元
bash install-voice.sh gateway uninstall  # 只移除自己的应用与单元
```

可用环境变量：`NANOBOT_PREFIX`、`NANOBOT_DATA_DIR`、`PM2_NS`（默认 `nanobot`）、`TTS_DIR`、`ASR_DIR`、`TTS_HOST`、`TTS_PORT`、`SYSTEMD=auto|yes|no`。

安装后的 PM2 应用名：

| 组件 | PM2 应用名 | systemd 单元 |
|---|---|---|
| 网关 | `nanobot-gateway` | `nanobot-gateway.service` |
| TTS | `nanobot-tts` | `nanobot-tts.service` |
| ASR | 非 PM2（容器 `qwen3-asr`） | docker `--restart` |

注意：网关进入 PM2 后，日常用 `pm2 restart nanobot-gateway` 管理，不要再执行 `nbctl.sh start`（两者会争抢同一端口）。

### 6.5 安装浏览器扩展（桌面端，可选）

扩展安装在**使用平台的电脑**上（Chrome 或 Edge，Chrome ≥ 116），不是服务器。安装包 `dct-nanobot.zip` 随本次交付一起提供（见第 4 节），为未打包扩展（manifest v3）。

步骤：

1. 解压到一个固定目录（**不要删除**，Chrome 直接从该目录加载）：

```bash
mkdir -p ~/dct-extension
unzip -o <交付目录>/dct-nanobot.zip -d ~/dct-extension
# 确认 ~/dct-extension/manifest.json 存在
ls ~/dct-extension/manifest.json
```

2. 打开 `chrome://extensions`（Edge 为 `edge://extensions`），打开右上角「开发者模式」。
3. 点「加载已解压的扩展程序」，选择 `~/dct-extension`（含 `manifest.json` 的那一层）。
4. 点扩展的「详情」→「扩展程序选项」，填写：

| 选项 | 示例 |
|---|---|
| 平台地址 | `http://10.0.0.20` |
| 网关地址 | `10.0.0.10:8765` |
| TTS 服务地址 | `http://10.0.0.10:8081` |

5. 验证：打开平台页面，扩展面板能连上网关；点 TTS 播放能听到声音。

更新扩展：把新的 `dct-nanobot.zip` 解压覆盖到同一目录，在 `chrome://extensions` 点该扩展的刷新按钮即可。

## 7. 安装语音组件

### 7.1 TTS（语音合成，Metax GPU）

前置：KMD 3.8.1、GPU1 有余量。

```bash
tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-tts-linux-x64-metax-v0.4.2
pm2 start ecosystem.tts.config.js       # PM2 名：nanobot-tts
pm2 logs nanobot-tts --lines 30
```

- 冷启动约 50 秒；日志出现 `CUDA graph captured!` 与 `Talker CUDA graph captured!` 后就绪。
- 验证：`curl http://127.0.0.1:8081/health` → `{"status":"ok"}`。
- 试合成（`language` 只能取 `auto`、`chinese`、`english` 等，**不要传 `zh`**）：

```bash
curl -s -X POST http://127.0.0.1:8081/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{"input":"测试","stream":true,"language":"auto"}' -o /tmp/t.b64
```

- 端口默认 8081，若被其他程序占用，用 `TTS_PORT=<端口>` 启动（扩展里的 TTS 地址也要改成同一端口）。
- 默认只监听 `127.0.0.1`。需要局域网访问（如扩展在别的电脑上）时：

```bash
TTS_HOST=0.0.0.0 TTS_PORT=8081 pm2 restart nanobot-tts --update-env
# 并在防火墙放行：firewall-cmd --permanent --add-port=8081/tcp && firewall-cmd --reload
```

### 7.2 STT（CPU 转写，whisper.cpp）— 已退役

2026-12-16 起不再交付，语音转写统一使用 ASR（7.3）。现场如仍有旧版 STT，可用 `pm2 delete nanobot-stt` 停用。

### 7.3 ASR（GPU 语音识别，Qwen3-ASR + vLLM，推荐）

前置（目标机需自行准备，交付包不含）：

- 厂商镜像：`cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64`
- 模型目录：`/data/models/Qwen3-ASR-0.6B`（含 `config.json` 与 `*.safetensors`）

```bash
tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-asr-linux-x64-metax-v0.4.2
./start-asr.sh start       # 首次约 4–5 分钟（torch.compile + 图捕获）
./start-asr.sh status
./start-asr.sh logs
./start-asr.sh stop
```

- 容器名 `qwen3-asr`，宿主仅监听 `127.0.0.1:9100`，固定 GPU1，显存约 9 GB，`--restart unless-stopped`。
- 验证：

```bash
curl -s http://127.0.0.1:9100/health
curl -s -X POST http://127.0.0.1:9100/v1/audio/transcriptions \
  -F "file=@/tmp/sample.wav;type=audio/wav" -F model=Qwen3-ASR-0.6B
```

- 实测：2.6 秒音频约 0.3–0.4 秒，28 秒音频约 0.8 秒。
- 需要局域网访问时，自行改 `-p` 发布地址为 `0.0.0.0:9100` 并放行防火墙（接口无鉴权，测试完请收回）。

### 7.4 把网关转写指向语音服务

编辑实例的 `config.json`（实例中为 `~/dct-ai/data/config.json`），ASR 示例：

```json
"transcription": {
  "enabled": true,
  "provider": "siliconflow",
  "model": "Qwen3-ASR-0.6B",
  "maxDurationSec": 120,
  "maxUploadMb": 25
},
"providers": {
  "siliconflow": { "apiKey": "not-needed", "apiBase": "http://localhost:9100/v1" }
}
```

（CPU STT 已退役，不再提供该回退。）修改前先备份，改完重启网关：

```bash
cp config.json config.json.bak-$(date +%Y%m%d-%H%M%S)
bash nbctl.sh restart
```

## 8. 验证清单

全部通过才算安装成功：

1. `nanobot --version` 输出版本号。
2. `curl http://127.0.0.1:18790/health` → `ok`。
3. `curl http://127.0.0.1:8765/webui/bootstrap` → 200 且返回 token。
4. WebUI 能打开并建立会话。
5. TTS：`/health` ok，短句合成返回 base64 WAV。
6. ASR：转写接口返回正确中文文本。
7. 网关转写：`transcription` 指向语音服务后，扩展语音输入得到文字。
8. 扩展对接：options 中平台地址、网关地址、TTS 地址正确，点击播放能听到声音。

## 9. 端口与资源一览

| 服务 | 端口 | 进程管理 | GPU | 显存 | 启动耗时 |
|---|---|---|---|---|---|
| 耘智管家网关 HTTP | 18790 | `nbctl.sh` | — | — | 数秒 |
| 耘智管家网关 WS / WebUI | 8765 | `nbctl.sh` | — | — | 数秒 |
| TTS | 8081（`TTS_PORT`） | PM2 `nanobot-tts` | GPU1 | 约 6 GB | 约 50 秒 |
| ASR | 9100 | 容器 `qwen3-asr` | GPU1 | 约 9 GB | 4–5 分钟 / 重启约 140 秒 |

## 10. 常见问题

| 现象 | 原因与处理 |
|---|---|
| TTS 启动很慢 / 日志停在 `Capturing CUDA graph for predictor...` | 缺少 `MACA_MPS_MODE=1` 会静默挂死；包里 PM2 配置已内置，勿删 |
| 日志出现 `SoX could not be found!` | 无害告警，短文本合成不受影响 |
| `Unsupported languages: ['zh']` | `language` 改为 `auto` 或 `chinese` |
| `Dimension out of range (... got 2)` 或 `MimiConfig has no rope_theta` | transformers 版本不对；TTS 包已锁 5.15.1 并带 `sitecustomize.py` 补丁，勿升级 |
| 9100 `/health` 不通但容器在运行 | 容器内 `vllm serve` 必须绑 `0.0.0.0`；`start-asr.sh` 已处理 |
| ASR 启动报 `Invalid or unsupported audio file` | 容器缺 `soundfile`/`av`；`start-asr.sh` 从 wheelhouse 离线安装 |
| 扩展连不上网关 | 检查 `gatewayHost` 是否为**当前**主机 IP:8765；主机 IP 变化后需同步修改 `channels.websocket.host` 与扩展选项 |
| TTS 进程 CPU 约 100% | PM2 按单核计，实测约 1.2 核（16 核的 ~7%）；MACA 运行时在 MPS 模式下的忙等轮询，属平台特性。容器化不能消除：ASR 容器内的 vLLM 引擎同样约 145% CPU |
| TTS 进程内存约 11 GB | 宿主 RSS（权重暂存 + MACA 库 + torch 缓存），稳定不增长，不是泄漏 |
| `mx-smi` 看不到 ASR 进程 | 用 `mx-smi --show-process` 看 `VLLM::EngineCor` 条目；容器进程在独立命名空间 |
| 端口被占 | 用 `ss -ltnp` 过滤目标端口找到进程后停掉，或用 `ASR_PORT` 等环境变量换端口 |

## 11. 停止、升级、卸载与回滚

### 11.1 一键卸载（`uninstall-stack.sh`）

```bash
cd <交付目录>
./uninstall-stack.sh                        # 交互：默认全选已安装组件，可取消勾选要保留的
./uninstall-stack.sh --yes                  # 非交互：删除全部本栈服务，保留程序与数据
./uninstall-stack.sh --yes --keep tts        # 保留 TTS
./uninstall-stack.sh --yes --purge          # 同时删除程序文件
./uninstall-stack.sh --yes --purge-data     # 同时删除数据（配置/会话/workspace，不可恢复）
```

- 默认删除全部已安装组件（网关、TTS、STT、ASR 容器），可在清单里取消勾选以保留。
- 只操作本栈的应用、systemd 单元和 ASR 容器；同名但不属于本栈的 PM2 应用会被拒绝并保留。
- TTS/STT 的 PM2 应用与程序目录只有落在本实例安装目录（`--prefix`）之下时才停止/删除；落在宿主机默认 `/opt/…` 或其它实例路径时按「不属于本栈，保留」处理（fail-closed），整体卸载仍以 0 退出。
- **卸载会先停网关并确认端口释放**：按 PM2 应用（`pm2 delete`，先校验归属）→ systemd 单元（`systemctl disable --now` + 删单元）→ `nanobot gateway stop` 依次尝试，全部尝试后复查 18790 与 8765；两个端口都空了才算停掉，之后才删除程序目录与数据目录。
- 状态文件（`<数据目录>/run/gateway*.json`）已丢失时，会从 18790/8765 反查监听进程，只有命令行含 `nanobot` 与 `gateway` 且 `--config`/`--workspace` 指向本实例才发 `SIGTERM`；对不上只提示、不发信号（不会用 `pkill -f nanobot` 这类模糊匹配）。
- 网关停不掉（权限不足、进程不响应、pid 与命令行对不上）时：打印中文提示，包含 pid、命令行原文与下一步命令（`kill <pid>`、`pm2 delete <name>`、`systemctl stop <unit>`），**跳过所有删除并以非零退出**，调用方可据此判断卸载未完成；`rm -rf` 没有真正删掉目录（如 `Directory not empty`）同样按失败返回非零。
- 数据目录默认保留；只有显式 `--purge-data` 才删除。
- 程序文件默认保留；`--purge` 才删除（若数据目录在安装目录内，会先保留安装目录）。
- 保留网关却要求删除文件（`--keep gateway --purge --purge-data`）会被端口门禁拒绝：网关仍占用 18790/8765，卸载以非零退出且不删除任何目录，属预期；要清理文件请先停掉网关，或去掉 `--keep gateway`。

### 11.2 手工停止

```bash
# 语音
pm2 delete nanobot-tts
/opt/nanobot-asr-linux-x64-metax-v0.4.2/start-asr.sh stop

# 网关（三种常驻方式任选其一）
bash nbctl.sh stop
"$PREFIX/bin/nanobot" gateway stop --workspace "$PREFIX/data/workspace" --config "$PREFIX/data/config.json"
pm2 delete nanobot-gateway
systemctl stop nanobot-gateway.service

# 状态文件已丢失、上面都找不到进程时，按端口反查
ss -ltnp | grep -E ':(18790|8765)\b'
kill <pid>
```

- 升级：解压新包到新目录，保留数据目录（`~/.nanobot` 或 `<prefix>/data`），启动新实例验证后再删旧目录。
- 回滚：重新指向旧目录启动即可；语音服务回滚只需 `pm2 start` 旧目录的配置。
- 完全卸载：删除程序目录与数据目录（自包含，无系统残留）。

## 12. 附录

### 12.1 常见路径

| 内容 | 路径 |
|---|---|
| 主程序 | `~/dct-ai`（示例）或 `~/dct-ai` |
| 数据/配置 | `~/.nanobot` 或 `<prefix>/data` |
| TTS | `/opt/nanobot-tts-linux-x64-metax-v0.4.2` |
| ASR | `/opt/nanobot-asr-linux-x64-metax-v0.4.2` |
| ASR 模型 | `/data/models/Qwen3-ASR-0.6B` |
| 浏览器扩展安装包 | `<交付目录>/dct-nanobot.zip` |
| 扩展解压目录（示例） | `~/dct-extension` |

### 12.2 扩展选项

| 选项 | 示例 |
|---|---|
| 平台地址 `donghuanUrls` | `http://10.0.0.20` |
| 网关 `gatewayHost` | `10.0.0.10:8765` |
| TTS `ttsServerUrl` | `http://10.0.0.10:8081` |

### 12.3 相关文档

- `交付说明.md`（交付根）：完整交付说明
- `voice/语音交付说明.md`（交付根）：TTS/ASR 语音包说明
- `INSTALL-WIZARD.zh-CN.md`：TUI 安装向导说明

### 12.4 术语

| 术语 | 含义 |
|---|---|
| TTS | 文本转语音（合成） |
| STT | 语音转文本（CPU whisper.cpp，已退役） |
| ASR | 自动语音识别（本方案指 GPU 上的 Qwen3-ASR） |
| MACA | 沐曦 GPU 软件栈（对标 CUDA） |
| KMD | 沐曦内核态驱动 |
| RTF | 实时率，合成/识别 1 秒音频所需时间，小于 1 为实时 |
