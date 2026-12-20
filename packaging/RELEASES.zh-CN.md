# 离线安装包发版记录

## v0.4.2（2026-12-08，fork main ＋ 离线打包；Kylin V11 x86_64 目标）

源码版本：`8802fc230`（`fix(fork): suppress NAV when the answer denies the route`）。应用 wheel 与 WebUI 构建自该提交；构建时工作区仅有打包侧改动（Linux 依赖锁重生成＋打包文档＋出厂 workspace 种子），未改应用源码，故构建脚本脏检查使用 `ALLOW_DIRTY=1`。

> **哈希是「单次构建产物」的标识，不是「某 commit」的标识。** 同一 commit 重打磨
> 会产生不同 SHA-256（体积也会略有差异），因为应用 wheel 内嵌构建时间戳。下表只
> 标识某个具体产物；每次重打都必须重新验证并更新记录。

| 平台 | 安装包 | 大小 | SHA-256 |
|---|---|---|---|
| Linux x64（glibc 2.17+） | `nanobot-offline-linux-x64-v0.4.2.tar.gz` | 213 MB | `98e8d4e13033f5d547e71ee8ffd60a59fe025573d53bc0f60b12e2855a9bec5a` |
| macOS arm64 | `nanobot-offline-macos-arm64-v0.4.2.tar.gz` | 124 MB | `f8f5d41e13eb0d2f27a1cea80cb10e83232af01af16cb99e2fcd43ec25d818de` |

本轮重打 Linux x64 与 macOS arm64；macOS 包于 2026-12-20 用 `./packaging/build.sh macos` 重打（源码版本同 `8802fc230`；修复 `build.sh` 解析 `uv python find 3.12` 符号链接并使用包内 3.12 构建应用 wheel；`requirements-macos-arm64.txt` 从旧的 89 pin 按当前 `pyproject.toml` 重新生成 108 pin，补齐 `aiohttp`/`yarl`/`sigstore` 与当前 `ddgs`/`dulwich`/`pypdf` 下限，锁 sha256 `01f85c04ec672142956e964cd11cd6be9b5306c5942b293e0a1d2c44343312ba`）。

Linux 包于 2026-12-08 重新封装，修正 `安装说明.md` 的 v0.3.5 版本号、过期的 89 依赖数量，以及 extras 缺失的 `--data-dir`；同时让 `nbctl.sh` 自动探测 `<prefix>` 与 `<data-dir>`，并按配置的 WebSocket 地址显示 WebUI。应用 wheel 与 WebUI 仍来自 `8802fc230`，安装说明修正提交为 `5ce3e9357`，`nbctl.sh` 修正提交为 `feb01900d` 与 `6cd580ff8`。

### 打包修复：去掉 macOS xattr PAX 头

`build.sh` 两处 `tar` 均加 `--no-xattrs`。macOS bsdtar 默认把 `com.apple.provenance` 写成 `LIBARCHIVE.xattr.*` PAX 头，GNU tar 解包会逐文件告警；本次产物在 Kylin 上 `tar -xzf` 的 stderr 为 0 行。GNU tar 1.35 同样接受该参数，跨平台构建无需分支。

### 出厂 workspace 种子（本次重打新增）

主包新增 `packaging/workspace/`：`install.sh` 安装时把 `SOUL.md`、`TOOL_RULES.md` 覆盖进 `nanobot/templates/`；网关首次启动时由 `sync_workspace_templates()` 补进 workspace。只补缺失文件，已有 workspace（含用户定制）不被覆盖，升级不会吃掉现有 `SOUL.md`。

- 种子 `SOUL.md` sha256 `3de8dfc6d076549e4123bbac6dd38b73672169ed5b46e0d4efbb8f65db2e7089`
- 种子 `TOOL_RULES.md` sha256 `56f2e1cf09efe1a070dfe66354071531c55dd7280c1a3890766236316f01954e`

