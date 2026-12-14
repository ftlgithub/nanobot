# S0 技术验证 Spike（TTS / Metax）— 目的、判据与执行手册

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 文档版本 | v0.1 |
| 编写日期 | 2026-12-14 |
| 上游文档 | `packaging/tts/PLAN.metax.md`（7.0 节为本阶段的摘要版） |
| 目标主机 | Kylin V11 (Swan25)，192.168.12.58，2 × MetaX N260 |
| 阶段性质 | 一次性验证，可回滚，不改仓库、不改宿主 |
| 预估耗时 | 1 小时（含 4.2 GB 模型传输）；时间盒上限 4 小时 |

## 1. 一句话目的

S0 只回答一个问题：**Qwen3-TTS 1.7B 这个模型在 N260 上到底能不能真跑起来、够不够快、是否只吃 GPU1。**

它是整个方案唯一的「存在性门槛」：S0 不通过，后续的构建脚本、依赖锁、MACA 裁剪、打包全部作废；S0 通过，剩下的都只是工程问题。

## 2. 证据边界

已有的探测只说明 MACA 的 CUDA 兼容层是活的，不足以证明这个模型能跑。两者的差距正是 S0 存在的理由。

| 已证明（2026-12-14 实测） | 未证明（S0 要补） |
|---|---|
| `torch.cuda.is_available() = True`，`device_count = 1` | 设备号映射是否真的是 GPU1（而不是被 MACA 重新编号为 0 号卡） |
| 4 元素张量的 `x + 1` 能被 `torch.cuda.CUDAGraph` 捕获 | 1.7B 模型 + `transformers.StaticCache` 的图捕获（含 `index_copy_`、动态 mask、逐 token replay） |
| `torch.bfloat16` 可用 | 真实权重下 bf16 的 mcBLAS / mcDNN 矩阵乘与 SDPA 注意力数值是否正确 |
| 镜像是 Kylin V11 专用，Python 3.12.11 | transformers 5.17 与 torch 2.10+metax 这一从未配对过的组合能否加载模型 |
| torchaudio 2.4.1+metax 存在 | `qwen_tts` 编解码器依赖的 `torchaudio.compliance.kaldi` 能否 import 并正常重采样 |
| — | 实时率、首包延迟、显存峰值、长文本与断连行为 |

代码层面能读到的只是「它要求 CUDA 图 + SDPA」，读不到的是「MACA 实现这两件事时会不会在某个算子处断掉或算错」。这类问题没有静态分析的答案，只能实跑。

## 3. 六个可判定的问题

### Q1 设备映射对不对

**为什么问**：`MACA_VISIBLE_DEVICES` / `CUDA_VISIBLE_DEVICES` 在 MACA 下是否等价于 NVIDIA 语义，没有文档保证。若映射错，TTS 会挤到已占 92.7% 的 GPU0 上，直接 OOM 或拖垮现有 Qwen3.6 服务。

**怎么验**：容器内 `torch.cuda.current_device()` 与 `torch.cuda.get_device_name(0)`；宿主 `mx-smi --show-process` 看该 PID 落在哪个 GPU# 与 BDF（GPU1 应为 `0000:07:00.0`）。

**通过条件**：进程只出现在 GPU1，GPU0 上 4 个 vLLM 进程的显存占用无变化。

**失败含义**：环境变量语义不符，属可修（改用 MACA 专属变量或 `maca-smi` 绑定方式，30 分钟内可解决，不计入 No-Go）。

### Q2 模型能否加载

**为什么问**：权重加载走 `qwen_tts.Qwen3TTSModel.from_pretrained(device_map=..., attn_implementation="sdpa")`，会触发 transformers 与 torch 的版本协同；这是打包前唯一没验证过的版本配对。

**怎么验**：启动日志、`/health`、以及 `mx-smi --show-memory` 中权重落卡后的占用。

**通过条件**：加载完成且日志显示权重来自本地目录，全程无网络请求；加载耗时记录在案（用于安装说明中的启动预期）。

**失败含义**：配对问题，通常可降 transformers 到 `qwen-tts-hf` 允许的最低 5.15.1 解决，属可修。

### Q3 图捕获能否成立（生死线）

**为什么问**：`faster_qwen3_tts` 的 torch 后端全部性能依赖 CUDA graph：`PredictorGraph` 与 `TalkerGraph` 各捕获一张图，逐 token replay。MACA 对图捕获的支持是整个方案里最不确定的一环，也是唯一无法用替代实现绕过的一环（`ggml` 后端没有 MACA 构建）。

**怎么验**：首次请求前后的日志（`Building CUDA graphs` → 捕获完成），以及捕获耗时。

**通过条件**：两张图均捕获成功，无算子缺失、无非法内存访问、无 stream 语义错误；捕获耗时记录在案。

**失败含义**：方案作废级。处理路径见第 4 节 B 类。

### Q4 合成结果对不对

**为什么问**：能跑不等于算对。图捕获成功但输出噪声、静音或机械重复，是 MACA 上最典型的数值问题，且只有人耳能判定。

**怎么验**：合成 3 条中文（短句、长句、数字与英文混合），解码为 WAV 后实际播放。

