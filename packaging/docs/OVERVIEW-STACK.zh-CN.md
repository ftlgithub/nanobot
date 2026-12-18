# 语音栈总览：先读这一份

## 0. 为什么先读这个

安装语音栈时最容易混淆的不是命令，而是**每个组件到底以什么方式运行、由谁管理**。本文用一页把概念理清；看完之后再按 `INSTALL-STACK.zh-CN.md`（人工）或 `INSTALL-STACK.ai.md`（AI 代理）执行安装，最后按 `CONFIG-STACK.zh-CN.md` 做扩展、模型和网络配置。

阅读顺序：

```text
1. 本文（概念与决策）
2. INSTALL-STACK.zh-CN.md（安装）  /  INSTALL-STACK.ai.md（代理执行）
3. CONFIG-STACK.zh-CN.md（配置）
```

## 1. 组件与运行方式

| 组件 | 程序在哪 | 谁管进程 | GPU |
|---|---|---|---|
| 耘智管家网关 | `<prefix>`（主包，如 `/root/dct-ai`） | PM2 `nanobot-gateway`，或 `nbctl.sh` 后台守护 | — |
| TTS 语音合成 | `/opt/nanobot-tts-linux-x64-metax-v<ver>` | PM2 `nanobot-tts` | GPU1，约 6 GB，端口 8081（可 `TTS_PORT` 覆盖） |
| ASR 语音识别 | `/opt/nanobot-asr-linux-x64-metax-v<ver>` + 模型 + 厂商镜像 | **docker 容器 `qwen3-asr`** | GPU1，约 9 GB |
| 浏览器扩展 | 用户电脑的 Chrome/Edge | 浏览器 | 客户端 |

关键点：**PM2 只管网关和 TTS；ASR 是 docker 容器，永远不进 PM2。**

CPU STT（whisper.cpp）自 2026-12-16 起退役，语音转写统一由 ASR 提供。

## 2. 两种常驻方式

**方式 A：手工（安装手册 6.1–6.3、7.1、7.3）**

```bash
install.sh ~/dct-ai                 # 主包
nbctl.sh start                      # 网关（后台守护进程）
pm2 start ecosystem.tts.config.js    # TTS
start-asr.sh start                  # ASR（docker）
```

**方式 B：先装程序，再交给 PM2（安装手册 6.4）**

```bash
install-voice.sh gateway install    # 停掉 nbctl 守护进程，由 PM2 接管
install-voice.sh tts install
install-voice.sh asr install        # 只转发调用 start-asr.sh，并非 PM2
```

两者区别只在网关和 TTS 怎么常驻；ASR 在两种方式下都由 `start-asr.sh` / docker 管理。

## 3. `install-voice.sh` 的定位

它是**隔离式 PM2/systemd 安装器**，解决“这台机器上已经有别的 PM2 应用”的问题：

- 只操作自己的应用名（`nanobot-gateway`、`nanobot-tts`），同名外部应用直接拒绝；
- 从不执行 `pm2 save / resurrect / kill / delete all / update / startup`，不碰 `dump.pm2`；
- 开机自启为每个应用建独立 systemd 单元，开机只 `pm2 start <配置> --only <应用名>`；
- 按需安装，组件互不影响。

它**不负责安装程序**：主包、TTS 包、ASR 包必须先就位。

## 4. 各服务的生命周期

| 服务 | 首次 | 宿主重启 | 崩溃 | 手动停止后 |
|---|---|---|---|---|
| 网关/TTS（PM2） | `pm2 start` 或 `install-voice.sh` | systemd 单元拉起 | PM2 自动重启 | 需再 `pm2 start` |
| ASR（docker） | `start-asr.sh start` 一次 | docker 开机自启 + `unless-stopped` | docker 自动重启 | `start-asr.sh stop` 删除容器，需再 `start` |

ASR 想保留编译缓存地重启，用 `docker restart qwen3-asr`；`start-asr.sh start` 在容器已停止时会重建容器（首次又要 4–5 分钟）。

## 5. 最容易混淆的几件事

