# nanobot TTS 离线包（Linux x64 / Metax MACA）实施文档

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 文档版本 | v0.1（待评审） |
| 编写日期 | 2026-12-14 |
| 关联方案 | 方案 1：TTS 离线 tarball（Metax 版，与 NVIDIA CUDA 版并行维护） |
| 目标主机 | Kylin Linux Advanced Server V11 (Swan25)，192.168.12.58（下称 `.58`） |
| 关联文档 | `packaging/tts/RELEASES.md`、`packaging/tts/INSTALL.linux.md`、`packaging/RELEASES.zh-CN.md`、`wanka/docs/mx-smi-usage.md` |
| 状态 | 决策已锁定，未执行（等待 S0 启动确认） |

## 1. 背景与目标

nanobot 0.4.2 已在 `.58`（Kylin V11 + 2 × MetaX N260）完成可用性验收，但语音域不在验收范围内；现有 TTS 离线包是 NVIDIA CUDA 构建（torch 2.14.0 + cu130 + nvidia-* wheels），在 MACA 平台上无法运行。

本期目标是在不改变宿主机系统配置的前提下，产出可直接在 Kylin V11 + Metax 上离线安装的 TTS 包，并补齐语音交付目录（TTS + STT），同时保持 NVIDIA CUDA 版 TTS 包继续可用。

成功标准有三条：包解压后零网络即可启动并合成语音；扩展端到端点播能听到声音；与 GPU1 上现有 vLLM 服务长期共存无异常。

## 2. 范围

### 2.1 本期包含

- 新增 `packaging/build-tts.sh metax` 构建分支与配套依赖锁。
- 新增 Metax 版 PM2 配置与中文安装说明。
- 产出 `nanobot-tts-linux-x64-metax-v0.4.2.tar.gz` 及校验文件。
- 建立独立语音交付目录，归集 TTS(Metax) + STT(CPU)。
- 在 `.58` 上完成端到端验收并留存证据。
- 更新发布记录与主交付说明中关于 TTS 的表述。

### 2.2 本期不包含

- 向 MetaX 申请 MACA 用户态安装包或 torch wheel（按「拿不到」处理）。
- 宿主机安装任何系统级组件（MACA、驱动、Python）。
- NVIDIA CUDA 版 TTS 包的任何改动。
- 多 GPU 并行、模型量化、动态 batching 等性能优化。
- GPU 容量评审（已确认长期固定占 GPU1，不再评审）。

## 3. 目标环境与实测基线

| 项 | 实测值 | 来源 |
|---|---|---|
| 操作系统 | Kylin Linux Advanced Server V11 (Swan25) | `/etc/os-release` |
| 架构 / libc | x86_64 / glibc 2.38 | `uname -m`、`ldd --version` |
| GPU | 2 × MetaX N260（MXN260），单卡 65536 MiB | `mx-smi -L` |
| 驱动 | KMD 3.8.1，`mx-smi` 2.3.1 | `/opt/mxdriver/Version.txt` |
| MACA 用户态 | 3.8.2.6，仅在厂商镜像内，宿主无 `/opt/maca` | 镜像内 `readlink -f /opt/maca` |
| 厂商镜像 | `cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64` | `docker images` |
| 镜像内 torch 栈 | torch 2.10.0+metax3.8.2.2、torchaudio 2.4.1+metax、triton 3.6.0+metax、Python 3.12.11 | 镜像内 `site-packages` |
| MACA 运行时兼容性 | `torch.cuda.is_available()=True`；CUDA graph capture 成功；bf16 正常 | 本机实跑探测 |
| 可重用模型 | 现有 Linux TTS 包内含完整权重 4.2 GB | 构建产物目录 |
| GPU 余量 | GPU0 92.7% 占用（不可用），GPU1 36.3%（剩约 40 GB） | `mx-smi --show-memory` |
| 内存 / 磁盘 | 125 GB（可用约 30 GB）/ 根分区 697 GB 可用 | `free -g`、`df -h` |
| PM2 / Node | pm2 7.1.2 / node v22.23.5 已安装 | `pm2 -v`、`node -v` |
| 桌面 | 有（可做浏览器扩展端到端验收） | 用户确认 |

