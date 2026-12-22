# 安装向导交互稿（TUI）

> 说明：本文示例主机 IP 统一用 `10.0.0.10`，平台地址示例用 `10.0.0.20`（均为占位，请替换为实际环境地址）。

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 状态 | 已实现（框架、环境检测、路径/端口/选项、执行引擎、报告、局域网选项）；Linux 与 macOS 桩测试通过，Kylin / macOS 实机演练通过 |
| 入口 | `install-stack.sh`（随语音交付目录提供） |
| 覆盖范围 | 主包安装、extras、TTS、ASR、PM2 常驻、结果报告 |
| 目标平台 | Linux x86_64 glibc 发行版（完整栈）；macOS arm64/x86_64（主程序 + extras） |
| 依赖 | `bash`；`whiptail` 存在时用图形框，否则纯文本问答 |

## 1. 设计原则

1. 向导只编排现有脚本（`install.sh`、`install-interactive.sh`、`install-voice.sh`、`start-asr.sh`），不复制安装逻辑。
2. 每一步先检测，已就绪则跳过；失败只重跑失败项。
3. 不执行破坏性操作：不 `pm2 delete all`、不覆盖已有配置（改配置前备份）、不碰其他 PM2 应用。
4. 全程离线，不安装系统包，只提示。
5. 所有选择最后汇总确认；默认值来自环境探测。
6. 结束时生成 `install-report-<时间>.md`，包含地址、扩展配置值、转写配置片段、失败项。

## 2. 入口

```bash
install-stack.sh                 # 交互 TUI
install-stack.sh --yes [参数]    # 非交互（AI/自动化）
install-stack.sh --check         # 只做环境检测并退出
install-stack.sh --version
```

非交互参数：

| 参数 | 取值 | 说明 |
|---|---|---|
| `--components` | `main,extras,tts,asr` 逗号分隔 | 缺省 `main` |
| `--pm2` | 无值 | 网关/TTS 走 PM2（`install-voice.sh`） |
| `--prefix` / `--data-dir` | 路径 | 主包安装目录与数据目录 |
| `--gw-port` / `--ws-port` | 数字 | 默认 18790 / 8765 |
| `--tts-host` | `127.0.0.1` 或 `0.0.0.0` | TTS 绑定地址 |
| `--asr-gpu` / `--asr-port` | 数字 | 默认 1 / 9100 |
| `--lan` | `on` / `off` | 开放/还原局域网网关访问（默认保持现状；开放后无鉴权，仅限可信内网） |
| `--platform-url` | URL | 动环平台地址（写入扩展配置与报告） |
| `--resident` | `pm2` / `manual` | 常驻方式 |
| `--tts-dir` / `--asr-dir` / `--asr-model-dir` | 路径 | 覆盖默认安装目录 |
| `--model-api-base` | URL | 模型服务 API Base（如 `http://10.0.0.10:8000/v1`） |
| `--model-id` | 模型名 | 默认模型名称（与模型服务一致） |
| `--yes` | 无值 | 全部使用默认/给定值，不再询问 |

模型服务的 API Key 只经环境变量 `NANOBOT_MODEL_API_KEY` 传入（不写进 argv、不进日志）；未提供时按已有配置默认值或未配置继续。

退出码：`0` 全部成功；`1` 至少一项失败；`2` 参数错误。

## 3. 屏幕设计

### 屏幕 0：欢迎

```text
┌──────────────────────────────────────────────────┐
│  耘智管家语音栈安装向导                            │
│                                                  │
│  本向导将协助安装：主程序、TTS、ASR                │
│  不会影响主机上已有的其他 PM2 应用。                │
│                                                  │
│  文档顺序：总览 → 安装 → 配置                      │
│                        [ 开始 ]  [ 退出 ]         │
└──────────────────────────────────────────────────┘
```

### 屏幕 1：环境检测（只读）

逐项显示，✘ 不立即退出，而是在底部给出「继续 / 返回」：

| 检查项 | 命令 | 判定 |
|---|---|---|
| 操作系统 | Linux：`/etc/os-release`；macOS：`sw_vers`；其他 Unix：`uname -srm` | 显示名称与版本（如 `macOS 27.0`） |
| 架构 | `uname -m` | main/extras：Linux x86_64 或 macOS arm64/x86_64；TTS/ASR：仅 Linux x86_64 |
| C 库 | Linux：`ldd --version`；macOS：Apple libc | Linux glibc ≥2.17 可装主包/extras，≥2.28 才可 TTS/ASR；macOS 显示 `Apple libc（macOS，不适用 glibc）`，不按 glibc 拦截 |
| 显卡 | macOS：`system_profiler SPDisplaysDataType` → `sysctl -n machdep.cpu.brand_string`；Linux：`mx-smi -L` → `nvidia-smi` → `lspci` | 显示真实型号（如 `Apple M4`、`MetaX N260 × 2 张`）；Linux 有卡时显示 GPU 显存行，否则 `未检测到显卡（仅可安装主程序）` |
| GPU1 余量 | `mx-smi --show-memory` | ≥20 GB 通过 |
| 磁盘 | `df -h /` 与目标目录 | 主包 2 GB；TTS 15 GB；ASR 3 GB |
| 内存 | Linux：`free -g`；macOS：`sysctl -n hw.memsize` | <32 GB 时警告 |
| 端口 | Linux：`ss -ltn`；macOS：`lsof -nP -iTCP:<port> -sTCP:LISTEN`（回退 `netstat -an -p tcp`） | 18790/8765/8081/9100 空闲 |
| pm2 / docker | `command -v` | 选了 PM2 需 pm2；选了 ASR 需 docker |
| whiptail | `command -v` | 缺失则提示将用纯文本模式 |