### 依赖锁修复（本轮关键改动）

`packaging/locks/requirements-linux-x64.txt` 此前仍是 0.3.x 的 89 个 pin：缺 `aiohttp`/`yarl`/`sigstore`，`ddgs`/`dulwich`/`pypdf` 低于 0.4.2 `pyproject` 的下限，装完 `pip check` 会报错。已按当前 `pyproject.toml` 重跑 `uv pip compile pyproject.toml --python-version 3.12 --python-platform x86_64-unknown-linux-gnu`（107 pins，sha256 `da9e1da31c43fda7fbc023d8d698669c6aee4f0f398f49c8f2070cb4feecc9f6`），并重贴三项 manylinux2014 cap：`pillow==12.2.0`、`rapidfuzz==3.13.0`、`tiktoken==0.11.0`。该锁修改在记录时尚未提交。

### 包内容（Linux x64）

- 独立 Python 3.12（python-build-standalone `20260901`，x86_64-unknown-linux-gnu）
- 108 个 wheel（锁定版 wheelhouse，manylinux2014 平台）
- 预构建 WebUI（本轮重新 `bun run build`）
- TUI v0.4.2 Linux x64 原生二进制（sha256 `1aa2870c295ef0e9cd77ad53ab088e62c694e59d555a3b288e0d114054955a47`）
- `install.sh` / `install-interactive.sh` / `nbctl.sh` / `requirements.txt` / `安装说明.md`

### 验证结果（2026-12-08，Kylin Linux Advanced Server V11 (Swan25)，192.168.12.58）

目标机实测：x86_64、glibc 2.38、内核 6.6.0、无既有 nanobot 安装。

- 断网安装（`bash install.sh <prefix>`）退出码 0；`nanobot v0.4.2`；`import nanobot, nanobot.agent.loop, nanobot.webui.ws_http, nanobot.channels.manager` OK。
- `pip check` 只剩三项 manylinux2014 cap（pillow/rapidfuzz/tiktoken），无缺包、无其他版本冲突。
- TUI 二进制为 ELF x86-64，`ldd` 无缺失库。
- extras 包同机安装两次均退出 0（幂等）：3 个 CLI 入口（`dct-north-cli`、`cli-anything-asset-historical-data`、`chart`）、6 个 skill、`fastgpt-knowledge` MCP 合并进 config 且 command 指向自带 Python；网关日志 `MCP server 'fastgpt-knowledge': connected, 3 capabilities registered`。
- 网关冒烟：`/health`（18799）返回 200（version 0.4.2、websocket running）；`/webui/bootstrap`（8765）返回 200 并签发 token；进程退出后无残留监听。
- 本次产物（新 SHA）复验：解包 0 警告；安装退码 0；网关 `--foreground` 起于 18801/8776，`/health` 与 `/webui/bootstrap` 均 200；新 workspace 的 `SOUL.md`/`TOOL_RULES.md` 与出厂种子同哈希；预置自定义 `SOUL.md` 的 workspace 不被覆盖。

### macOS arm64 v0.4.2 验证（2026-12-20，macOS 27.0 / Apple M4 / 24 GB）

- `install-stack.sh --check`：`操作系统：macOS 27.0`、`架构：arm64`、`C 库：Apple libc（macOS，不适用 glibc）`、`显卡：Apple M4`、`内存：24 GB`、`main/extras ✔ 可安装`、`tts/asr ✘`（macOS 不支持，需 Linux x86_64 + MetaX 显卡/驱动 mx-smi）。
- 从交付目录 `install-stack.sh --yes --components main,extras --resident manual` 实际安装到临时前缀：main/config/gateway/extras 4 步全部 done；`nanobot v0.4.2`、`/health` 200（websocket running）、`pip check` 无冲突；extras 写入 `cli-apps/installed.json`、workspace skills 与 fastgpt-knowledge MCP；重跑 `main`/`config`/`extras` 跳过，gateway 检测已就绪后也跳过。
- 交付目录 `packaging/build/nanobot-delivery-v0.4.2/main/` 与 `SHA256SUMS` 已纳入 macOS arm64 包并校验通过（`build-delivery.sh --check`）。

