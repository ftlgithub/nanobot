# TTS 部署方式咨询（Kylin V11 + 2× MXN260）

> 发送对象：Wanka
> 记录日期：2026-12-17
> 主机：192.168.12.26（Kylin V11）

## 环境

- 服务器：Kylin Linux Advanced Server V11 (Swan25)，x86_64，glibc 2.38，16 核，内存 125 GB
- GPU：2 × MetaX MXN260（单卡 64 GB），`mx-smi` 2.3.1
- 驱动：KMD 3.8.1；MACA 用户态 3.8.2.x（随应用携带）；PCIe Gen4 x8
- 模型：`Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice`（bf16，约 4.2 GB）
- 推理框架：faster-qwen3-tts 0.4.0 + qwen-tts-hf，torch 后端

## 当前部署方式

因为未找到可直接使用的 TTS 镜像，当前采用**自包含包 + 宿主机运行**：

| 内容 | 来源 |
|---|---|
| MACA 用户态（`lib`、`lib64`、`mxgpu_lib` 运行库） | 从厂商 vLLM 镜像提取，随应用包携带 |
| torch / torchaudio / torio / torchgen（2.10.0+metax3.8.2.2） | 同上 |
| 独立 Python 3.12 + 依赖 wheel | python-build-standalone + 离线 wheelhouse |
| 模型权重 | 本地目录 |
| 服务启动 | PM2 常驻，`LD_LIBRARY_PATH` 指向包内 MACA，宿主只安装 KMD 驱动（不需要 `/opt/maca`） |

主机上唯一的厂商镜像是通用 `vllm-metax`（vLLM + MACA + torch），不含 Qwen3-TTS 及其依赖；把它用于 TTS 只作为验证手段，不作为交付方案。

## 希望厂家协助

1. 这种随应用携带 MACA 用户态、通过 `LD_LIBRARY_PATH` 加载的方式是否被官方支持？是否有推荐做法（例如正式的 runtime 安装包而非拷贝库）？
2. 是否有推荐的 TTS 部署方式，或可用的 Metax TTS 镜像？
3. 包内携带 MACA 用户态用于内部交付是否有再分发限制或需要额外许可？
4. KMD 3.8.1 与 MACA 3.8.2.x 是否是推荐组合？是否有需要同步的固件版本？
5. 运行中观察到空闲线程忙等占用约 1.2 核 CPU（`MACA_MPS_MODE=1` 下）。是否有可配置的等待策略（如 `MACA_SYNC_POLICY`、`MACA_CPU_THREAD_POLICY`、`MACA_SIGNAL_WAIT_MODE`）？合法取值是什么，是否会影响 CUDA graph 捕获？

## 附：运行情况

- TTS 显存约 6 GB（GPU1），宿主 RSS 约 10.9 GB；
- 10 次合成中位 RTF 0.726，首包约 0.55 秒；
- 24 小时稳定性观察：无 ≥85 ℃ 采样。