底部：`[ 继续 ] [ 重新检测 ] [ 退出 ]`

### 屏幕 2：组件选择（多选）

```text
请选择要安装的内容（空格勾选，方向键移动）：
  [x] 耘智管家主程序
  [ ] extras（内部 skill / CLI / MCP）
  [x] TTS 语音合成
  [x] ASR 语音识别
  [ ] TTS 开放局域网（TTS_HOST=0.0.0.0）
```

规则：组件均可选（主程序与 TTS/ASR 可分机部署）；Linux 上选了 TTS/ASR 但 glibc <2.28、无 MetaX 显卡/驱动（mx-smi）或缺 docker 时置灰并说明原因；macOS 上 main/extras 可选，TTS/ASR 置灰并说明需 Linux + MetaX 显卡/驱动。

### 屏幕 3：路径与端口

| 输入 | 默认 | 校验 |
|---|---|---|
| 安装目录 | `~/dct-ai` | 可写；若已存在则提示「升级/复用」 |
| 数据目录 | `~/dct-ai/data`（存在）或 `~/.nanobot` | 已有 `config.json` 时提示复用 |
| 网关端口 | 18790 | 1–65535，空闲 |
| WS 端口 | 8765 | 1–65535，空闲且不同于网关 |

输入框下方实时显示展开后的绝对路径。

### 屏幕 4：语音选项（仅在选中 TTS/ASR 时出现）

| 输入 | 默认 | 说明 |
|---|---|---|
| TTS 目录 | `/opt/nanobot-tts-linux-x64-metax-v0.4.2` | 必须已有 `ecosystem.tts.config.js` |
| ASR 目录 | `/opt/nanobot-asr-linux-x64-metax-v0.4.2` | 必须已有 `start-asr.sh` |
| ASR 模型目录 | `/data/models/Qwen3-ASR-0.6B` | 必须含 `config.json` 与 `*.safetensors` |
| ASR GPU / 端口 | 1 / 9100 | 端口空闲 |
| 常驻方式 | PM2（推荐共享主机）或手工 | PM2 需 pm2 与 root/sudo |
| TTS 端口 | `8081` | 被其他程序占用时可改 |
| TTS 绑定地址 | `127.0.0.1` | 需要局域网时选 `0.0.0.0` |
| 局域网网关访问 | 保持现状 | 「开放」会允许非回环 peer 取 bootstrap（无鉴权，需防火墙白名单）；「关闭并还原」恢复仅本机 |

厂商镜像与模型不在向导内下载；缺失时提示准备方式并允许返回。

### 屏幕 4.5：模型配置（仅选中主程序时出现，语音屏之后）

| 输入 | 默认 | 说明 |
|---|---|---|
| 模型服务 URL | 已有配置的 `apiBase`（无则空） | OpenAI 兼容 API Base，如 `http://10.0.0.10:8000/v1`；留空表示暂不配置 |
| API Key（可选） | 空 | 密码输入不回显；留空保留已有 key；只经 `NANOBOT_MODEL_API_KEY` 传给子进程 |
| 获取模型列表 | 自动尝试 | 调共享模块拉取 `GET <apiBase>/models`，菜单列出模型；已有默认模型排首并标注，否则首个默认选中 |
| 手动输入模型名 | 空 | 拉取失败或空列表时可选；非必填 |
| 暂不配置 | — | 不写模型配置，安装照常继续 |

- 进入该屏时先检测已有配置：目标数据目录 `config.json` 优先、其次 `~/.nanobot/config.json`，提示来源与已填 URL/模型。
- 拉取失败、空列表、连接失败、超时、401/403、非 2xx、非 JSON 显示中文错误，并提供「重试 / 手动输入模型名 / 暂不配置」。
- 无 `python3` 时提示并跳过模型配置，不阻塞安装；`--yes`/无 TTY 下按 `--model-api-base`/`--model-id`/`NANOBOT_MODEL_API_KEY` → 已有配置默认 → 未配置的顺序处理，不读 TTY。
- 选定后由安装 `model` 步骤合并写入目标 `config.json`（`providers`、`modelPresets`、`agents.defaults`），写前备份、内容相同不写。

### 屏幕 5：摘要确认

