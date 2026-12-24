# 耘智管家语音栈安装手册（AI 代理版）

> 说明：本文示例主机 IP 统一用 `10.0.0.10`，平台地址示例用 `10.0.0.20`（均为占位，请替换为实际环境地址）。

## 0. 用途与约定

本文件供编码代理（OpenCode / Codex / Claude 等）在目标主机上执行安装、验证与排障。概念与运行方式先看 `OVERVIEW-STACK.zh-CN.md`。执行原则：

> 2026-12-16 起：CPU STT（whisper.cpp，v0.3.5）已退役，不再交付；语音转写统一使用 ASR-Metax v0.4.2。文中 STT 相关章节仅作历史参考。

1. 先探测，后动作：每次安装前运行第 2 节的探测命令，已存在的组件不重复安装。
2. 每个命令块都可直接执行；尖括号 `<...>` 为需要按环境替换的占位符。
3. 每个阶段都有「成功判据」。判据不满足时停止并进入第 10 节的排障决策表，不要盲目重试。
4. 不要修改与本次任务无关的服务（尤其是 GPU0 上的 vLLM 容器）。
5. 需要用户决策时（端口冲突、GPU 余量不足、缺少模型或镜像），先停下询问，不要自行猜测。

参考部署（已实测，以 root 登录，`~` 即 `/root`）：Kylin V11，主机 IP `10.0.0.10`，主程序 `~/dct-ai`，数据 `~/dct-ai/data`，TTS `/opt/nanobot-tts-linux-x64-metax-v0.4.2`，ASR `/opt/nanobot-asr-linux-x64-metax-v0.4.2`。

## 1. 组件与端口

| 组件 | 端口 | 管理方式 | GPU | 依赖 |
|---|---|---|---|---|
| 耘智管家网关 HTTP | 18790 | `nbctl.sh` | — | 独立 Python |
| 耘智管家网关 WS/WebUI | 8765 | `nbctl.sh` | — | 同上 |
| TTS | 8081（`TTS_PORT`） | PM2 `nanobot-tts` | GPU1 | KMD 3.8.1、MACA（随包） |
| ASR | 9100 | docker `qwen3-asr` | GPU1 | 厂商镜像、模型目录 |

## 2. 环境探测（必须先做）

```bash
uname -m && ldd --version | head -1
grep -E "^(NAME|VERSION)=" /etc/os-release
command -v mx-smi && mx-smi -L && mx-smi --show-memory | grep -E "GPU#|vis_vram usage"
command -v docker && docker ps --format '{{.Names}} {{.Status}}'
command -v pm2 && pm2 ls
ss -ltnp 2>/dev/null | grep -E ':(18790|8765|8081|9100)\b'
df -h / /opt /data 2>/dev/null; free -g
# macOS 对应探测：sw_vers; sysctl -n hw.memsize; sysctl -n machdep.cpu.brand_string;
# system_profiler SPDisplaysDataType | grep "Chipset Model"; lsof -nP -iTCP:<port> -sTCP:LISTEN
```

说明：`install-stack.sh --check` 已封装以下判断；在 macOS 上操作系统显示 `macOS <版本>`、C 库显示 `Apple libc（macOS，不适用 glibc）`、显卡按 `system_profiler` 的 `Chipset Model` → `sysctl -n machdep.cpu.brand_string` 解析，端口用 `lsof` 检测。

判读：

| 输出 | 含义 | 动作 |
|---|---|---|
| Linux x86_64 + glibc ≥ 2.17 | 主包/extras 可装 | 继续 |
| macOS arm64/x86_64 | 主程序 + extras 可装 | 用 `install-stack.sh`（自动选 macOS 包）；TTS/ASR 不可装 |
| glibc < 2.28（Linux） | TTS/ASR 不可装（torch manylinux_2_28） | 只装主包，告知用户 |
| 有 `mx-smi` 且有 2 张 MetaX 显卡 | Metax 平台 | 用 Metax 版 TTS/ASR |
| 有 NVIDIA 卡（`nvidia-smi`） | CUDA 平台 | 转 NVIDIA CUDA 版 TTS 方案，不要用 Metax 包 |
| GPU1 `vis_vram usage` > 60% | 余量不足 | 询问用户或调低 `ASR_GPU_MEM`/`ASR_GPU` |
| 端口已被占用 | 冲突 | 换端口（环境变量）或询问用户 |
| `pm2` 不存在 | 缺工具 | 先装 node/pm2，或改用前台方式验证 |