三条与方案强相关的结论：其一，MACA 库以裸 soname 被依赖（`libmcblas.so`、`libmccl.so`、`libmcdnn.so` 等），torch 自身用 `$ORIGIN` rpath，因此包内携带 MACA 目录配合 `LD_LIBRARY_PATH` 即可，不依赖 `/opt/maca` 固定位置；其二，`/opt/maca/lib` 中 `*.a` 占 2.1 GB 且仅编译期使用，运行期可安全剔除；其三，服务依赖 `faster-qwen3-tts`、`qwen-tts-hf`、`speech-to-speech` 均为纯 Python 包（`py3-none-any`，`Requires-Python >=3.10`），默认注意力实现为 `sdpa`，不硬依赖 flash-attn，Python 3.12 与 torch 2.10 组合在依赖层面无障碍。

## 4. 已锁定决策

| 编号 | 决策 | 落地方式 | 影响 |
|---|---|---|---|
| D1 | MACA 用户态打进包（按拿不到厂商安装包处理） | 从镜像提取 `/opt/maca-<ver>`，裁剪后置于包内 `maca/` | 包体 +约 5.6 GB；宿主零系统改动；涉及 EULA 内部交付说明 |
| D2 | torch 从厂商镜像提取 | `docker create` + `docker cp` 取 `torch`、`torchaudio`、`torchgen` | 无需厂商 wheel，版本与镜像严格一致 |
| D3 | 构建机为 `.58` | 仓库 checkout 到 `/root/build/nanobot`，在容器内执行构建 | 唯一同时具备沐曦卡与 MACA 用户态的环境 |
| D4 | 语音交付独立目录，与 CUDA 版分开 | 新建 `packaging/build/voice-delivery-v0.4.2/` | CUDA 版产物与文档保持不变 |
| D5 | 长期固定占用 GPU1，不评审 | PM2 env 硬绑 `MACA_VISIBLE_DEVICES=1` | GPU0 继续留给 Qwen3.6 / Embedding / Reranker / MinerU |

## 5. 交付物

```text
packaging/build/voice-delivery-v0.4.2/
├── nanobot-tts-linux-x64-metax-v0.4.2.tar.gz     # 预计 ~7 GB（原始约 12 GB）
├── nanobot-stt-linux-x64-v0.3.5.tar.gz           # 沿用现有 CPU 版，1.4 GB
├── SHA256SUMS                                    # 上述两个包
└── 语音交付说明.md                                # 端口、启动顺序、扩展配置、与主包关系
```

TTS 包解压后的结构：

```text
nanobot-tts-linux-x64-metax-v0.4.2/
├── python/                                  # standalone CPython 3.12 + 全部依赖
├── service/                                 # 与 Linux 版同源（main.py + helper）
├── models/Qwen3-TTS-12Hz-1.7B-CustomVoice/  # bf16，4.2 GB
├── maca/lib, maca/lib64, maca/etc           # MACA 3.8.2.6，已剔除 *.a
├── ecosystem.tts.config.js                  # PM2，绑定 GPU1
├── 安装说明.md                              # 由 INSTALL.metax.md 生成
└── BUILD-INFO.txt                           # 版本与来源溯源
```

体积构成（原始）：模型 4.2 GB + MACA 裁剪后 5.6 GB + torch 1.4 GB + 依赖约 0.8 GB + Python 约 0.12 GB ≈ 12.1 GB；按压缩比 0.5~0.6 估算，tar.gz 约 6.5~7.5 GB。

## 6. 运行时设计

### 6.1 拓扑