```text
将执行以下操作：

  1. 安装主程序        → ~/dct-ai（端口 18790 / 8765）
  2. 配置模型          → qwen3-32b（provider: custom-10-0-0-10；http://10.0.0.10:8000/v1）
  3. 安装 TTS          → /opt/nanobot-tts-...（GPU1，8081）
  4. 安装 ASR          → 容器 qwen3-asr（GPU1，9100）
  5. PM2 常驻          → nanobot-gateway、nanobot-tts
  6. 不安装 extras
  7. 保持网关仅本机访问（未选择「局域网开放」）

  影响范围：仅新增/更新上述应用；不修改其他 PM2 应用与 dump.pm2。

                        [ 开始安装 ]  [ 返回修改 ]  [ 退出 ]
```

### 屏幕 6：执行进度

逐项执行，实时显示状态与耗时；`whiptail --gauge` 显示总进度，日志完整写入文件：

```text
[✔] 环境检测
[✔] 安装主程序（35s）
[✔] 初始化配置
[✔] 启动网关（8s）
[✔] 安装 TTS（50s）
[✔] PM2 接管网关与 TTS
[✘] 安装 ASR（失败，见日志）
日志：/tmp/install-stack-20261216-153000.log
```

失败时询问：`[ 重试该项 ] [ 跳过继续 ] [ 查看日志 ] [ 中止 ]`

### 屏幕 7：结果与后续

```text
安装完成（1 项失败）

服务地址：
  网关/WebUI   http://10.0.0.10:8765
  网关健康     http://10.0.0.10:18790/health
  TTS          http://10.0.0.10:8081
  ASR          http://127.0.0.1:9100/v1/audio/transcriptions

模型配置：
  provider     custom-10-0-0-10
  model        qwen3-32b
  apiBase      http://10.0.0.10:8000/v1
  （未配置模型时显示「未配置模型」）

浏览器扩展选项：
  平台地址     http://10.0.0.20
  网关地址     10.0.0.10:8765
  TTS 地址     http://10.0.0.10:8081
  客户端标识   dct-extension

网关转写配置（config.json）：
  transcription.model = Qwen3-ASR-0.6B
  providers.siliconflow.apiBase = http://localhost:9100/v1

报告：/tmp/install-report-20261216-153000.md
```

## 4. 状态、幂等与日志

- 每一步实现为「检测函数 + 执行函数」：检测已就绪则显示「已安装，跳过」。
- 配置文件修改前备份为 `config.json.bak-<时间戳>`，修改后用 JSON 校验。
- 日志：`/tmp/install-stack-<时间戳>.log`；报告：`/tmp/install-report-<时间戳>.md`（可 `--report-dir` 指定目录）。
- 可重复执行；不删除任何用户数据。

## 5. 错误处理

| 情况 | 向导行为 |
|---|---|
| 环境不满足（glibc/GPU/端口） | 明确说明哪项不满足、影响哪个组件；允许只装可行组件 |
| 缺少安装包 | 列出缺少的文件及所在交付目录 |
| 缺少镜像/模型 | 给出准备命令或文档链接，不允许跳过依赖它的组件 |
| 安装脚本失败 | 保留日志、询问重试/跳过/中止；跳过时在报告中标记 |
| 端口被其他程序占用 | 显示进程信息，允许改端口或退出 |
| 非 root 且无 sudo | 可完成解压与检测，PM2/systemd 步骤降级为「打印待执行命令」 |

## 5.1 卸载模式（`uninstall-stack.sh`）

`uninstall-stack.sh` 是 `install-stack.sh --uninstall` 的薄入口，默认删除全部已安装的本栈组件，允许在清单里取消勾选以保留：

| 参数 | 说明 |
|---|---|
| 无参数 | 交互：组件清单（默认全选）→ 是否删除程序文件 → 是否删除数据 → 确认 |
| `--yes` | 非交互，删除全部已安装组件，保留程序与数据 |
| `--keep gateway,tts,...` | 保留指定组件 |
| `--purge` | 同时删除程序文件 |
| `--purge-data` | 同时删除数据目录（不可恢复） |

安全规则与安装一致：只操作本栈的 PM2 应用（按脚本路径校验）、systemd 单元和 ASR 容器；不执行全局 PM2 命令；同名外部应用直接拒绝并保留。

## 6. 明确不做

- 不下载模型、镜像或系统包。
- 不配置浏览器扩展（只在报告中给出需要填写的值）。
- 不修改 GPU0 上的服务。
- 不执行 `pm2 save/resurrect/kill/delete all/update/startup`。
- 不删除现有安装或用户数据。

## 7. 实现拆分（确认后）

| 步骤 | 内容 | 预估 |
|---|---|---|
| 1 | 框架：终端尺寸、whiptail 封装与纯文本降级、日志 | 0.5 人日 |
| 2 | 环境检测与组件选择 | 0.5 人日 |
| 3 | 路径/端口/语音选项与摘要 | 0.5 人日 |
| 4 | 执行引擎：调用现有脚本、进度、失败重试 | 1 人日 |
| 5 | 报告生成与非交互模式 | 0.5 人日 |
| 6 | 在 Kylin 主机演练（新实例端口）+ 文档 | 1 人日 |
| 合计 | | 约 4 人日 |
