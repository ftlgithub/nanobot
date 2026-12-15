# Metax TTS 离线包实施清单（S1–S5）

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 编写日期 | 2026-12-15 |
| 状态 | 已执行（2026-12-15）；余留：24 小时共存观察与桌面扩展点播的人工确认 |
| 上游文档 | `packaging/tts/PLAN.metax.md`、`packaging/tts/SPIKE.metax.S0.md`、`packaging/tts/SPIKE.metax.S0-result.md` |
| 前置事实 | `.58` 已存 4.3 GB 模型；版本组合与补丁已由 S0 实测锁定；四个验证脚本与样本在 `packaging/build/tts/linux-x64-metax/spike-20261214/` |

## 1. 需要先拍板的 3 件小事（P0）

| # | 问题 | 建议 | 影响 | 结论 |
|---|---|---|---|---|
| 1 | `gradio` 是否从依赖里剔除 | 剔除（服务运行期不 import，只是 `qwen-tts-hf` 的 CLI 依赖） | 包体 −约 300 MB；保留则多 300 MB | **已定：剔除**（写入 `.excludes`） |
| 2 | 动态缓存补丁放哪 | 包内 `service/sitecustomize.py` + PM2 设 `PYTHONPATH`，不改三方包文件 | 备选：构建时直接改 `transformers/cache_utils.py` | **已定：包内补丁** |
| 3 | NVIDIA 包 `transformers==5.17.0` 的潜伏缺陷 | 本次不动，单独记一条待办 | 不阻塞 Metax 交付，属 CUDA 线回访 | **已定：本次不动** |

## 2. P1 · 依赖锁与补丁（S1a，约 0.5 天）

- [x] 新增 `packaging/tts/requirements-linux-x64-metax.txt`：以 S0 实测组合为基线锁死。
  - 锁定项：`transformers==5.15.1`、`accelerate==1.12.0`、`speech-to-speech==0.2.12`、`qwen-tts-hf==0.1.1.post1`、`faster-qwen3-tts==0.4.0`、`onnxruntime`、`soundfile`、`librosa`、`sox`、`fastapi`、`uvicorn`、`nltk==3.10.0`、`openai==2.28.0`。
  - 剔除项：`torch`、`torchaudio`、`torchvision`、`triton`、`cuda-*`、`nvidia-*`。
  - 头部注明生成命令：`--python-version 3.12`、`--python-platform x86_64-unknown-linux-gnu`。
  - 验收：在 `.58` 的 py3.12 stage 里 `pip install --no-index --find-links wheelhouse -r packaging/tts/requirements-linux-x64-metax.txt` 成功。
- [x] 新增 `packaging/tts/sitecustomize.metax.py`（构建时落到包内 `service/sitecustomize.py`）：只修正动态缓存层的 1-D 空占位，静态缓存层不碰。
  - 验收：transformers 5.15.1 下 warmup 与生成通过；`StaticCache` 不报 `setStorage`。
- [x] 若 P0-1 选择剔除 `gradio`：确认剔除后 `import speech_to_speech / qwen_tts / faster_qwen3_tts` 仍通过。

## 3. P2 · 构建脚本（S1b，约 0.5–1 天）

- [x] 改 `packaging/build-tts.sh`：usage 加 `metax`；新增 `build_metax()`，把 Python 解压、service 拷贝、模型拷贝、打包抽成公共函数，`linux` 与 `macos` 分支行为不变。
- [x] `build_metax()` 固定步骤：
  1. 前置校验：docker 可用、`mx-smi` 存在、镜像存在、模型目录含 `config.json` 与顶层 `*.safetensors`、repo 干净（沿用 `ALLOW_DIRTY`）。
  2. python-build-standalone 3.12（linux x86_64 install_only）→ `stage/python`。
  3. `docker create` + `docker cp` 取 `torch`、`torchaudio`、`torchgen`。
  4. 取镜像 `/opt/maca`（解析 symlink 到真实目录）的 `lib`、`lib64`、`etc` → `stage/maca`，删除 `lib/*.a`。
  5. 装依赖锁：离线圈优先，缺则下载 cp312 manylinux_2_28 起。
  6. 拷 service 源码（同一文件清单 + `sitecustomize.py`），拷模型。
  7. 写 `ecosystem.tts.metax.config.js`、`安装说明.md`、`BUILD-INFO.txt`（含 KMD 3.8.1、MACA 3.8.2.6、torch 2.10.0+metax3.8.2.2、transformers 5.15.1、补丁说明、镜像标签）。
  8. 清 `.DS_Store` / `__pycache__`，`tar -czf` 保符号链接，生成 `SHA256SUMS`。
- [x] 支持覆盖变量：`NANOBOT_METAX_IMAGE`、`NANOBOT_TTS_MODEL_METAX`、`NANOBOT_METAX_PYTHON`。
  - 验收：一条 `packaging/build-tts.sh metax` 可重复出包；tar 内无 `.a`、`include`、`mxgpu_llvm`、`__pycache__`，符号链接保留。