| 组件 | 监听 | 进程管理 | GPU | 说明 |
|---|---|---|---|---|
| TTS（本包） | `127.0.0.1:8081` | PM2 `nanobot-tts` | GPU1 | 扩展直连，不经过 nanobot 网关 |
| STT（现有包） | `127.0.0.1:9090` | PM2 `whisper-server` | 无（CPU/ggml） | 静态二进制，glibc ≥ 2.17 |
| nanobot 网关（主包） | `18790` / WS `8765` | `nbctl.sh` | 无 | 与语音链路无直接调用关系 |

### 6.2 包内路径解析

TTS 包的 PM2 配置以 `__dirname` 为根，不依赖安装路径硬编码；`MACA_PATH` 与 `LD_LIBRARY_PATH` 指向包内 `maca/`，因此包可解压到任意目录（`/opt/`、`/data/` 均可）。`HF_HOME` 指向包内 `models/`，配合 `HF_HUB_OFFLINE=1`、`TRANSFORMERS_OFFLINE=1` 保证永不联网。

### 6.3 环境变量

| 变量 | 值 | 作用 |
|---|---|---|
| `HF_HOME` | `<pkg>/models` | 离线模型根目录 |
| `HF_HUB_OFFLINE` / `TRANSFORMERS_OFFLINE` | `1` | 禁止任何下载 |
| `NANOBOT_TTS_MODEL_DIR` | `<pkg>/models/Qwen3-TTS-12Hz-1.7B-CustomVoice` | 直接指向本地权重 |
| `NANOBOT_TTS_DEVICE` | `cuda` | MACA 的 `torch.cuda` 兼容层 |
| `MACA_VISIBLE_DEVICES` / `CUDA_VISIBLE_DEVICES` | `1` | 固定 GPU1 |
| `MACA_PATH` | `<pkg>/maca` | MACA 用户态根 |
| `LD_LIBRARY_PATH` | `<pkg>/maca/lib:<pkg>/maca/lib64` | 解析 `libmcblas` 等裸 soname |
| `NO_PROXY` | `*` | 规避内网代理 |

### 6.4 与主包、扩展的关系

语音链路与主包解耦：主包只负责网关与 UI，扩展直接 `fetch` 本机 `8081`/`9090`。因此 TTS 包可独立安装、独立升级、独立回滚；主包的 `nbctl.sh` 不管理语音进程，语音交付目录单独说明启停方式。

## 7. 实施步骤

### 7.0 阶段 0：技术验证 Spike（0.5 人日，硬门槛）

完整执行手册见 `packaging/tts/SPIKE.metax.S0.md`（含 6 个可判定问题、4 类失败形态分级、计时脚本模板与记录表）；本节仅保留摘要。实测结论见 `packaging/tts/SPIKE.metax.S0-result.md`（2026-12-14：Go，条件为 `MACA_MPS_MODE=1` 与 transformers 5.15.1 + 动态缓存补丁）。

目的：验证唯一未证实的高风险点——1.7B 模型在 N260 上的 CUDA graph 捕获与实时率。此阶段不改仓库、不写打包脚本、不动宿主系统。

前置：仓库外的模型已存在于 `.58` 的 `/data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice`（从本机构建产物 `packaging/build/tts/linux-x64/nanobot-tts-linux-x64-v0.3.5/models/` rsync 约 4.2 GB，无需重新下载）。

执行步骤：

1. 传输模型到 `.58` 并在容器内校验 `config.json` 与顶层 `*.safetensors` 齐全。
2. 用厂商镜像起一次性容器，挂载模型与 TTS 服务源码，端口 `18081`，仅暴露 GPU1：

```bash
docker run --rm --device /dev/mxcd --device /dev/dri \
  -e MACA_VISIBLE_DEVICES=1 -e CUDA_VISIBLE_DEVICES=1 \
  -v /data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice:/models/m:ro \
  -v /root/spike/service:/svc:ro -p 18081:8081 \
  <METAX_IMAGE> bash -lc '\
    pip install -q faster-qwen3-tts==0.4.0 qwen-tts-hf speech-to-speech soundfile sox \
    && NANOBOT_TTS_MODEL_DIR=/models/m NANOBOT_TTS_DEVICE=cuda \
       HF_HOME=/models HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 \
       python -m uvicorn main:app --host 0.0.0.0 --port 8081 --app-dir /svc'
```