## 3. 交付物与校验

```bash
cd <交付目录>
sha256sum -c SHA256SUMS        # Linux；macOS 用 shasum -a 256 -c
```

| 文件 | 用途 |
|---|---|
| `nanobot-offline-linux-x64-v0.4.2.tar.gz` | 主包（Linux x64） |
| `nanobot-offline-macos-arm64-v0.4.2.tar.gz` | 主包（macOS arm64） |
| `nanobot-extras-v0.4.2.tar.gz` | extras（跨平台） |
| `nanobot-tts-linux-x64-metax-v0.4.2.tar.gz` | TTS |
| `nanobot-asr-linux-x64-metax-v0.4.2.tar.gz` | ASR |
| `dct-nanobot.zip` | 浏览器扩展（Chrome ≥ 116，未打包） |

任一校验失败：停止，重新获取文件，不要使用。

## 4. 决策树：装哪些组件

```text
需要对话/WebUI/扩展？          → 必装：nanobot 主包（+ extras 可选）
需要语音合成？                → 加 TTS
需要语音输入（转文字）？
  ├─ 有 MetaX 显卡（mx-smi）、GPU1 余量 ≥20GB → 优先 ASR（快、准）
  ├─ 无 GPU                   → 无法部署 ASR（CPU STT 已退役），先询问用户
  └─ 需要方言/多语种强识别   → ASR
需要局域网访问语音端口？      → 设 TTS_HOST=0.0.0.0 + 防火墙白名单
主机是 NVIDIA？              → TTS 用 CUDA 版，ASR 用 NVIDIA ASR 方案（不在本手册）
```

## 5. 安装耘智管家主包

### 5.1 推荐入口：一键向导 `install-stack.sh`

优先用向导编排安装（它内部调用下面的解压/安装步骤，并做检测、校验和报告）：

```bash
cd <交付目录>
./install-stack.sh --check                       # 只检测，不改文件
./install-stack.sh --yes --components main,tts,asr --pm2 \
  --platform-url <平台URL>                        # 全自动（局域网访问默认开放）
```

成功判据：退出码 0；末行 `RESULT: components=... steps=... failed=0 report=<路径>`；报告含服务地址、扩展配置值与转写片段。

- 交互模式直接运行 `./install-stack.sh`（无 whiptail 时自动纯文本）。
- 在交付根目录运行（`install-stack.sh` 位于根目录）：脚本会在 `main/`、`voice/` 中查找安装包；macOS 自动选择 `nanobot-offline-macos-<arch>-v*.tar.gz`，`--check` 中 main/extras 可安装、TTS/ASR 显示 macOS 原因。
- 向导不会下载模型/镜像；ASR 的厂商镜像与模型目录须提前就位。
- 默认关闭网关认证：全新安装写入 `channels.websocket.websocketRequiresToken: false`，并默认开放局域网 bootstrap（接口无鉴权，仅限可信内网，须配防火墙来源白名单），装完扩展即可从另一台机器连接。已有配置只在键缺失时补 `false`（写前备份，其它键不动），键为 `true` 时保留现场值并在摘要里提示改法；`--lan on` 强制改为 `false` 且确保放行补丁存在，`--lan off` 移除放行补丁并把该键改回 `true`。

### 5.2 手工安装主包

前置检查：端口 18790/8765 空闲；磁盘 ≥ 2 GB。