## 4. P3 · 运行配置与安装说明（S2，约 0.5 天）

- [x] 新增 `packaging/tts/ecosystem.tts.metax.config.js`，env 含：`MACA_MPS_MODE=1`（必须）、`MACA_VISIBLE_DEVICES=1`、`CUDA_VISIBLE_DEVICES=1`、`NANOBOT_TTS_DEVICE=cuda`、`NANOBOT_TTS_MODEL_DIR`、`HF_HOME` 与两个离线开关、`MACA_PATH`、`LD_LIBRARY_PATH`、`PYTHONPATH=<pkg>/service`。
- [x] 新增 `packaging/tts/INSTALL.metax.md`（中文）：KMD 3.8.1 前置、`/dev/mxcd` 权限（root 或 `video` 组）、固定 GPU1；示例 `language` 用 `auto`；启动约 50 秒、显存约 6 GB；SoX 缺失为无害告警；健康检查与合成验证命令；停止与回滚。
  - 验收：`pm2 start/stop/restart` 正常；宿主重启后按文档手工拉起可恢复。

## 5. P4 · 打包与干净机自检（S3，约 0.5 天）

- [x] 在 `.58` 备好仓库检出（`/root/build/nanobot`，`sync/v0.4.2`）并跑构建，产物落 `packaging/build/tts/linux-x64-metax/`，记录体积与 SHA-256。
- [x] 干净机自检：解压到 `/opt/`，清空 `MACA_PATH` 与 `LD_LIBRARY_PATH`，仅靠包内配置启动；若报缺 `lib*.so` 则从镜像回补并回写裁剪清单（`ompi`、`ucx` 为首批候选）。
- [x] 校验：`shasum -a 256 -c SHA256SUMS` 通过。
  - 验收：解压后零网络、零系统依赖，`/health` 返回 200 且短句合成成功。

## 6. P5 · 验收（S4，约 1 天，含 24 小时观察）

- [x] 跑完 12 项矩阵：离线可装、启动、短句、长文本 200 字、并发 3、断连恢复、设备隔离、性能 10 次中位数、24 小时 `mx-smi dmon`、重启恢复、桌面扩展端到端点播、音色切换、与 STT 并存。（除 24 小时观察进行中、桌面扩展端到端点播待人工确认外均已通过，见 verify-20261215/RESULTS.md）
- [x] 证据存 `packaging/build/tts/linux-x64-metax/verify-20261215/`（启动日志、结果表、合成样本、采样 CSV、端到端截图或录屏）。

## 7. P6 · 文档与交付（S5，约 0.5 天）

- [x] `packaging/tts/RELEASES.md` 新增 `v0.4.2 Linux x64 (Metax)` 段落。
- [x] `packaging/RELEASES.zh-CN.md` 第 68 行改为指向新包并说明两条线并行。
- [x] `packaging/README.md` 产物清单补语音交付目录。
- [x] 组装 `packaging/build/voice-delivery-v0.4.2/`：TTS-Metax 包 + STT `v0.3.5` 包（沿用现有）+ `SHA256SUMS` + `语音交付说明.md`（端口 8081 与 9090、启动顺序、与主包关系）。
- [x] 提交并推送两个远端（GitHub 走 `ssh.github.com:443` + 指定密钥）。

## 8. 明确不做

不改 `packaging/tts/requirements-linux-x64.txt`、`INSTALL.linux.md` 与 CUDA 线任何文件；不在宿主安装 MACA；不动主包和 GPU0 上任何 vLLM 服务；不做 GPU 容量评审。

## 9. 总工期

约 2.5–3 人日：P1 0.5 + P2 0.5~1 + P3 0.5 + P4 0.5 + P5 1 + P6 0.5。S0 已完成的前置（模型在 `.58`、版本组合、补丁、四个脚本）直接复用。

## 10. 执行记录（2026-12-15）

- 依赖锁：`requirements-linux-x64-metax.txt`（83 个 pin），剔除 torch/CUDA/gradio，补齐 torch 运行期依赖 sympy/networkx/jinja2/setuptools，锁定 sox 1.4.1、numpy 2.2.6。
- 构建补齐项：从镜像提取 torch、torchaudio、torchgen、torio；MACA 除 lib/lib64/etc 外追加 `mxgpu_lib/*.so*`（libmxomp.so 为 torchaudio 必需）；打包前清理 `__pycache__`、`*.pyc`、`torch/include`。
- 产物：`nanobot-tts-linux-x64-metax-v0.4.2.tar.gz`，7.9 GB，SHA-256 `6c4e84b859898a596c38d6140cbe717c52c3a7d281a269627ab02188f8bdc3be`，24,132 条目，1,078 个符号链接，无 `.a`/`torch/include`/`__pycache__`/`.DS_Store`。
- 语音交付目录：`packaging/build/voice-delivery-v0.4.2/`（TTS-Metax + STT v0.3.5 + SHA256SUMS + 语音交付说明.md）。