3. 记录启动日志中的图捕获阶段耗时；随后执行一次短句合成：

```bash
curl -sS -X POST http://127.0.0.1:18081/v1/audio/speech \
  -H 'Content-Type: application/json' \
  -d '{"input":"你好，这是离线包合成测试","stream":true,"language":"zh"}' -o /tmp/spike.wav
```

4. 记录 `mx-smi --show-memory`、`mx-smi --show-process` 中该容器进程的显存占用。

通过标准（全部满足）：模型加载与图捕获无算子缺失或显存错误；合成返回 200 且 WAV 为 16 kHz、时长大于 1 秒、可正常播放；RTF < 1.0 并记录首包延迟；进程仅占 GPU1 且未影响 GPU0 上现有服务。

失败退路（按顺序尝试）：切换注意力实现为 `eager`；调整 MACA 侧参数（如 `MACA_SMALL_PAGESIZE_ENABLE`）重试；请沐曦支持定位；若仍失败，本方案作废，改用容器形态交付或更换 TTS 引擎（需重新立项，不在本文范围）。

产出：`/root/spike/` 下的启动日志、合成样本、RTF 数据、`mx-smi` 截图，作为阶段 4 验收基线。

### 7.1 阶段 1：构建脚本与依赖锁（1.0–1.5 人日）

前置：`.58` 上 `/root/build/nanobot` 为 `sync/v0.4.2` 检出（`git clone` 或 `rsync`），工作区干净。

1. 修改 `packaging/build-tts.sh`：usage 改为 `[macos|linux|metax]`，新增 `metax` 分支与 `build_metax()`，将 Python 解压、服务源码拷贝、模型拷贝、打包等公共动作抽为函数，避免复制两份逻辑。
2. `build_metax()` 的关键步骤：

```text
a. 前置校验：docker 可用；mx-smi 存在；镜像存在；模型目录含 config.json 与顶层 *.safetensors；repo 干净（沿用 ALLOW_DIRTY 约定）
b. 独立 Python 3.12（python-build-standalone，linux x86_64 install_only）解到 <stage>/python
c. docker create <IMAGE>；从容器提取 torch / torchaudio / torchgen 到 <stage>/python/lib/python3.12/site-packages/；docker rm
d. 读取容器内 readlink -f /opt/maca 得到真实目录（如 /opt/maca-3.8.2），拷贝 lib、lib64、etc 到 <stage>/maca；删除 maca/lib 下 *.a
e. 用 <stage>/python 安装打包依赖：--no-index --find-links <wheelhouse> -r requirements-linux-x64-metax.txt
f. 拷贝 service 源码（与 linux 分支同一文件清单，缺文件即失败）
g. 拷贝模型到 <stage>/models/Qwen3-TTS-12Hz-1.7B-CustomVoice
h. 写入 ecosystem.tts.config.js、安装说明.md、BUILD-INFO.txt
i. 清理 .DS_Store / __pycache__；tar -czf（保符号链接）并生成 SHA256SUMS
```

3. 新增依赖锁 `packaging/tts/requirements-linux-x64-metax.txt`：以 `--python-version 3.12`、`--python-platform x86_64-unknown-linux-gnu` 生成，剔除 `torch`、`torchaudio`、`triton`、`cuda-*`、`nvidia-*`，保留 `transformers==5.17.0`（须满足 `qwen-tts-hf` 的 `transformers>=5.15.1,<6`）、`faster-qwen3-tts==0.4.0`、`speech-to-speech==0.2.12`。
4. 可复现性要素：wheelhouse 固定 cp312 manylinux_2_28 及以上平台标签；`sox` 若 1.4.1 无 cp312 wheel，改用其 py2.py3 wheel 或同版本 sdist 在构建容器内构建，并把结论写回锁文件头注释。

