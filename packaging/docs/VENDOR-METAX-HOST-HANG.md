# 主机用户态无响应问题咨询（Kylin V11 + 2× MXN260）

> 发送对象：Wanka
> 记录日期：2026-12-17
> 主机：192.168.12.26（Kylin V11）

## 环境

- 服务器：Kylin Linux Advanced Server V11 (Swan25)，x86_64，glibc 2.38，16 核，内存 125 GB（swap 3 GB）
- GPU：2 × MetaX MXN260（单卡 64 GB），`mx-smi` 2.3.1
- 驱动：KMD 3.8.1；MACA 用户态 3.8.2.x（容器内）；PCIe Gen4 x8
- 运行负载：4 个 vLLM 推理容器（Qwen3.6-27B、Embedding、Reranker、MinerU）、1 个 TTS 进程、1 个 vLLM ASR 容器、FastGPT 相关容器若干

## 运行中的服务（2026-12-17 12:29 采样）

### 主机原有程序（其他安装脚本 / 厂商镜像，本栈不改动）

| 程序 | 运行方式 | 状态 |
|---|---|---|
| `vllm-qwen3.6-27b-w8a8-1` | docker | Up 2 weeks |
| `vllm-qwen3-embedding-4b-2` | docker | Up 2 weeks |
| `vllm-qwen3-reranker-0.6b-4` | docker | Up 2 weeks |
| `mineru-api` | docker | Up 8 minutes |


### 我们部署的程序

**本次语音交付（本栈，由本次交付脚本管理）**

| 程序 | 运行方式 | 状态 | 资源 |
|---|---|---|---|
| `nanobot-gateway` | PM2 + systemd 单元 | online | 约 170 MB |
| `nanobot-tts` | PM2 + systemd 单元 | online | 约 9.2 GB RSS |
| `qwen3-asr` | docker 容器 | Up 43 hours | GPU1，约 19.4 GB |

**其他已部署服务（同一团队部署，非本次语音交付）**

| 程序 | 运行方式 | 状态 |
|---|---|---|
| `fastgpt-app` / `fastgpt-plugin` / `fastgpt-aiproxy` / `fastgpt-aiproxy-pg` / `fastgpt-code-sandbox` / `fastgpt-mcp-server` / `fastgpt-minio` / `fastgpt-mongo` / `fastgpt-pg` / `fastgpt-redis` | docker | Up 2 weeks |
| `mongod` / `node` / `next-server` 等宿主进程 | 宿主机 | 运行中（mongod 约 12.2 GB，node 约 4.4 GB） |

PM2 中还运行着约 20 个平台应用（如 `buzapp`、`gateway-mbus`、`mfs-server`、`snmpapp` 等），由其他安装脚本部署，与本栈互不影响。

## 触发场景（观察上下文）

- 时间：2026-12-17 上午，约 11:32 与 12:2x 两次。
- 操作：把 8.2 GB 的交付包 `nanobot-delivery-v0.4.2.tar.gz` 通过 **rsync over SSH（端口 22）** 传输到主机 `/tmp/`；期间没有其他人为操作。该主机 `/tmp` 为 **tmpfs（63 GB，占用内存）**，因此这次传输实际消耗约 8.2 GB 内存。
- 主机当时状态：内存已接近占满（可用 0–5 GB），load average 数百。
- 结果：传输中断（`Timeout, server ... not responding`），随后 ping 仍正常，但 SSH（banner exchange 超时）及其他所有 TCP 服务无响应。
- 恢复：11:56 内核 OOM killer 杀掉一个 GUI 进程后，服务恢复响应。
- 说明：rsync 进程自身开销很小，但传输目标是内存文件系统，文件本身即占用内存，是当时内存压力的直接来源之一。后续已改为传输到磁盘目录（`/root/...`）以规避。

## 现象

- 主机仍能 ping 通：`0% packet loss`，RTT 约 0.4 ms。
- 但所有 TCP 服务无响应：
  - SSH：TCP 能建立，但 `Connection timed out during banner exchange`（sshd 不返回 banner）
  - 网关端口 18790 / 8765、TTS 8081、ASR 9100 全部超时
- 故障前观察到：load average 约 27，可用内存仅约 4–5 GB；恢复后采样 load average 为 `47 / 267 / 437`。
- 24 小时温度采样正常：GPU0 最高 82 ℃、GPU1 最高 73 ℃，无 ≥85 ℃ 采样，功耗峰值 216 W / 90 W（上限 248 W）。

## 恢复后采集到的证据（2026-12-17 12:04）

- 主机**未重启**：`up 21 days`。
- 内存严重耗尽：

```text
Mem:  125 total, 124 used, 0 free, 0 available
Swap:   3 total,   3 used, 0 free
load average: 55.95 226.84 411.89   44 running / 4566 threads
```