**通过条件**：HTTP 200；WAV 为 16 kHz；总时长大于 1 秒；**语音清晰可辨、语气自然、无爆音/断续/复读**。

**失败含义**：C 类，属难修，需逐层对拍并交沐曦，不在 S0 内自行打补丁。

### Q5 够不够快

**为什么问**：TTS 是流式播放，RTF 大于 1 意味着合成速度赶不上播放速度，扩展端会出现「播一句停一下」。这决定的是产品可用性，不是技术可行性。

**怎么验**：跳过首次（含图捕获）后连续 10 次合成，记录墙钟耗时与解码后音频时长，取中位数；同时记录首个 base64 分片到达的时间作为首包延迟。

**通过条件**：RTF 中位数 < 1.0（建议留余量，目标 < 0.7）；首包延迟 < 1.5 秒。

**失败含义**：D 类，不是修 bug，而是回需求侧决策（缩短 chunk 长度、接受延迟、或换引擎）。

### Q6 扛不扛得住重复请求

**为什么问**：图捕获后的静态 KV cache 与固定缓冲区在多次请求、长文本、客户端中途断开三种情况下容易暴露状态残留；这类缺陷不会在单次演示中出现，但会让服务在真实现场「用一会就哑」。

**怎么验**：连续 20 次合成；其中一次在流式返回中途 `kill` 客户端；随后再发 3 次请求。全程采 `mx-smi --show-memory`。

**通过条件**：无进程崩溃；断连后仍能正常合成；显存占用在稳定后无持续增长（第 5 次与第 20 次的差值 < 300 MB）。

**失败含义**：可围堵（重试、进程重启策略），但若频繁崩溃则阻塞上线。

## 4. 失败形态分级与决策树

| 类型 | 典型表现 | 性质 | 处理 | 时间上限 |
|---|---|---|---|---|
| A 环境/配置 | 设备映射错、缺 `lib*.so`、import 失败 | 可修 | 就地修正后重跑该问题 | 30 分钟 |
| B 图捕获 | `operation not supported`、`capture must be on a non-default stream`、illegal memory access | 视实现而定 | 依次试：`attn_implementation="eager"` → 单流捕获/warmup 调整 → MACA 参数（如 `MACA_SMALL_PAGESIZE_ENABLE`）→ 交沐曦 | 每个变体 20 分钟 |
| C 数值/音频质量 | 跑通但噪声、静音、复读、失真 | 难修 | 不自研补丁；收集证据升级厂商 | 立即升级 |
| D 性能不达标 | RTF ≥ 1.0，或首包延迟 > 3 秒 | 产品取舍 | 回需求侧讨论，不继续硬打包 | 立即回报 |

决策顺序：A 修完重测 → B 三变体耗尽仍失败则升级或终止 → C 直接升级 → D 交需求侧。整体时间盒 4 小时，超时即出「未通过，需外部支持」结论，不无限期试错。

## 5. 执行手册

### 5.1 准备（5 分钟）

确认 `.58` 上 4 个 vLLM 容器运行正常、GPU1 显存余量、镜像存在；确认本机存在可复用的模型目录（避免重新下载 4 GB）。

```bash
ssh kylin11 'docker ps --format "{{.Names}}\t{{.Status}}"; mx-smi --show-memory | head -30; \
  docker images | grep kylinv11'
```

### 5.2 传输模型（10–20 分钟）

从本机已有构建产物直接同步，不经公网：

```bash
rsync -a --partial --info=progress2 \
  packaging/build/tts/linux-x64/nanobot-tts-linux-x64-v0.3.5/models/Qwen3-TTS-12Hz-1.7B-CustomVoice/ \
  kylin11:/data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice/
```

校验：`config.json` 存在、顶层 `*.safetensors` 非空、目录约 4.2 GB。

### 5.3 起一次性容器（5 分钟）

只暴露 GPU1，只挂载模型与服务源码，端口用 18081 避免与现有服务冲突：

```bash
docker run --rm --name tts-spike \
  --device /dev/mxcd --device /dev/dri \
  -e MACA_VISIBLE_DEVICES=1 -e CUDA_VISIBLE_DEVICES=1 \
  -v /data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice:/models/m:ro \
  -v /root/spike/service:/svc:ro -p 18081:8081 \
  cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64 \
  bash -lc 'pip install -q faster-qwen3-tts==0.4.0 qwen-tts-hf speech-to-speech soundfile sox requests \
    && NANOBOT_TTS_MODEL_DIR=/models/m NANOBOT_TTS_DEVICE=cuda HF_HOME=/models \
       HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 \
       python -m uvicorn main:app --host 0.0.0.0 --port 8081 --app-dir /svc'
```

`/root/spike/service` 放 `main.py`、`llm_bridge.py`、`mlx_guard.py`、`text_chunk.py`、`tts_budget.py`、`warmup.py`，取自 `~/.nanobot/workspace/chrome-extension/tts-server`。

### 5.4 逐项取证