退出条件：在 `.58` 上一条 `packaging/build-tts.sh metax` 命令可重复产出 tar 与 SHA256SUMS，构建过程仅首次需要网络（下载 Python 与 wheelhouse）。

### 7.2 阶段 2：运行配置（0.5 人日）

新增 `packaging/tts/ecosystem.tts.metax.config.js`，与现有 `ecosystem.tts.config.js` 并列，差异仅在路径与 GPU 绑定：

```js
module.exports = {
  apps: [{
    name: process.env.TTS_NAME || "nanobot-tts",
    cwd: __dirname + "/service",
    script: "../python/bin/python",
    args: "-m uvicorn main:app --host 127.0.0.1 --port 8081",
    interpreter: "none",
    env: {
      HF_HOME: __dirname + "/models",
      HF_HUB_OFFLINE: "1",
      TRANSFORMERS_OFFLINE: "1",
      NO_PROXY: "*",
      NANOBOT_TTS_MODEL_DIR: __dirname + "/models/Qwen3-TTS-12Hz-1.7B-CustomVoice",
      NANOBOT_TTS_DEVICE: "cuda",
      MACA_VISIBLE_DEVICES: "1",
      CUDA_VISIBLE_DEVICES: "1",
      MACA_PATH: __dirname + "/maca",
      LD_LIBRARY_PATH: __dirname + "/maca/lib:" + __dirname + "/maca/lib64",
    },
    autorestart: true,
    max_restarts: 10,
    min_uptime: "10s",
  }],
};
```

服务源码原则上零改动：`main.py` 已通过 `NANOBOT_TTS_MODEL_DIR` / `NANOBOT_TTS_DEVICE` 驱动，`backend="torch"` 正是 MACA 兼容层下的目标路径。仅当阶段 0 暴露 MACA 特有差异时（例如必须强制 `attn_implementation`），才允许在 `main.py` 增加由环境变量控制的开关，并在 `BUILD-INFO.txt` 记录补丁内容。

退出条件：PM2 启动、停止、重启三种操作均成功；进程崩溃后 `autorestart` 能恢复；宿主重启后按安装说明手工拉起可恢复。

### 7.3 阶段 3：打包与干净机自检（0.5–1.0 人日）

1. 打包保留符号链接（MACA 目录内含 `libmcanalyzer.so -> .1.10` 之类链接），使用 `cp -R` 与 `tar`（不要 `cp -r`）。
2. 干净机自检直接在 `.58` 做，因为宿主本来没有 `/opt/maca`，天然满足隔离条件：解压到 `/opt/` 新目录，`unset MACA_PATH`、`unset LD_LIBRARY_PATH` 后仅用包内配置启动，验证 python 与 torch 能加载。
3. 缺库排查：若出现 `libmccompiler.so`、`libmcaudit.so` 等加载失败，从镜像补拷对应文件到 `maca/lib`，并回写裁剪清单；`ompi`、`ucx` 暂不携带，单进程推理不需要，若阶段 4 报错再追加。
4. 校验与清理：`shasum -a 256 -c SHA256SUMS` 通过；包内无 `.DS_Store`、`__pycache__`、`.a`、`include`、`mxgpu_llvm`、`ffmpeg`、`bin`。

退出条件：解压后零网络、零系统依赖即可通过 `/health` 与一次短句合成。

### 7.4 阶段 4：验收（1.0 人日，含 24 小时共存观察）

