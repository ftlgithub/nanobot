# packaging/ — nanobot 离线安装包构建区

给无网机器用的自包含 tarball 在这里组装。构建机需联网，产物安装零网络。

> **测试人员先读**：[`docs/测试验收指南.zh-CN.md`](docs/测试验收指南.zh-CN.md)（随 `build-delivery.sh` 复制到交付根 `nanobot-delivery-v*/测试验收指南.zh-CN.md`；含交付物位置、WebUI 5 分钟快速开始、验收清单、已知边界与 FAQ）。

## 目录结构

| 路径 | 说明 | 进 git？ |
|---|---|---|
| `build.sh` | 一键双平台构建脚本（`./packaging/build.sh [macos\|linux\|all]`） | ✅ |
| `install.sh` | 装机脚本模板，随 tarball 发布 | ✅ |
| `locks/` | 双平台依赖锁（`requirements-*.txt`）＋说明 | ✅ |
| `tui-binaries/README.md` | TUI 二进制来源＋sha256（manifest） | ✅ |
| `RELEASES.md` / `RELEASES.zh-CN.md` | 发版记录（包名/sha/验证/限制，中英） | ✅ |
| `INSTALL.zh-CN.md` | 用户侧安装使用文档（随 tarball 发布） | ✅ |
| `workspace/` | 产品出厂 workspace 种子（`SOUL.md`、`TOOL_RULES.md`）；安装时覆盖进 `nanobot/templates/`，首次启动由 `sync_workspace_templates` 落到新 workspace（不覆盖已有文件） | ✅ |
| `extras/` | **内部资产 extras 包**：`stage-assets.sh`、`installer.py`、`install-extras.sh`、`安装说明.md`、`README.md` | ✅ |
| `extras/assets/` | extras 内部资产实际内容（内网信息/凭据/内部 wheel） | ❌ **gitignored** |
| `build-extras.sh` | extras 组包（资产 + 安装器 + 说明 → tarball + sha256） | ✅ |
| `tts/` | **TTS 语音合成包输入**：macOS / Linux CUDA / Linux Metax 依赖锁、PM2 配置、`RELEASES.md`、`INSTALL.md`／`INSTALL.linux.md`／`INSTALL.metax.md`、Metax 补丁 `sitecustomize.metax.py`、`PLAN.metax.md`／`SPIKE.metax.*.md`／`CHECKLIST.metax.md` | ✅ |
| `stt/` | **STT 语音转写包输入**：`start-whisper.sh`、PM2 配置、`RELEASES.md`、`INSTALL.md`、`README.md`；`stt/metax/` 为 GPU ASR 交付输入（`start-asr.sh`、`INSTALL.asr.md`） | ✅ |
| `build-asr.sh` | GPU ASR 组包（`./packaging/build-asr.sh`，Qwen3-ASR + vLLM，需 docker 与厂商镜像） | ✅ |
| `install-voice.sh` | PM2 隔离安装器（网关/TTS/STT 常驻；只管理自己的应用，不碰其他 PM2 应用和 `dump.pm2`） | ✅ |
| `install-stack.sh` | 语音栈安装向导（TUI，编排主包/TTS/ASR/PM2；`--yes` 非交互、`--check` 预检、`--lan on\|off`） | ✅ |
| `uninstall-stack.sh` | 卸载入口（默认删除全部本栈组件，可 `--keep` 保留、`--purge`/`--purge-data` 清理文件；不碰其他 PM2 应用） | ✅ |
| `tests/install-stack.test.sh` | 向导的桩运行时黑盒测试（Linux + macOS 检测、安装与驱动协议；不需要 GPU/docker/网络） | ✅ |
| `build-tts.sh` | TTS 组包（`./packaging/build-tts.sh [macos\|linux\|metax]`） | ✅ |
| `build-stt.sh` | STT 组包（`./packaging/build-stt.sh [macos\|linux\|all]`） | ✅ |
| `build/` | 构建输出（tarball、wheelhouse、解包目录） | ❌（GB 级，git-ignored） |
| `nanobot/tui/bin/`（仓库根下，非本目录） | TUI 二进制落盘处 | ❌（仅 `.gitkeep` 入库） |

> **主包 vs extras**：`build.sh` 出通用主包（`nanobot-offline-*`）；`build-extras.sh` 出**内部资产**
> extras 包（`nanobot-extras-*`，跨平台单包）。两者版本需配套；内部信息与凭据只在 extras 中。
> 详见 [`extras/README.md`](extras/README.md)。
>
> **语音包（独立演进，不进主包）**：`build-tts.sh` 出 `nanobot-tts-<平台>-*`；
> `build-stt.sh` 出 `nanobot-stt-<平台>-*`。体量 GB 级、可能单独上算力机，故与主包分开分发。

## 构建流程

**主包（通用，按平台）**

```
1. 前置校验：WebUI dist 新鲜、TUI zips 就位
2. 独立 Python（mac: uv 管理版；linux: python-build-standalone）
3. wheelhouse：按 locks/ 用 --platform 限定下载（Linux 限 manylinux2014）
4. 主包 wheel + TUI 解压 + install.sh + requirements.txt + 安装说明
5. tar + sha256 → packaging/build/<平台>/
```