### Extras 包（内部 CLI / skill / MCP）

与主包**同版本配套**；**跨平台**（内容全为纯 Python/markdown，无平台二进制）。

| 安装包 | 大小 | SHA-256 |
|---|---|---|
| `nanobot-extras-v0.4.2.tar.gz` | 6.0 MB | `25df576b3277881532dcd632c308d31b3149e3d8d1c5b6639d18712b5afd4a8d` |

构建自 `7f299c6b5`，包内 `BUILD-INFO.txt` 记录 source_commit。资产由 `packaging/extras/stage-assets.sh` 从本机源重建（6 个 skill、3 个 CLI App、1 个 MCP），不入库。

2026-12-08 06:47 UTC 重打（exec PATH 下的 Node.js 查找修复）：`cli-anything-asset-historical-data` 0.1.2 从 `NODE_BIN`/`NANOBOT_NODE_BIN`、PATH、系统/Homebrew 常见目录、`/usr/local/node-*`、nvm 和 Volta 解析 Node，不再依赖 agent exec 沙箱不会继承的网关 PATH；extras 安装器会用 agent 的最小 PATH 跑 JS bridge echo 检查，Node 不可用时直接中止并提示 `NODE_BIN`。已在 192.168.12.58 验证：安装退出码 0，版本 0.1.2，最小 PATH 的 `js-test echo` 返回 ok，mock query-history 返回 60 条记录。CLI 修复为 `asset-historical-data@f2db885`，安装器修复为 `7f299c6b5`；本包同时包含此前的 org-code 与 query-history stderr 修复。

### 已知限制

- macOS arm64 主包已提供 v0.4.2，安装向导支持 main + extras（TTS/ASR 仅 Linux x64 + MetaX）；无 macOS x64 构建。
- TTS 离线包分两条线：NVIDIA CUDA 版（`packaging/tts/RELEASES.md` v0.3.5 Linux x64，未重打）与 Metax/MACA 版（v0.4.2，`nanobot-tts-linux-x64-metax-v0.4.2.tar.gz`，已在 Kylin V11 + MetaX N260 验证）；STT（whisper.cpp，CPU）可在同一主机与 TTS 并存。语音交付目录见 `packaging/build/voice-delivery-v0.4.2/`（TTS-Metax + STT）。
- 三项 manylinux2014 cap 会让 `pip check` 报版本不满足；运行时 API 已验证兼容，属既定取舍。

## v0.3.5（2026-09-16，fork main ＋ 离线打包）

源码版本：`690bd530`（`build: reject dirty worktree in build.sh; record source commit in releases`），构建自该提交的干净工作区。

> **哈希是「单次构建产物」的标识，不是「某 commit」的标识。** 同一 commit 重打磨
> 会产生不同 SHA-256（体积也会略有差异），因为应用 wheel 内嵌构建时间戳。下表只
> 标识某个具体产物；每次重打都必须重新验证并更新记录。

| 平台 | 安装包 | 大小 | SHA-256 |
|---|---|---|---|
| macOS arm64 | `nanobot-offline-macos-arm64-v0.3.5.tar.gz` | 86 MB | `05949ba9880118a70fbd6d9d4c4517eba0439240614247d4af6a2ca71a79a013` |
| Linux x64（glibc 2.17+） | `nanobot-offline-linux-x64-v0.3.5.tar.gz` | 194 MB | `51bc62c0ff84bb8bac8c3c9a04db3b0e7ead526ae3cfd0561fd3e8fc894f1127` |

安装包位于 `packaging/build/<平台>/`（git-ignored 构建产物，不入库）。

### Extras 包（内部 CLI / skill / MCP）