| # | 验收项 | 方法 | 通过标准 |
|---|---|---|---|
| 1 | 离线可装 | 断网解压 + `shasum -c` | 校验通过，无任何下载请求 |
| 2 | 服务启动 | `pm2 start ecosystem.tts.config.js` | `/health` 返回 `{"status":"ok"}`，日志显示模型来自包内路径 |
| 3 | 短句合成 | `POST /v1/audio/speech` | 200，16 kHz WAV，时长 > 1 秒，可播放 |
| 4 | 长文本 | 200 字中文 | 不截断，时长与字数匹配 |
| 5 | 并发 | 3 个并发请求 | 串行完成，无 500、无锁死 |
| 6 | 断连恢复 | 合成中途断开客户端后再请求 | 后续请求正常，进程未 wedged |
| 7 | 设备隔离 | `mx-smi --show-process` | 仅占 GPU1，GPU0 服务不受影响 |
| 8 | 性能 | 计时 10 次取中位数 | RTF < 1.0，记录首包与平均延迟 |
| 9 | 共存稳定性 | `mx-smi dmon -c …` 采样 24 小时 | 温度 < 85 ℃，无 `Over Power` / `Thermal` 降频，无 ECC 错误 |
| 10 | 重启恢复 | `pm2 restart`、宿主重启 | 手工拉起后 `/health` 正常 |
| 11 | 扩展端到端 | `.58` 桌面浏览器扩展点播 | 能听到合成语音，停止/切换播放不导致后续静音 |
| 12 | STT 并存 | 同时启 `whisper-server`（9090） | 语音识别与合成互不干扰 |

证据留存：启动日志、11 项结果表、10 条合成样本、`mx-smi dmon` CSV、端到端录屏或截图，统一放 `packaging/build/tts/linux-x64-metax/verify-YYYYMMDD/`。

### 7.5 阶段 5：文档与交付（0.5 人日）

1. `packaging/tts/RELEASES.md` 新增 `v0.4.2 Linux x64 (Metax)` 段：源码提交、构建机、镜像标签、KMD 3.8.1 / MACA 3.8.2.6 / torch 2.10.0+metax3.8.2.2、体积、SHA-256、验收结论、残留项。
2. 新增 `packaging/tts/INSTALL.metax.md`（中文），结构与 `INSTALL.linux.md` 对齐，明确前置条件：KMD 必须为 3.8.1 系列、`/dev/mxcd` 权限（root 或 `video` 组）、GPU1 预留给 TTS。
3. 更新 `packaging/RELEASES.zh-CN.md` 中「TTS 离线包要求 NVIDIA CUDA，不适用于本机 MetaX N260」一句，改为指向新的 Metax 包并说明两条线并行。
4. 更新 `packaging/README.md` 产物清单，加入语音交付目录。
5. 组装 `packaging/build/voice-delivery-v0.4.2/`，写入 `语音交付说明.md` 与 `SHA256SUMS`。

退出条件：交付目录自洽（说明、校验、两个包齐备），任意第三方按 `语音交付说明.md` 可独立完成安装与验证。

## 8. 代码与文件变更清单

| 文件 | 类型 | 说明 |
|---|---|---|
| `packaging/build-tts.sh` | 修改 | 新增 `metax` 分支与公共函数抽取 |
| `packaging/tts/requirements-linux-x64-metax.txt` | 新增 | py3.12 锁，剔除 CUDA/torch 栈 |
| `packaging/tts/ecosystem.tts.metax.config.js` | 新增 | GPU1 绑定与 MACA 路径 |
| `packaging/tts/INSTALL.metax.md` | 新增 | 中文安装与前置条件 |
| `packaging/tts/RELEASES.md` | 修改 | 新增发布段落与 SHA-256 |
| `packaging/RELEASES.zh-CN.md` | 修改 | TTS 支持范围表述 + 语音交付目录 |
| `packaging/README.md` | 修改 | 产物清单补充 |
| `packaging/build/voice-delivery-v0.4.2/语音交付说明.md` | 新增（构建产物） | 交付级说明 |
| `packaging/tts/requirements-linux-x64.txt`、`INSTALL.linux.md`、`ecosystem.tts.config.js` | 不改 | NVIDIA CUDA 线保持原样 |

服务源码（当前位于 `~/.nanobot/workspace/chrome-extension/tts-server`，在仓库外）默认不改；若阶段 0 需要补丁，单独提交并记录哈希。长期建议将该源码收进仓库以增强可复现性，作为独立议题处理。

## 9. 版本矩阵与溯源

