# nanobot TTS 离线包 — 安装说明（Linux x64 / Metax）

内容：FastAPI 语音合成服务（Qwen3-TTS）+ 独立 Python 3.12 运行环境 + 原版模型权重 + MACA 用户态 + PM2 配置。本包为 **Kylin V11 x86_64 + 沐曦（MetaX）加速卡** 专用；macOS 包与 NVIDIA CUDA 包另见。

## 前置条件

- 系统：Kylin Linux Advanced Server V11 (Swan25) x86_64，glibc ≥ 2.28。
- 驱动：内核态驱动 KMD 为 3.8.1 系列；宿主机**无需**安装 MACA 用户态（已随包携带 3.8.2.6）。
- 设备权限：`/dev/mxcd` 需 root 或 `video` 组成员身份访问。
- 加速卡：固定使用第 2 张卡（GPU1，即 `MACA_VISIBLE_DEVICES=1`）；GPU0 留给其他模型服务。
- PM2：宿主机需已安装 node 与 pm2。

## 目录结构

```
nanobot-tts-linux-x64-metax-v0.4.2/
├── python/            # 独立 Python 3.12（torch 2.10.0+metax、transformers 5.15.1 等依赖已装好）
├── service/           # FastAPI 服务源码（main.py + helper + sitecustomize.py）
├── models/            # 原版模型目录（Qwen3-TTS-12Hz-1.7B-CustomVoice，bf16）
├── maca/              # MACA 用户态（lib/lib64/etc，已剔除静态库）
├── ecosystem.tts.config.js
├── 安装说明.md        # 本文件
└── BUILD-INFO.txt
```

## 安装

```bash
tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/

# PM2 常驻（冷启动约 50 秒：加载权重 + 捕获 CUDA 图）
cd /opt/nanobot-tts-linux-x64-metax-v0.4.2
pm2 start ecosystem.tts.config.js

# 或前台验证
./python/bin/python -m uvicorn main:app --host 127.0.0.1 --port 8081 --app-dir service
```

服务监听 `http://127.0.0.1:8081`，扩展直连（`/v1/audio/speech`），不经过 nanobot。

## 验证

```bash
curl -s http://127.0.0.1:8081/health

curl -s -X POST http://127.0.0.1:8081/v1/audio/speech \
  -H "Content-Type: application/json" \
  -d '{"input": "测试", "stream": true, "language": "auto"}' -o /tmp/t.wav
# 返回多段 base64 WAV；解码后应为 16kHz 可播放音频。
```

`language` 只接受 `auto`、`chinese`、`english` 等取值，**不要传 `zh`**（会返回 `Unsupported languages: ['zh']`）。

再经扩展：点 TTS 播放，应听到合成语音。

## 局域网访问（仅测试需要）

默认只监听 `127.0.0.1`。若浏览器扩展不在本机运行、需要经局域网访问：

```bash
# TTS：启动时指定监听地址（PM2 配置读取 TTS_HOST，默认 127.0.0.1）
TTS_HOST=0.0.0.0 pm2 start ecosystem.tts.config.js --update-env
# STT：启动时指定监听地址（STT_HOST 默认 127.0.0.1）
BUNDLE_DIR=/opt/nanobot-stt/linux-x64 STT_HOST=0.0.0.0 pm2 start /opt/nanobot-stt/ecosystem.stt.config.js --update-env

# 防火墙放行本网段
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="192.168.12.0/24" port port="8081" protocol="tcp" accept'
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="192.168.12.0/24" port port="9090" protocol="tcp" accept'
firewall-cmd --reload
```

远程浏览器的扩展选项里把 TTS 地址改为 `http://<主机IP>:8081`（扩展 options 的 `ttsServerUrl`）。两个接口都没有鉴权，测试完请改回 `127.0.0.1` 并撤销防火墙规则。

## 资源占用与行为

- 宿主机显存：约 6 GB（固定 GPU1）。
- 启动时间：约 50 秒（日志出现 `CUDA graph captured!` 与 `Talker CUDA graph captured!` 后服务就绪）。
- 日志中的 `SoX could not be found!` 为无害告警，不影响合成。
- `MACA_MPS_MODE=1` 已写入 PM2 配置，请勿删除；缺少该变量时图捕获会静默挂死。

## 已知限制

- 仅 Kylin V11 x86_64 + 沐曦加速卡；NVIDIA 显卡请使用 CUDA 版 TTS 包，两者互不通用。
- 依赖内核态驱动 KMD 3.8.1 系列；若宿主机驱动升级，需要重新打包本离线包。
- 不支持纯 CPU 运行（torch 后端要求 CUDA/MACA 设备）。
- 模型约 4.2 GB bf16，整包约 7 GB，磁盘需预留。
- `HF_HUB_OFFLINE=1` 已预设：服务永不联网拉模型，缺模型会直接报错而非静默下载。

## 停止与回滚

```bash
pm2 delete nanobot-tts
rm -rf /opt/nanobot-tts-linux-x64-metax-v0.4.2
```

本包不修改宿主系统配置，回滚无系统级残留。