```bash
# Linux x64；macOS arm64 用 nanobot-offline-macos-arm64-v0.4.2.tar.gz
tar -xzf nanobot-offline-linux-x64-v0.4.2.tar.gz -C /opt/
bash /opt/nanobot-offline/install.sh ~/dct-ai
export PATH="$HOME/dct-ai/bin:$PATH"
nanobot --version
```

成功判据：输出 `🐈 nanobot v0.4.2`。

非交互全新实例（脚本/代理场景）：

```bash
NANOBOT_PREFIX=~/nb NANOBOT_DATA_DIR=~/nb-data \
  NANOBOT_GW_PORT=18831 NANOBOT_WS_PORT=18832 \
  NANOBOT_START_GW=no NANOBOT_WRITE_RC=no \
  bash /opt/nanobot-offline/install-interactive.sh --yes
```

extras（可选）：

```bash
tar -xzf nanobot-extras-v0.4.2.tar.gz
bash nanobot-extras-v0.4.2/install-extras.sh ~/dct-ai ~/dct-ai/workspace --data-dir ~/.nanobot
```

约束：多实例时显式传 workspace 与 `--data-dir`；Node 不在 PATH 时设 `NODE_BIN`；不要用两个网关共享同一 workspace，也不要复用端口。

### 5.3 PM2 常驻（隔离式，可选）

宿主机已有其他 PM2 应用时，用 `install-voice.sh` 管理本栈应用。安全约束已内建：只操作自己的应用名（按 `pm_exec_path` 校验归属，同名外部应用直接失败退出）；禁止全局 PM2 命令；每个应用一个独立 systemd 单元，不碰 `dump.pm2`。

前置（脚本不安装程序，只负责常驻、开机自启与隔离）：

- 主包已安装：`<prefix>/python/bin/nanobot` 可执行；
- 数据目录已有 `config.json`（脚本据此确定端口、workspace 与配置路径）；
- TTS 包已解压到 `TTS_DIR`（默认 `/opt/nanobot-tts-linux-x64-metax-v0.4.2`）；
- ASR 包已解压到 `ASR_DIR`（仅 `asr install` 需要）；
- 18790/8765 未被其他程序占用；写 systemd 单元需 root 或 sudo。

```bash
cd <交付目录>/voice
bash install-voice.sh gateway install
bash install-voice.sh tts install
bash install-voice.sh asr install
bash install-voice.sh status
bash install-voice.sh gateway uninstall
```

成功判据：`pm2 ls` 只新增 `${PM2_NS:-nanobot}-gateway`（或对应 TTS 名），其他应用状态不变；`curl http://127.0.0.1:18790/health` 返回 `ok`；`systemctl is-enabled nanobot-gateway.service` 为 `enabled`。

注意：`asr install` 只是转发调用 `start-asr.sh start`，ASR 始终是 docker 容器（`qwen3-asr`），不进 PM2；`gateway install` 前网关不必在运行，若已在运行脚本会先停掉旧的 `nbctl` 守护进程再接管。

约束：

- 网关进入 PM2 后，不要再运行 `nbctl.sh start`（端口冲突）；用 `pm2 restart nanobot-gateway`。
- 脚本失败时的安全行为：发现同名非本栈应用 → 退出且不执行任何 `pm2 start/delete`。
- `SYSTEMD=no` 可跳过开机单元（容器或非 systemd 环境）。

### 5.4 浏览器扩展（可选，桌面端）

位置：用户桌面 Chrome/Edge（Chrome ≥ 116），不在服务器上。安装包 `<交付目录>/dct-nanobot.zip`（随交付提供，manifest v3）。

```bash
mkdir -p ~/dct-extension
unzip -o <交付目录>/dct-nanobot.zip -d ~/dct-extension
python3 -c 'import json; json.load(open("'"$HOME"'/dct-extension/manifest.json"))' && echo manifest_ok
```

人工步骤（GUI，无法可靠自动化）：`chrome://extensions` → 开发者模式 → 加载已解压的扩展程序 → 选择 `~/dct-extension`。

配置（扩展选项页）：平台地址 `donghuanUrls`、网关 `gatewayHost=<主机IP>:8765`、TTS `ttsServerUrl=http://<主机IP>:8081`。