- 内核日志出现**全局 OOM**（11:56:27）：

```text
systemd invoked oom-killer ... global_oom
Out of memory: Killed process 6511 (ukui-control-ce) ... oom_score_adj:100
```

  OOM killer 杀死该进程后，sshd 等服务恢复响应。
- 进程内存占用（RSS 汇总，恢复后采样）：

| 进程 | RSS |
|---|---|
| VLLM::EngineCor | 43.8 GB |
| vllm | 28.4 GB |
| mongod | 12.2 GB |
| mineru-api | 11.4 GB |
| python（TTS） | 9.4 GB |
| node | 4.4 GB |
| next-server | 1.6 GB |

- 更早的 GPU 驱动告警（12 月 14 日，非本次事件）：

```text
MXCD.B700.D0.RINGBUF.ERROR wait_ret failed, -110
MXCD.B700.D0.RINGBUF.ERROR create ringbuf failed, -110
```

- NVMe 读错误曾在 12 月 6 日、10 日出现（`I/O Error sct 0x3 / sc 0x71`）。

## 内存基准（2026-12-17 14:47，重启后）

主机于 14:38 左右重启，所有服务恢复后采样，作为后续几天的对比基准。

```text
uptime   4 分钟
load     15.35 / 15.12 / 9.19
内存     125 GB 总量，101 GB 已用，可用 23 GB，缓存 18 GB
```

> 以下三种视角互相重叠（容器 cgroup 与进程 RSS 会计同一批页面），**不要相加**，分别对比即可。

### 按容器（cgroup RSS）

| 容器 | 内存 |
|---|---|
| `qwen3-asr` | 19.33 GB |
| `vllm-qwen3.6-27b-w8a8-1` | 16.47 GB |
| `vllm-qwen3-embedding-4b-2` | 14.90 GB |
| `vllm-qwen3-reranker-0.6b-4` | 14.89 GB |
| `mineru-api` | 7.83 GB |
| `fastgpt-code-sandbox` | 0.95 GB |
| `fastgpt-app` | 0.72 GB |
| 其余 FastGPT 容器 | 合计约 0.3 GB |

### 按宿主进程名汇总（RSS）

| 进程 | 内存 |
|---|---|
| `VLLM::EngineCor`（全部引擎） | 44.30 GB |
| `vllm`（全部引擎） | 38.85 GB |
| `python`（主要是 TTS） | 10.86 GB |
| `mineru-api` | 10.01 GB |
| `mongod` | 7.91 GB |
| `node` | 4.77 GB |
| `MainThread` | 1.81 GB |
| `next-server` | 0.77 GB |
| `python3` | 0.47 GB |
| 其他 | 各 < 0.5 GB |

### 按 PM2 应用

| 应用 | 内存 |
|---|---|
| `nanobot-tts` | 10.85 GB |
| `nanobot-gateway` | 0.17 GB |
| 平台应用（`executor-processapp`、`buzapp`、`snmpapp` 等） | 每个 0.1–0.4 GB |

### 几天后的对比方法

在同一主机、同一负载状态下重复采集这三张表（`docker ps` + cgroup `memory.stat`、`ps -eo rss,comm`、`pm2 jlist`），与本节的数值逐项比较，重点看：

- `VLLM::EngineCor` + `vllm` 的合计是否持续增长；
- `qwen3-asr` 容器是否从 19.3 GB 继续上升；
- `nanobot-tts` 是否稳定在约 10.9 GB；
- 可用内存与 swap 使用是否再次逼近耗尽。

## 当前判断

本次「主机无响应」与**宿主内存耗尽（global OOM）+ 极高 load** 吻合，而不是 GPU 掉卡或网络故障。GPU 侧的空闲忙等轮询是 CPU 占用因素，但内存大头来自多个 vLLM 引擎及 mongod/MinerU/TTS 等宿主进程的总和。

## 希望厂家协助

1. 多容器、多 vLLM 引擎共存时，MXN260 宿主侧内存（非显存）的官方规划建议是什么？`VLLM::EngineCor` 与 `vllm` 进程合计约 72 GB 的宿主 RSS 是否正常，是否有可调上限或已知泄漏？

## 附：可补充的信息

如需更多信息，可提供：`mx-smi -s`、`mx-smi --show-version`、完整 `dmesg`、`journalctl -k`、`/var/log/messages`、`docker stats`、`pm2 jlist`。

如有必要，可提供**远程方式**（SSH 或远程桌面，具体工具、账号与时段另行确认），由 Wanka 技术人员在线查看主机运行状态、GPU 指标与日志。远程访问在约定时间窗口内开通，我方人员陪同，查看结束后立即回收。注意：主机无响应期间无法远程登录，远程方式适合在恢复后或负载复现时观察。