**extras（内部资产，跨平台单包）**

```
1. packaging/extras/stage-assets.sh    # 从本机源收集资产（含清理凭据/产物校验）
2. packaging/build-extras.sh          # 前置校验 → 组包 → tar + sha256 + BUILD-INFO
   → packaging/build/extras/nanobot-extras-v<ver>.tar.gz
```

**语音包（STT/TTS，按平台）**

```
TTS — build-tts.sh
  1. 前置：扩展 tts-server 源码、对应平台依赖锁、模型权重（mac: MLX 6bit 缓存；linux: 原版权重；metax: 原版权重）
  2. 独立 Python + wheelhouse 离线装依赖 + service + 模型 + PM2 配置 + 安装说明
  3. tar + sha256 → packaging/build/tts/<平台>/
  注意：linux 分支必须在 Linux 容器内跑（staged Python 是 Linux 解释器，macOS 无法执行）
        metax 分支必须在沐曦宿主机上跑（需 docker + mx-smi；torch 从厂商镜像提取，MACA 用户态随包）
        metax 产物与 CUDA 版分开维护；语音交付目录 packaging/build/voice-delivery-v0.4.2/
        单独归集 TTS-Metax + STT（见其 语音交付说明.md）

STT — build-stt.sh
  1. 前置：模型 ggml-medium.bin（sha256 门禁）、ffmpeg 缓存、cmake + Xcode CLT（mac）/ docker（linux）
  2. whisper.cpp v1.9.1 源码编译 → whisper-server + 启动脚本 + 模型 + PM2 配置 + 安装说明
  3. tar + sha256 → packaging/build/stt/
  注意：两平台均源码编译。macOS 静态链接 + Metal 编入二进制（单文件自包含，无 lib/）；
        Linux 在 centos:7 容器内编译（目标机 glibc ≥2.17 即可），可在 macOS 上跑

ASR（Metax GPU）— build-asr.sh
  1. 前置：docker + 厂商 vLLM 镜像（wheelhouse 从其 Python 下载 soundfile/av）
  2. start-asr.sh + wheelhouse + INSTALL.md + BUILD-INFO → tar + sha256
     → packaging/build/stt/metax/
  注意：交付物不含模型与镜像；目标机需已有 Qwen3-ASR 模型目录和厂商镜像，
        运行在 GPU1（start-asr.sh 管理容器，默认 127.0.0.1:9100）
```

详见各阶段文档：`locks/README.md`（依赖策略）、`tui-binaries/README.md`
（二进制来源）、`extras/README.md`（extras 资产与安装器）、`RELEASES.md`（主包发版清单）、
`tts/RELEASES.md`、`stt/RELEASES.md`（语音包发版清单）。

## 验证

**主包**：干净环境安装（`install.sh` 退出码 0）＋全链路冒烟
（bootstrap → 建会话 → 发消息 → mutation 删除 → health）＋导入横扫。
macOS 用干净 HOME，Linux 用 docker 断网容器。历史验证记录见
`RELEASES.md`／`.scratch/offline-installer/issues/05-*`。

**extras**：断网环境装完主包 + extras 后，脚本退出码 0 且幂等、三个 CLI 可
`run_cli_app` 调起、6 个 skill 可见无重复、MCP 能启动列出 tools、
`installed.json` 无开发机绝对路径、主包冒烟仍通过。
见 `.scratch/offline-extras/spec.md`。

**STT**：macOS 实机 + Linux `centos:7` 容器各转写一段中文 clip 通过
（容器内 `ldd` 干净、目标机 glibc ≥2.17）。见 `stt/RELEASES.md`。

**ASR（Metax）**：`.58` 上从交付包一键启动，短句 0.42 s、28 秒长句 0.81 s 且文本正确，
仅占 GPU1；网关转写端到端通过。见 `stt/RELEASES.md` 的 v0.4.2 段。

**TTS**：NVIDIA CUDA 版仅在容器内验证过 service 编译、依赖 import 横扫、torch 后端接线、包内权重可解析；`/v1/audio/speech` 合成冒烟需 NVIDIA GPU 目标机。Metax/MACA 版已在 Kylin V11 + MetaX N260 上完成加载、图捕获、合成、长文本、并发、断连恢复、重启与 STT 并存验证（24 小时观察与桌面扩展点播待补）。见 `tts/RELEASES.md` 与 `packaging/build/tts/linux-x64-metax/verify-20261215/`。

## 后续可选项（已评估，暂缓）

| 项 | 现状 | 触发条件 |
|---|---|---|
| 可复现构建 | **不做**。`RELEASES.md` 里的哈希标识单次产物而非 commit（应用 wheel 内嵌构建时间戳，同 commit 重打磨哈希/体积会变）。分发校验用 `SHA256SUMS` 比对收到的那份文件即可，不依赖可复现。 | 需要对外分发、过供应链审计，或要求"重打必得同哈希"时 |
| `BUILD-INFO.txt` | **主包未加**（extras 包**已含**：source_commit/build_date/platform）。主包只拿 tarball 无法确定对应 commit（需配合 `RELEASES.md`）。 | 主包也需自描述来源时。约 20 行：记录 source_commit / build_date / lock 哈希 / app wheel 哈希 / TUI 哈希 |