`BUILD-INFO.txt` 至少包含以下字段，验收时与 `mx-smi -v`、`ldd --version` 交叉核对：

| 字段 | 预期值 |
|---|---|
| package | `nanobot-tts-linux-x64-metax-v0.4.2` |
| version | `0.4.2` |
| source_commit | 构建时 `git rev-parse HEAD` |
| platform | `linux-x64-metax` |
| python | `3.12.x (python-build-standalone, install_only)` |
| torch / torchaudio | `2.10.0+metax3.8.2.2` / `2.4.1+metax3.8.2.2` |
| maca_userspace | `3.8.2.6`（提取自镜像，已剔除 `*.a`） |
| requires_kmd | `3.8.1`（系列内兼容） |
| image | 完整镜像标签 |
| transformers | `5.17.0` |
| model | `Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`，bf16，约 4.2 GB |
| glibc_floor | 2.28（Kylin 2.38 满足） |
| built | UTC 时间戳 |

## 10. 风险登记册

| ID | 风险 | 触发信号 | 概率 | 影响 | 对策 |
|---|---|---|---|---|---|
| R1 | MACA 上 1.7B 图捕获失败或算子不支持 | 阶段 0 启动日志报错 | 中 | 方案作废 | 先做阶段 0；退 `eager`、调 MACA 参数、求厂商支持；仍失败转容器形态或换引擎 |
| R2 | transformers 5.17 与 torch 2.10+metax 组合异常 | 模型加载或前向报错 | 低-中 | 阻塞 | 阶段 0 同版本验证；必要时降至 `qwen-tts-hf` 允许的最低 5.15.1 |
| R3 | MACA 裁剪过度导致运行期缺库 | 阶段 3/4 报 `lib*.so` 未找到 | 中 | 返工 | 干净机自检前置；按报错回补；`ompi`/`ucx` 作为候选补拷项 |
| R4 | 包体 7 GB 级，传输与落地成本高 | 交付阶段反馈 | 中 | 体验 | 剔除 `gradio` 等可选依赖（需回归）、`torch/include` 与测试目录；必要时分卷 |
| R5 | MACA 再分发许可 | 合规审查 | 中 | 阻塞交付 | 包内保留 EULA 原文；交付说明标注「内部使用」；必要时走厂商授权 |
| R6 | N260 算力导致 RTF 偏高 | 阶段 0/4 计时 | 中 | 体验差 | 阶段 0 量化；调小 chunk、限制 `max_seq_len`；不达标则回到需求侧评估 |
| R7 | 宿主内存偏紧（可用约 30 GB） | 加载期 OOM 或换页 | 低 | 不稳 | 避开 vLLM 高峰启动；监控 `free`；必要时限并发 |
| R8 | 宿主 KMD 被他人升级导致用户态不匹配 | `mx-smi` 版本变化 | 低 | 服务不可用 | `INSTALL.metax.md` 写明 KMD 3.8.1 前置；升级后需重打包 |
| R9 | 服务源码在仓库外，溯源弱 | 复现困难 | 中 | 维护成本 | `BUILD-INFO.txt` 记录文件哈希；后续收编源码 |

## 11. 回滚方案

TTS 包不改动宿主任何系统配置，回滚为纯本地操作：`pm2 delete nanobot-tts`，删除解压目录，语音链路即恢复为「仅 STT」。主包与 GPU0 上的 vLLM 服务不受影响。若因 MACA 补拷产生额外文件，同样位于包目录内，一并删除即可，无 `/etc`、无 `ldconfig`、无 systemd 残留。

## 12. 工期与里程碑

| 阶段 | 内容 | 人日 | 里程碑产物 |
|---|---|---|---|
| S0 | 技术验证 Spike | 0.5 | 加载/合成/RTF 证据，Go/No-Go 结论 |
| S1 | 构建脚本与依赖锁 | 1.0–1.5 | `build-tts.sh metax` 可重复出包 |
| S2 | 运行配置 | 0.5 | `ecosystem.tts.metax.config.js` |
| S3 | 打包与干净机自检 | 0.5–1.0 | tar + SHA256SUMS，干净机可启动 |
| S4 | 验收（含 24 小时观察） | 1.0 | 12 项验收结果表与证据 |
| S5 | 文档与交付 | 0.5 | 语音交付目录 |
| 合计 | | 4.0–5.0 | |