```bash
# Q1 设备映射
docker exec tts-spike python -c \
 'import torch;print(torch.cuda.current_device(), torch.cuda.get_device_name(0))'
mx-smi --show-process

# Q2 加载：看容器日志里的模型路径与耗时
docker logs -f tts-spike

# Q3/Q4/Q5：计时 + 解码 + 试听
python3 spike_measure.py 10     # 见 5.5 脚本
ls -l /tmp/spike/*.wav          # 人工试听 3 条

# Q6 稳定性
mx-smi --show-memory; mx-smi --show-process
```

### 5.5 计时脚本模板

```python
# spike_measure.py —— 记录 RTF、首包延迟、显存前值；样本存 /tmp/spike
import base64, io, json, os, statistics, sys, time
import requests, soundfile as sf

URL = "http://127.0.0.1:18081/v1/audio/speech"
TEXT = "你好，这是离线包合成测试，用于验证实时率。"
os.makedirs("/tmp/spike", exist_ok=True)

rows = []
for i in range(int(sys.argv[1]) if len(sys.argv) > 1 else 10):
    t0 = time.time()
    r = requests.post(URL, json={"input": TEXT, "stream": True, "language": "zh"}, stream=True)
    r.raise_for_status()
    first = None
    total = 0.0
    for line in r.iter_lines():
        if not line:
            continue
        if first is None:
            first = time.time() - t0
        data = base64.b64decode(line)
        arr, sr = sf.read(io.BytesIO(data), dtype="int16")
        total += len(arr) / sr
        open(f"/tmp/spike/{i:02d}.wav", "ab").write(data)
    wall = time.time() - t0
    rows.append((wall, total, first or -1, wall / total if total else 999))
    print(f"#{i}: wall={wall:.2f}s audio={total:.2f}s rtf={rows[-1][3]:.2f} first={first:.2f}s")

print("median rtf:", round(statistics.median(r[3] for r in rows), 3))
print("median first:", round(statistics.median(r[2] for r in rows), 3))
print("median wall:", round(statistics.median(r[0] for r in rows), 3))
```

注意首次请求包含图捕获，单独记录、不计入中位数。

### 5.6 收尾

```bash
docker stop tts-spike            # --rm 自动删除容器
```

模型目录保留（后续 S1 打包继续用）；如不再需要，`rm -rf /data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice` 回收 4.2 GB。

## 6. 记录表模板

| 编号 | 结论（通过/不通过/未测） | 关键数据 | 证据文件 |
|---|---|---|---|
| Q1 设备映射 | | 当前设备号；GPU# 与 BDF；GPU0 变化 | `mx-smi-process.txt` |
| Q2 模型加载 | | 加载耗时；权重路径；是否联网 | `startup.log` |
| Q3 图捕获 | | 两张图耗时；是否报错 | `capture.log` |
| Q4 合成质量 | | 3 条样本时长；人耳结论 | `/tmp/spike/*.wav` |
| Q5 性能 | | RTF 中位数；首包延迟中位数 | `rtf.csv` |
| Q6 稳定性 | | 20 次结果；断连后恢复；显存差 | `mem.csv`、`soak.log` |
| 总体 | Go / No-Go | 若不通过：类型（A/B/C/D）与下一步 | — |

签字与日期：____________

## 7. 本阶段明确不做

- 不验证打包链路（`docker cp` torch、MACA 裁剪、依赖锁、tar 结构）——属 S1 / S3。
- 不验证离线自足性——容器内允许联网装包，离线验证在 S3 的干净机自检。
- 不验证 PM2 常驻、宿主重启恢复——属 S2 / S4。
- 不改仓库、不动宿主系统、不安装 MACA、不触碰现有 vLLM 容器。

S0 故意绕开所有工程细节，只用「一次性容器 + 现成镜像 + 现成源码」测模型与硬件。这样一旦失败，可以立刻判定是平台问题而非打包问题。

## 8. 产出物

1. Go/No-Go 结论（第 6 节记录表）。
2. 启动与图捕获日志。
3. RTF / 首包延迟数据与原始 CSV。
4. 至少 3 条合成音频样本，供人耳判定。
5. `mx-smi` 显存、进程归属、采样数据。

留存路径：`packaging/build/tts/linux-x64-metax/spike-YYYYMMDD/`（构建机与本地各一份）。这些同时作为 S4 验收的对照基线：若 S0 的 RTF 为 0.6，而 S4 掉到 1.2，即可判定是打包或配置引入的回退。

## 9. 成本与回滚

耗时约 1 小时；磁盘占用约 13 GB（模型 4.2 GB + 容器层），模型可在 S1 复用。回滚只需 `docker stop`（容器为 `--rm`）与可选地删除模型目录，无宿主配置残留、无仓库变更。

## 10. 需要升级厂商时提供的材料

若落入 B 或 C 类，一次性把下列材料交给沐曦，避免来回取证：

- 镜像标签、`mx-smi -v`、KMD 版本、`/opt/maca/Version.txt`；
- `torch.__version__`、`transformers.__version__`、Python 版本；
- 完整 traceback（含缺失或不支持的算子名）；
- 最小复现脚本（加载模型 → 图捕获 → 单次前向），以及模型目录的 `config.json`；
- 同一模型在 NVIDIA 上的预期输出样本，便于数值对拍。