与主包**同版本配套**；**跨平台**（内容全为纯 Python/markdown，无平台二进制）。

| 安装包 | 大小 | SHA-256 |
|---|---|---|
| `nanobot-extras-v0.3.5.tar.gz` | 198 KB | `84cdae62b8d21cf6353333679afe184e85c279600d2ca49f51b6930270807ef0` |

构建自源码版本 `690bd530`，包内自带 `BUILD-INFO.txt`。产物位于
`packaging/build/extras/`（git-ignored）。**资产不入库**（含内网 IP/GUID 与 MCP 凭据，
且本仓库有 GitHub 远端）——用 `packaging/extras/stage-assets.sh` 重建资产，
再跑 `packaging/build-extras.sh` 组包。

安装：`bash install-extras.sh <nanobot前缀> <workspace>`（离线）。
内容：3 个 CLI App（`dct-north-cli`、`cli-anything-asset-historical-data`、`chart`）、
6 个 skill、`fastgpt-knowledge` MCP server。

### 包内容（每个平台包）

- 独立 Python 3.12（macOS 用 uv 管理版；Linux 用 python-build-standalone `20260901`）＋ `install.sh`（两步 `--no-index` 安装）
- 锁定版 wheelhouse（89 个 pin；Linux 侧 pillow 12.2.0／rapidfuzz 3.13.0／tiktoken 0.11.0 降级适配 manylinux2014，见 `packaging/locks/`）
- 预构建 WebUI 前端（随包的 `nanobot/web/dist`，与当前源码一致）
- 对应平台的 TUI 原生二进制（预置，避免运行时去 GitHub 下载）
- `requirements.txt`（install.sh 使用的平台锁拷贝）

### 验证结果（2026-09-17）

- macOS：全新解压＋干净 HOME 安装 → `nanobot v0.3.5`，模块正常；网关冒烟（bootstrap → 建会话 → 发消息 → mutation 删除 → health）通过。
- Linux：`ubuntu:22.04` amd64 容器、`--network none` 断网 → 安装成功；同样冒烟全链路通过（`deleted:true`，`health ok/running`）。
- 导入横扫：324 个模块通过；7 个失败均为已知可选 extra（aiohttp/api、matrix、slack、telegram、Windows 专属），符合预期。
- **Extras 包**（同 commit）：macOS 干净 HOME ＋ Linux `--network none` 容器——安装退出码 0、重跑幂等；`run_cli_app` 成功调起三个 CLI（`dct-north-cli`、`cli-anything-asset-historical-data`、`chart`）；6 个 skill 加载无重复、无 `dct-north-cli` 残留；MCP server 能启动并列出 3 个 tools（网关日志 "connected, 3 capabilities registered"）；`installed.json` 无开发机路径，MCP `command` 指向自带 Python。两次运行也重跑了主包冒烟。
- 验证 extras 时发现并修复：无注册表缓存且无网的机器上，`run_cli_app` 在到达本地回退前崩溃（上游对必需目录源重新抛出）。已在 `get_app()` 修复 —— `# FORK-HOOK: fork-cli-apps-offline-catalog`。

### 已知限制

- 不预装第三方 CLI App；内部 CLI/skill/MCP 走独立的 `nanobot-extras-*` 包（见 offline-extras spec）。
- 暂无 macOS x64／Windows／Linux arm64 构建。
- Linux 锁与 macOS 有 3 处版本差异（见上），运行时 API 已验证兼容。
- macOS 打的 tar 包在 Linux 解压时会有 `LIBARCHIVE.xattr` 告警，无害，可忽略。

### 安装方法

```bash
tar -xzf nanobot-offline-<平台>-v0.3.5.tar.gz
bash nanobot-offline/install.sh ~/nanobot-offline   # 无需网络
export PATH="$HOME/nanobot-offline/bin:$PATH"
nanobot gateway   # 或 nanobot --help
```