1. **PM2 ≠ 全部**：`pm2 ls` 看不到 ASR 是正常的，用 `docker ps --filter name=qwen3-asr`。
2. **PM2 的 CPU 100% 是按单核计**：TTS 实测约 1.2 核（16 核的约 7%），来自 MACA 在 MPS 模式下的忙等；ASR 容器里的 vLLM 引擎同样约 145%，放进 docker 也不会消除。
3. **`nbctl.sh start` 与 PM2 网关二选一**：网关进了 PM2 后，日常用 `pm2 restart nanobot-gateway`。
4. **主机 IP 变化要同步四处**：`channels.websocket.host`、扩展「网关地址」、扩展「TTS 地址」、按 IP 写的防火墙规则。
5. **扩展在别的电脑上时 TTS 必须 `TTS_HOST=0.0.0.0`**，否则只监听回环，点播放没声音。
6. **扩展是未打包扩展**：解压目录不能删，Chrome 从该目录加载。

## 6. 参考部署现状（Kylin V11 + N260）

```text
网关     PM2 nanobot-gateway   online   :18790 / :8765
TTS      PM2 nanobot-tts       online   :8081（TTS_HOST 决定是否局域网）
ASR      docker qwen3-asr     running  :9100
STT      已退役并删除
扩展     用户电脑 Chrome，连 <主机IP>:8765 / :8081
```

## 7. 一页决策表

| 你的情况 | 做法 |
|---|---|
| 只需要对话，不要语音 | 只装主包，`nbctl.sh start` |
| 要 TTS，机器上没有别的 PM2 应用 | 解压 TTS 包，`pm2 start` |
| 要 TTS，机器上已有别的 PM2 应用 | 解压 TTS 包，`install-voice.sh tts install` |
| 要语音识别 | 解压 ASR 包，`start-asr.sh start` |
| 要网关也 PM2 常驻 | `install-voice.sh gateway install` |
| 全部交给 PM2 脚本 | `install-voice.sh gateway install && install-voice.sh tts install && install-voice.sh asr install` |
| 扩展在用户电脑、服务在服务器 | 扩展填 `<服务器IP>:8765` 和 `http://<服务器IP>:8081`；TTS 用 `TTS_HOST=0.0.0.0` |

一句话：**安装包负责“装程序”，`install-voice.sh` 负责“把网关和 TTS 安全地交给 PM2”，ASR 始终由 docker 自己管理。**

## 8. 为什么 TTS 包 8.4 GB、ASR 包只有 45 MB

两个包体积差这么多，是因为**自包含程度不同**，不是功能多少。

**TTS 包（8.4 GB）** 要在只有驱动的机器上独立跑起来，几乎带上了全部运行时：

| 内容 | 约占用 |
|---|---|
| 模型权重（Qwen3-TTS 1.7B bf16） | 4.2 GB |
| MACA 用户态（lib/lib64/mxgpu 运行库） | 约 2 GB（压缩后） |
| torch / torchaudio / torio / torchgen | 约 1.4 GB |
| Python 3.12 独立运行时 + 依赖 wheel | 约 0.6 GB |
| 服务源码、PM2 配置、说明 | 很小 |

**ASR 包（45 MB）** 只包含启动脚本、离线 wheelhouse（soundfile/av）和文档，真正的运行环境不在包里：

| 依赖 | 在哪 |
|---|---|
| vLLM + MACA + torch | 主机上的厂商 docker 镜像（约 25 GB） |
| Qwen3-ASR-0.6B 模型 | `/data/models/Qwen3-ASR-0.6B`（约 1.8 GB） |

因此实际部署成本：ASR 约 `45 MB + 25 GB 镜像 + 1.8 GB 模型`（约 27 GB）；TTS 为 `8.4 GB`，但宿主必须已有沐曦驱动。

设计原因：TTS 没有可用的公开 Metax 镜像，只能随包携带 MACA 用户态和 torch；ASR 直接使用厂商 vLLM 镜像，镜像里已有整套环境，重复打包没有意义，也避免再分发许可问题。

## 9. 下一步

- 安装：优先运行交付目录里的 `install-stack.sh` TUI 向导；细节见 `INSTALL-STACK.zh-CN.md`（人工）或 `INSTALL-STACK.ai.md`（AI 代理）
- 配置：`CONFIG-STACK.zh-CN.md`（扩展选项、模型、转写接线、网络与 PM2）
- 交付内容与校验：交付目录的 `语音交付说明.md`