里程碑判定：S0 不通过则整体终止并回到方案选型；S1 不通过（依赖无法在 py3.12 闭环）则退回改用厂商 wheel 或换基础镜像。

## 13. 开放问题

| # | 问题 | 影响 | 现状 |
|---|---|---|---|
| 1 | 是否需要把 `gradio` 从依赖中剔除以缩减包体 | 包体约 −300 MB | 待 S1 决定 |
| 2 | 语音交付目录是否需要纳入主交付流程（同一份说明、同一批校验） | 交付流程 | 已按独立目录设计，待确认 |
| 3 | 是否要求 STT 与 TTS 共用一套启停脚本 | 运维便利 | 待确认，默认为两条独立 PM2 配置 |
| 4 | 扩展端到端验收是否需要覆盖「切换音色」与「长文本中断」 | 验收范围 | 默认覆盖中断，音色切换待确认 |

## 14. 附录

### A. 命令速查

```bash
# 构建（在 .58 的仓库根）
packaging/build-tts.sh metax

# 安装
tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/
cd /opt/nanobot-tts-linux-x64-metax-v0.4.2
pm2 start ecosystem.tts.config.js

# 验证
curl -s http://127.0.0.1:8081/health
curl -sS -X POST http://127.0.0.1:8081/v1/audio/speech \
  -H 'Content-Type: application/json' \
  -d '{"input":"测试","stream":true,"language":"zh"}' -o /tmp/t.wav

# 资源
mx-smi --show-memory
mx-smi --show-process
mx-smi dmon -c 60 -l 1000

# 回滚
pm2 delete nanobot-tts && rm -rf /opt/nanobot-tts-linux-x64-metax-v0.4.2
```

### B. 实测证据摘录（2026-12-14）

```text
# .58 基础环境
x86_64 / GNU libc 2.38 / Kylin Linux Advanced Server V11 (Swan25)
mx-smi 2.3.1, KMD 3.8.1, 2 × MXN260 (65536 MiB)
GPU0 vis_vram 92.7% / GPU1 36.3%
宿主无 /opt/maca，ldconfig 中无 mcblas 等 MACA 库

# 镜像内 MACA 兼容性探测
py 3.12.11 / torch 2.10.0+metax3.8.2.2
cuda_available True, device_count 1
graph_ok 0.85…（CUDA graph capture 成功）
bf16_ok torch.bfloat16

# 体积构成
/opt/maca/lib 7.7 GB（其中 *.a 2.1 GB）
/opt/maca/mxgpu_llvm 1.3 GB、ffmpeg 320 MB、include 103 MB、bin 157 MB（运行期均不需要）
torch/lib 1.1 GB，torchaudio 5.9 MB
现有 Linux 包内模型 4.2 GB

# 依赖属性
faster-qwen3-tts 0.4.0：py3-none-any，torch>=2.5.1，transformers>=5.15.1,<6，默认 attn=sdpa
qwen-tts-hf 0.1.1.post1：py3-none-any，transformers>=5.15.1,<6
speech-to-speech 0.2.12：py3-none-any，非 Darwin 平台 torch>=2.4.0
```

### C. 术语

| 术语 | 含义 |
|---|---|
| MACA | MetaX Advanced Compute Architecture，沐曦的 GPU 软件栈（对标 CUDA） |
| KMD | Kernel Mode Driver，沐曦内核态驱动 |
| RTF | Real-Time Factor，合成 1 秒音频所需耗时，小于 1 为实时 |
| CUDA graph | 把一段前向计算捕获为静态图以降低启动开销的执行方式 |
| D1b | 本方案的 MACA 随包分发选项 |