成功判据：扩展 Service Worker 控制台出现 `[NanobotWS] Connected`；页面内 TTS 播放有声音。

约束：解压目录不可删除（Chrome 从该目录加载）；manifest 的 `host_permissions` 已含 `http://*/*`，可访问局域网 TTS；更新时覆盖解压目录后在扩展页点刷新。

配置（`<data-dir>/config.json`，先备份）：

```json
{
  "gateway": {"host": "0.0.0.0", "port": 18790},
  "channels": {"websocket": {"enabled": true, "host": "<当前主机IP>", "port": 8765}}
}
```

修改后用 `python3 -m json.tool config.json` 校验，再：

```bash
bash <prefix>/nbctl.sh restart
bash <prefix>/nbctl.sh status
curl -s http://127.0.0.1:18790/health
```

成功判据：`/health` 返回 `ok`（WS 频道未运行时返回 503）。

## 6. 安装 TTS（Metax）

前置：`mx-smi` 可用、GPU1 余量 ≥ 10 GB、KMD 3.8.1。

```bash
tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-tts-linux-x64-metax-v0.4.2
pm2 start ecosystem.tts.config.js
# 轮询就绪（约 50 秒）
for i in $(seq 1 40); do curl -s -m 2 http://127.0.0.1:8081/health && break; sleep 3; done
curl -s -X POST http://127.0.0.1:8081/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{"input":"你好，这是安装测试","stream":true,"language":"auto"}' -o /tmp/tts.b64
```

成功判据：`/health` 为 `{"status":"ok"}`；日志有 `CUDA graph captured!` 与 `Talker CUDA graph captured!`；`/tmp/tts.b64` 非空（多行 base64 WAV）。

TTS 端口可用 `TTS_PORT` 覆盖（默认 8081）；扩展的 TTS 地址必须使用同一端口。

必须保留的环境变量：`MACA_MPS_MODE=1`、`MACA_VISIBLE_DEVICES=1`、`CUDA_VISIBLE_DEVICES=1`、`PYTHONPATH=<pkg>/service`、`MACA_PATH`、`LD_LIBRARY_PATH`（含 `maca/lib`、`maca/lib64`、`maca/mxgpu_lib`）。缺少 `MACA_MPS_MODE` 时图捕获会静默挂死（CPU 100%、GPU 0%、无报错）。

局域网访问（仅测试）：`TTS_HOST=0.0.0.0 TTS_PORT=8081 pm2 restart nanobot-tts --update-env` + 防火墙白名单。接口无鉴权，测试后恢复。

## 7. 安装 ASR

### 7.1 STT（CPU）— 已退役

CPU STT（whisper.cpp，v0.3.5）自 2026-12-16 起不再交付，语音转写统一使用 ASR（7.2）。旧安装可用 `pm2 delete nanobot-stt` 停用。

### 7.2 ASR（GPU）

前置（需用户/环境已提供，代理不可自行下载 25 GB 镜像）：

```bash
docker image inspect cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64 >/dev/null && echo image_ok
test -f /data/models/Qwen3-ASR-0.6B/config.json && ls /data/models/Qwen3-ASR-0.6B/*.safetensors && echo model_ok
```

安装与启动：

```bash
tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-asr-linux-x64-metax-v0.4.2
./start-asr.sh start          # 首次 4–5 分钟；脚本会等到 /health
./start-asr.sh status
curl -s -X POST http://127.0.0.1:9100/v1/audio/transcriptions \
  -F "file=@/tmp/sample.wav;type=audio/wav" -F model=Qwen3-ASR-0.6B
```

成功判据：`/health` 200；转写返回正确中文文本；`mx-smi --show-process` 显示 GPU1 上约 9 GB 的 `VLLM::EngineCor`。参考性能：2.6 s 音频 0.3–0.4 s，28 s 音频约 0.8 s。

