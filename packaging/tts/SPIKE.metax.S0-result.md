# S0 技术验证 Spike — 实测结果（TTS / Metax N260）

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 执行日期 | 2026-12-14 |
| 执行主机 | Kylin V11 (Swan25)，192.168.12.58，2 × MetaX N260 |
| 对应计划 | `packaging/tts/SPIKE.metax.S0.md`、`packaging/tts/PLAN.metax.md` 7.0 节 |
| 结论 | **Go（有条件）**：平台能力成立，需两项固定条件（`MACA_MPS_MODE=1` + transformers 5.15.1 与动态缓存补丁） |
| 实际耗时 | 约 2.5 小时（含 4.3 GB 模型传输 6.5 分钟、多轮依赖版本排查） |
| 对宿主影响 | 无（容器一次性，已删除；模型保留供 S1 使用） |

## 1. 结论摘要

七个判定项中六项通过、一项部分覆盖：Q1 设备映射通过，Q2 模型加载通过，Q3 图捕获通过，Q4 合成质量通过，Q5 性能通过（RTF 0.73–0.83），Q6 重复请求稳定性通过；Q4 的长文本子项与 Q6 的 24 小时共存观察留到 S4。

关键事实有三条。第一，MACA 的 CUDA 兼容层足以支撑 1.7B 模型加 `StaticCache` 的完整图捕获，两张图均成功，这原本是方案最大的不确定性。第二，**必须设置 `MACA_MPS_MODE=1`**，否则 `torch.cuda.Stream()` 会静默挂死（100% CPU、0% GPU、无报错），这是本次排查耗时最长的问题。第三，`transformers` 的可用版本窗口很窄：镜像自带的 5.16.1 与方案的 5.17.0 都会在生成或加载阶段失败，实际可用组合是 **5.15.1 + 动态缓存补丁**。

## 2. 逐项结果

### Q1 设备映射 — 通过

`MACA_VISIBLE_DEVICES=1` 与 `CUDA_VISIBLE_DEVICES=1` 生效，进程只出现在 GPU#1（BDF `0000:07:00.0`）。GPU0 占用全程保持 92.7% 不变，其上 4 个 vLLM 服务无任何波动。

### Q2 模型加载 — 通过

权重从本地目录加载，全程无网络请求。冷启动（加载 + 两张图捕获）实测 **46 秒**，可作为安装说明中的启动预期。

### Q3 图捕获 — 通过（有前置条件）

`PredictorGraph` 与 `TalkerGraph` 均捕获成功，日志依次出现 `CUDA graph captured!` 与 `Talker CUDA graph captured!`。

前置条件是 `MACA_MPS_MODE=1`。缺该变量时的表现为：日志停在 `Capturing CUDA graph for predictor...`，进程 99% CPU、GPU 利用率 0%、显存停在 4.6 GB，持续 9 分钟无进展；独立复现脚本显示挂点在 `torch.cuda.Stream()` 创建/等待阶段，而非模型算子。设置该变量后同一脚本 0.2 秒完成捕获。

### Q4 合成质量 — 通过（短文本）

首条请求返回 81 个 base64 分片，合计 **2.59 秒** 16 kHz 音频，峰值 10332、RMS 2036（非静音、无削顶），样本已留存供人耳复核。长文本（200 字）与音色切换未测，留到 S4。

### Q5 性能 — 通过

| 轮次 | 中位 RTF | 中位首包延迟 | 最大 RTF |
|---|---|---|---|
| 冷启动后首轮 10 次 | 0.725 | 0.558 s | 0.741 |
| 二次重启后 10 次 | 0.736 | 0.606 s | 0.768 |
| 最终配置 5 次 | 0.769（跳过首次） | 0.613 s | 0.828 |

RTF 全部小于 1，最差 0.828，仍有约 17% 余量。首包延迟约 0.6 秒，满足流式播放。

### Q6 重复请求与断连 — 通过

连续 20 次请求，其中第 5、12 次在流式返回中途主动断开：18 次成功、2 次按预期中断、0 次失败，总耗时 81 秒。显存在稳定后无增长（6070 → 6072 MiB）。服务显存占用约 6.1 GB，GPU1 占用从 36.3% 升至 45.5%。

## 3. 依赖版本结论

最终可用组合（全部在容器内实测）：

| 组件 | 版本 | 来源 |
|---|---|---|
| Python | 3.12.11 | 厂商镜像 |
| torch / torchaudio | 2.10.0+metax3.8.2.2 / 2.4.1+metax3.8.2.2 | 厂商镜像 |
| transformers | **5.15.1** | PyPI |
| faster-qwen3-tts | 0.4.0 | PyPI（纯 Python） |
| qwen-tts-hf | 0.1.1.post1 | PyPI（纯 Python） |
| speech-to-speech | 0.2.12 | PyPI（必须锁版本） |
| accelerate | 1.12.0 | PyPI（qwen-tts-hf 硬约束） |
| onnxruntime | 现行版本 | PyPI（`qwen_tts` 编解码器必需，原 CUDA 锁里已有） |

版本排查记录，供 S1 直接引用：

| 尝试 | 结果 |
|---|---|
| transformers 5.16.1（镜像自带） | 可加载；首次生成报 `Dimension out of range (expected to be in range of [-1, 0], but got 2)`，源于新式缓存层用 1-D 空张量占位 |
| transformers 5.17.0（方案初稿锁） | **加载阶段即失败**：`MimiConfig object has no attribute rope_theta` |
| transformers 5.18.0 | 同上，`rope_theta` 缺失 |
| transformers 4.57.3 | 失败：`Qwen3TTSTalkerCodePredictorConfig` 缺少 `standardize_rope_params` |
| transformers 5.15.1 + 动态缓存补丁 | **通过**，加载、捕获、合成、稳定性全部正常 |

补丁只改动态缓存层的惰性初始化，把 1-D 空占位改成同秩空张量，静态缓存层不受影响（改错会让 `StaticCache` 报 `setStorage ... out of bounds`）。补丁脚本见随附 `sitecustomize.py`，以 `PYTHONPATH` 注入，不修改三方包文件。

## 4. 其他实测发现

1. `language` 字段不接受 `zh`，只接受 `auto`/`chinese`/`english` 等。现有 `packaging/tts/INSTALL.linux.md` 的示例用 `"zh"`，会直接报 `Unsupported languages: ['zh']`，S1 需同步修正文档。
2. 镜像内缺少 `sox` 可执行文件，`speech_to_speech` 启动时打印 `SoX could not be found!`，但短文本合成不受影响；若长文本走重采样路径需再确认。
3. PyPI 上 `speech-to-speech` 已到 1.1.0（要求 transformers ≥ 5.18），不锁 0.2.12 会偏离验证组合。
4. 直接 `pip install accelerate` 会装到 1.16，与 `qwen-tts-hf` 的 `1.12.0` 冲突，需显式锁。
5. **方案初稿的 `transformers==5.17.0` 不可用**。该锁同时存在于 CUDA 版 TTS 包（`packaging/tts/requirements-linux-x64.txt`），而 CUDA 包的验证记录显示只做到 `AutoConfig` 加载，从未真正 `from_pretrained` + 生成，因此 NVIDIA 侧很可能存在同样的潜伏缺陷，建议单独立项复验，不在本次 Metax 交付范围内处理。

## 5. 对 S1 的影响

| 项目 | 调整 |
|---|---|
| 依赖锁 | `requirements-linux-x64-metax.txt` 以 transformers==5.15.1 为基线，显式锁 accelerate==1.12.0、speech-to-speech==0.2.12、onnxruntime、soundfile、librosa、sox；剔除 CUDA/nvidia/triton |
| 运行补丁 | 包内新增 `service/sitecustomize.py`，PM2 配置设 `PYTHONPATH=<pkg>/service`；补丁原因写入 `BUILD-INFO.txt` |
| PM2 配置 | 必须显式设置 `MACA_MPS_MODE=1`，与 `MACA_VISIBLE_DEVICES=1` 并列；缺前者会导致启动静默挂死 |
| 安装说明 | `language` 示例改为 `auto`；补充启动约 50 秒、显存约 6 GB、SoX 缺失为无害告警 |
| 构建脚本 | 从镜像提取 torch 时，同时提取 `torchaudio`；transformers 等纯 Python 依赖全部走 wheelhouse |
| 验收 | S4 增加长文本（200 字）、音色切换、扩展端到端与 24 小时共存观察 |

## 6. 残留风险

1. 动态缓存补丁属于三方包行为修正，上游修复后应回退；需在 `BUILD-INFO` 与 `RELEASES` 记录版本锁定理由，避免后人误升级。
2. RTF 余量约 17%，若现场并发叠加或长文本触发不同解码路径，可能逼近 1.0，S4 需在真实扩展请求模式下复测。
3. 长文本与断连后的音频完整性尚未验证，仅验证了「断连后服务仍可用」。
4. 图捕获依赖 MPS 模式，若现场策略禁止 MPS，需要重新评估（当前 vLLM 容器同样使用该模式，风险较低）。

## 7. 证据清单

留存于 `packaging/build/tts/linux-x64-metax/spike-20261214/`：

| 文件 | 内容 |
|---|---|
| `final.log` | 最终配置启动日志（图捕获、warmup、服务就绪） |
| `uvicorn8.log` | 补丁生效后的首次成功启动日志 |
| `s1.wav` | 合成样本（2.59 s，16 kHz），供人耳判定 |
| `sample_00.wav` | 计时脚本第一轮合成样本 |
| `sitecustomize.py` | 动态缓存补丁 |
| `measure_tts.py` / `soak_tts.py` / `decode_tts.py` | 计时、稳定性、解码脚本 |

主机侧保留：`/data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice`（4.3 GB，S1 打包直接复用）；一次性容器已删除，GPU1 占用回到 36.3%。