可覆盖变量：`ASR_NAME`、`ASR_IMAGE`、`ASR_MODEL_DIR`、`ASR_GPU`、`ASR_PORT`、`ASR_GPU_MEM`、`ASR_MAX_LEN`、`ASR_WHEELHOUSE`、`ASR_WAIT`。

## 8. 网关转写配置

编辑 `<data-dir>/config.json`（先 `cp config.json config.json.bak-$(date +%Y%m%d-%H%M%S)`）：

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
  "siliconflow": { "apiKey": "not-needed", "apiBase": "http://localhost:9100/v1" }
}
```



步骤：备份 → 修改 → `python3 -m json.tool` 校验 → `nbctl.sh restart` → 第 9 节验收。

## 9. 端到端验收

```bash
# 1 网关
curl -s http://127.0.0.1:18790/health
# 2 WebUI bootstrap
curl -s http://127.0.0.1:8765/webui/bootstrap | head -c 200
# 3 TTS
curl -s http://127.0.0.1:8081/health
# 4 ASR
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9100/health
# 5 网关转写链路（用部署的内嵌 Python，不依赖外部包）
<prefix>/python/bin/python3 - <<'PY'
import asyncio
from pathlib import Path
from nanobot.config.loader import load_config
from nanobot.audio.transcription import resolve_transcription_config, transcribe_audio_file
cfg = load_config(Path("<data-dir>/config.json"))
eff = resolve_transcription_config(cfg)
print(eff.provider, eff.api_base, eff.model)
print(asyncio.run(transcribe_audio_file("/tmp/sample.wav", eff)))
PY
```

期望：`ok`；bootstrap 含 `token` 与 `ws_url`；`{"status":"ok"}`；`200`；最后一行是正确中文文本且 `api_base` 指向所选语音服务。

## 10. 排障决策表

| 症状 | 检查 | 判据 | 修复 |
|---|---|---|---|
| TTS 启动卡住，CPU 100%、GPU 0% | 日志最后一行 | `Capturing CUDA graph...` 长时间不动 | 确认 `MACA_MPS_MODE=1`；`pm2 restart --update-env` |
| TTS 报 `Dimension out of range` | `python -c "import transformers;print(transformers.__version__)"` | 不是 5.15.1 | 恢复包内版本，勿升级；确认 `PYTHONPATH` 指向 `service/` |
| TTS 报 `MimiConfig ... rope_theta` | 同上 | 5.17+ | 降回 5.15.1 |
| `Unsupported languages: ['zh']` | 请求体 | `language=zh` | 改 `auto` 或 `chinese` |
| ASR `/health` 000 但容器 Up | `docker exec <name> curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9100/health` | 容器内 200 | 容器内需绑 `0.0.0.0`，重建容器 |
| ASR 400 `Invalid or unsupported audio file` | `docker exec <name> python -c "import soundfile"` | 缺失 | 用 wheelhouse 安装 `soundfile`、`av` 后重启 |
| ASR 启动 OOM / KV cache 不足 | 日志 `KV cache is needed` | 显存不够 | 降 `ASR_MAX_LEN` 或升 `ASR_GPU_MEM` |
| 网关转写超时 | 直接打语音端口计时 | > 60 s | 换 ASR；或换 small 模型 |
| 扩展连不上 | `ss -ltnp` 后过滤 8765；扩展 options | 监听 IP ≠ 扩展配置 IP | 改 `channels.websocket.host` 与扩展 `gatewayHost` |
| 扩展能连但 TTS 无声 | options `ttsServerUrl` | 不是当前主机 | 改为 `http://<主机IP>:8081` |
| 主机 IP 变化后异常 | `ip -4 addr` | 与配置不一致 | 同步 config、扩展选项、防火墙规则 |
| `pip download` 超时 | 镜像配置 | aliyun 慢 | 加 `-i https://pypi.org/simple --timeout 120 --retries 5` |

## 11. 回滚

一键卸载（只操作本栈组件；同名外部应用拒绝）：

```bash
cd <交付目录>
./uninstall-stack.sh --yes                 # 删除全部本栈服务，保留程序与数据
./uninstall-stack.sh --yes --keep tts       # 保留 TTS
./uninstall-stack.sh --yes --purge         # 同时删除程序文件
./uninstall-stack.sh --yes --purge-data    # 同时删除数据（不可恢复）
```

成功判据：退出码 0；`pm2 ls` 中本栈应用消失、其他应用状态不变；报告中无失败项。

手工回滚：

```bash
pm2 delete nanobot-tts
/opt/nanobot-asr-linux-x64-metax-v0.4.2/start-asr.sh stop
bash <prefix>/nbctl.sh stop
# 恢复上一次备份的 config.json 后重启
rm -rf /opt/nanobot-tts-linux-x64-metax-v0.4.2 /opt/nanobot-asr-linux-x64-metax-v0.4.2
```

语音组件不写宿主系统配置，回滚无系统残留。主包回滚：指向旧安装目录启动即可，数据目录保留。

## 12. 约束与红线

1. 不要升级 TTS 包内的 `transformers`（5.15.1 + `sitecustomize.py` 是验证过的组合）。
2. 不要关闭 `MACA_MPS_MODE`（图捕获会挂死）。
3. 不要动 GPU0 上的现有服务；语音组件固定 GPU1。
4. 不要默认把无鉴权的 8081/9100 暴露到局域网；需要时加防火墙白名单并在测试后恢复。
5. 不要用两个网关实例共享同一 workspace，也不要复用同一对端口。
6. 不要把厂商镜像、模型权重打进交付包（体积与许可原因）。
7. 修改任何 `config.json` 前必须备份并做 JSON 语法校验。

## 13. 附录

### 13.1 版本矩阵（已实测组合）

| 组件 | 版本 |
|---|---|
| OS | Kylin V11 (Swan25)，glibc 2.38 |
| KMD | 3.8.1 |
| MACA 用户态 | 3.8.2.6（TTS 随包；ASR 在镜像内） |
| torch / torchaudio | 2.10.0+metax3.8.2.2 / 2.4.1+metax3.8.2.2 |
| transformers | 5.15.1（+ 动态缓存补丁） |
| vLLM (Metax) | 0.25.0 |
| faster-qwen3-tts | 0.4.0 |
| speech-to-speech | 0.2.12 |
| Qwen3-TTS | Qwen3-TTS-12Hz-1.7B-CustomVoice (bf16) |
| Qwen3-ASR | Qwen3-ASR-0.6B |

### 13.2 历史验收数据（Metax N260）

| 项 | 数值 |
|---|---|
| TTS 10 次中位 RTF | 0.726（首包 0.553 s，最大 0.760） |
| TTS 长文本 217 字 | 43.17 s 音频，RTF 0.692 |
| TTS 显存 | 约 6 GB（GPU1） |
| TTS 启动 | 约 50 s；restart 38 s |
| ASR 2.6 s 音频 | 0.31–0.42 s |
| ASR 28.2 s 音频 | 0.81 s |
| ASR 显存 | 约 9 GB（GPU1） |
| ASR 启动 | 4–5 分钟；带缓存重启约 140 s |
| 24 h 稳定性 | 无 ≥85 ℃ 采样；GPU0 最高 82 ℃、GPU1 最高 73 ℃；功耗峰值 216 W/90 W（上限 248 W） |

### 13.3 文件索引

| 内容 | 路径 |
|---|---|
| 主包/完整交付说明 | `交付说明.md`（交付根） |
| TTS/ASR 语音包说明 | `voice/语音交付说明.md`（交付根） |
| 安装/配置手册 | `docs/INSTALL-STACK.zh-CN.md`、`docs/CONFIG-STACK.zh-CN.md` |
| TUI/WebUI 向导说明 | `docs/INSTALL-WIZARD.zh-CN.md`、`docs/INSTALL-WEBUI-WIZARD.zh-CN.md` |
| 浏览器扩展安装包 | `voice/dct-nanobot.zip`（交付根） |
| 扩展解压目录（示例） | `~/dct-extension` |
