# WebUI 安装向导交互稿

> 说明：本文示例主机 IP 统一用 `10.0.0.10`，平台地址示例用 `10.0.0.20`（均为占位，请替换为实际环境地址）。

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 状态 | 已实现（2026-12-20；六屏分步表单，含卸载六屏；驱动协议 v1） |
| 入口 | `start-installer-webui.sh`（随统一交付目录提供） |
| 服务 | 目标机上的轻量 Web 服务，默认 `0.0.0.0:8090` |
| 覆盖范围 | 与 TUI 完全一致：环境检测、组件选择、路径/端口/语音选项、摘要确认、执行、报告；含卸载模式 |
| 后端 | 复用 `install-stack.sh` 的 NDJSON 驱动协议（`--driver --action detect/validate/install/uninstall`；协议实现为同级 `install-stack-driver.sh`），不复制安装逻辑 |
| 前端 | 原生 HTML/CSS/JS，资源全部内置，完全离线 |
| 原型 | 安装为六屏分步表单（步骤条 + 表单 + 右侧摘要）；卸载对应六屏清单/选项/确认/执行/结果；时间线稿仅作设计参考 |
| 鉴权 | 启动时生成一次性 token，换取会话后失效；服务退出即作废 |

## 1. 设计原则

1. TUI 与 WebUI 是同一后端的两个前端，行为、校验、安全规则一致。
2. Web 服务只在本次安装期间运行，默认安装结束、用户退出或空闲超时后自动停止。
3. 默认绑定 `0.0.0.0`（仅内网使用），但必须携带有效 token 才能访问。
4. 不执行破坏性操作：不碰其他 PM2 应用、不改 `dump.pm2`、不删用户数据（卸载时按 TUI 同样的显式选项）。
5. 所有默认值来自环境探测；每一步先检测，已就绪则报 `already_ready`（页面显示「已就绪跳过」），与失败后跳过的 `skipped` 分开显示。
6. 页面刷新不丢状态：进度与配置保存在服务端会话中。

## 2. 启动与鉴权

```bash
cd nanobot-delivery-v0.4.2
./start-installer-webui.sh                 # 默认 0.0.0.0:8090
./start-installer-webui.sh --port 8090 --bind 0.0.0.0
./start-installer-webui.sh --port 8091 --bind 0.0.0.0   # 与其他实例隔离时使用独立端口
./start-installer-webui.sh --keep-alive     # 安装结束后不自动退出
```

启动后终端输出（绑定 `0.0.0.0` 时带局域网警告）：

```text
安装向导 WebUI 已启动
  访问地址: http://10.0.0.10:8090/?token=7f3c9a...
  提示: 链接中的 token 只能使用一次，请用打开它的同一个浏览器继续操作；Ctrl+C 停止服务。
  警告: 已绑定 0.0.0.0，局域网内任何主机都能访问；仅限可信内网，切勿暴露到公网。
  日志: /tmp/installer-webui-XXXXXX/server.log
```

鉴权流程：

1. 用户从终端拿到带 token 的 URL，在自己的电脑上打开。
2. token 正确 → 服务设置 `HttpOnly` 会话 cookie，重定向到不带 token 的首页；该 token 随即失效。
3. token 错误或已失效 → 显示「链接无效或已过期，请在服务器终端查看最新地址」。
4. 服务退出后所有会话失效。

说明：安装服务以 root 权限执行，token 是唯一防线；不提供用户名/密码，也不做 HTTPS（仅可信内网）。

## 3. 首页与导航

顶部固定显示：

```text
耘智管家语音栈安装向导       主机：10.0.0.10   模式：[安装] [卸载]
```

- 安装与卸载为两个入口；切换会重置未提交的表单（有确认框）。
- 右下角常驻「退出服务」按钮（退出后服务停止，页面显示已关闭）。
- 步骤条：`检测 → 选择 → 参数 → 确认 → 执行 → 结果`。

## 4. 安装模式页面

### 4.1 环境检测

- 表格逐项显示：操作系统、架构、C 库（Linux glibc / macOS Apple libc）、显卡（真实型号）、GPU 余量、内存、磁盘、端口、pm2/docker/whiptail。
- 每项状态：`✔ 通过` / `⚠ 警告` / `✘ 不可用`，附一行原因。
- Linux x64 且满足 TTS/ASR 硬件/glibc/驱动/docker 条件时，额外显示两条 `⚠ 警告` 检测项：`TTS 语音包`、`ASR 语音包`，说明「需先将交付包 `voice/` 下对应 tar.gz 解压到 `/opt/`；仅测 main+extras 时可不勾选」。这只是前置提示，不把 `tts`/`asr` 组件标为不可安装。
- 底部按钮：`[重新检测] [继续]`；有组件不可用时 `继续` 仍可进入选择页，但对应组件会置灰。
- 检测完成时 driver 同时下发 `defaults`（与 `install-stack.sh init_defaults()` 同一份计算结果），服务端存入 `/api/state` 顶层 `defaults` 并在 `/api/detect` 响应返回，参数页据此预填（当前登录用户 `$HOME` 下目录与端口默认值）。

### 4.2 组件选择

- 复选项：主程序、extras、TTS、ASR。
- 不可用组件置灰并显示原因（如 glibc < 2.28、未检测到显卡/驱动（mx-smi）、无 docker、macOS 不支持 TTS/ASR）。
- 可用的 TTS/ASR 组件说明含「需先解压 voice/ 包到 /opt」前置提示。
- 各组件均可选：主程序、TTS、ASR 可分别部署在不同主机（如 AI 主机只装 TTS/ASR，应用服务器只装主程序）；macOS 主机上 main/extras 可选，TTS/ASR 由 driver 检测结果置灰。
- 每个组件右侧显示简短说明与预计磁盘占用。
- 底部：`[上一步] [下一步]`。

### 4.3 路径与端口

| 输入 | 默认 | 即时校验 |
|---|---|---|
| 安装目录 | `~/dct-ai`（当前登录用户 HOME 展开后的绝对路径，预填显示） | 可写、路径合法；已存在时提示「将复用/升级」；带「选择…」按钮 |
| 数据目录 | `~/dct-ai/data`（若 `~/.nanobot/config.json` 存在则 `~/.nanobot`，预填显示） | 已有 `config.json` 时提示复用；带「选择…」按钮 |
| 网关端口 | 18790（输入框预填，不再空白） | 1–65535、空闲（被现有网关占用时提示「将接管」） |
| WS 端口 | 8765（输入框预填） | 同上，且不同于网关端口 |

- 默认值来自 driver `detect` 的 `defaults` 事件（= `init_defaults()` 同源：`PREFIX=$HOME/dct-ai`、`DATA_DIR` 按配置存在性取 `$PREFIX/data` 或 `$HOME/.nanobot`，端口 18790/8765/8081/9100、ASR GPU 1、`tts_host=127.0.0.1`、`resident_mode` 等），服务端 `/api/state` 与 `/api/detect` 均暴露，前端 `initialView` 预填到输入框；用户修改值优先，清空字段时提交省略该字段由 driver 默认值生效，摘要/确认按实际生效值显示。
- 路径字段（`prefix`、`data_dir`、`tts_dir`、`asr_dir`、`asr_model_dir`，按所选组件显示）带「选择…」按钮：弹出目录选择对话框，从 `$HOME` 开始列出子目录，可「上一级」「主目录」、点目录进入、`[选择此目录]` 回填输入框并触发既有校验；支持键盘操作（Enter/Esc）与移动端滚动。
- 目录 API：`GET /api/dirs?path=<绝对路径>`（省略 `path` 返回 `$HOME`），需会话 cookie 并校验 Host/Origin/Sec-Fetch-Site；只返回 `path,parent,home,dirs`（目录名/路径）与 `truncated`，不读取文件内容；拒绝相对路径、含 `..`、不存在/非目录/无权限目录（返回 400 可读中文错误，不崩）；日志只记录 `/api/dirs`，不记录 query 路径或 token；不提供新建目录（保持只读）。
- 输入框失焦即校验，错误显示在字段下方，`下一步` 在错误未修正前禁用。
- 路径显示展开后的绝对路径。

**模型配置卡（仅选中主程序时出现，主程序卡之后、语音卡之前）**

| 控件 | 说明 |
|---|---|
| 模型服务 URL | OpenAI 兼容 API Base，示例 `http://10.0.0.10:8000/v1`；去尾斜杠、末尾误带 `/models` 会被自动规范化（不会拼出 `/models/models`） |
| 获取模型列表 | 调共享模块 `GET <apiBase>/models`；加载中按钮禁用并显示「获取中…」，成功后列出模型并默认选中已有默认模型（不在列表则首个），可改选 |
| API Key（可选） | 密码框不回显；已有 key 时提示「已配置，留空保留」；留空不写入、也不覆盖已有 key |
| 默认模型 | 拉取成功为下拉选择；失败或空列表改为手填输入，非必填 |

- 进入参数页调用 `POST /api/model-config/detect`：目标数据目录 `config.json` 优先、其次 `~/.nanobot/config.json`；检测到已有配置时预填 URL、拉取列表并默认选中已有模型，状态行显示自动填充来源。切换数据目录且用户未手改模型字段时按新目录重新检测回填；已手改则保留用户输入。
- 拉取失败、空列表、连接失败、超时、401/403、非 2xx、非 JSON 等显示中文可读错误；此时可手填模型名，或留空表示「暂不配置」，`下一步` 不被阻塞。
- 摘要、侧栏、确认与结果按所选 provider/model 或「未配置模型」展示；安装由 `model` 步骤把选择合并写入目标 `config.json`（`providers`、`modelPresets`、`agents.defaults`），写前备份、内容相同不写。API Key 只经服务端环境变量传给目标进程，不进入页面快照、日志、报告或 argv。
- 页面只经 `POST /api/model-config/fetch` 与 `POST /api/model-config/detect` 调服务端；服务端与安装脚本复用交付根 `webui/model_config.py`（仅 Python 3 标准库），检测、拉取与合并写入只此一份实现。

### 4.4 语音选项

仅在选中 TTS/ASR 时出现：

| 输入 | 默认 | 说明 |
|---|---|---|
| TTS 目录 | `/opt/nanobot-tts-linux-x64-metax-v0.4.2` | 校验 `ecosystem.tts.config.js` |
| TTS 端口 | `8081` | 1–65535；被占用且不属于本栈时阻止 |
| TTS 绑定 | `127.0.0.1` | 单选：仅本机 / 局域网（0.0.0.0） |
| ASR 目录 | `/opt/nanobot-asr-linux-x64-metax-v0.4.2` | 校验 `start-asr.sh` |
| ASR 模型目录 | `/data/models/Qwen3-ASR-0.6B` | 校验 `config.json` 与 `*.safetensors` |
| ASR GPU / 端口 | 1 / 9100 | GPU 编号与端口可用性 |
| 常驻方式 | PM2 | 单选：PM2 / 手工；无 pm2 时只能手工 |
| 局域网网关访问 | 保持现状 | 单选：保持现状 / 开放 / 关闭并还原 |

- TTS/ASR 的目录、端口、GPU、绑定地址和常驻方式同样由 `defaults` 预填，可按组件修改；目录字段带「选择…」目录选择。
- **测 TTS/ASR 前需先在目标机解压 voice 包到 `/opt/`**（参数页默认目录即解压后的目录）：

  ```bash
  cd nanobot-delivery-v0.4.2/voice
  tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/
  tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/
  ```

  未解压时参数页校验失败并提示解压命令：TTS `目录缺少 ecosystem.tts.config.js：<dir>（请先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）`；ASR `目录缺少 start-asr.sh：<dir>（请先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/）`。ASR 模型目录 `/data/models/Qwen3-ASR-0.6B` 与厂商 vLLM 镜像仍需另行预置；**仅测 main+extras 时不要勾选 TTS/ASR**。
- 缺少厂商镜像或模型时显示提示卡片与准备方式，`下一步` 保持禁用，直到修正或返回取消 ASR。

### 4.5 摘要确认

- 分组列出将执行的步骤、目标路径、端口、常驻方式和影响范围。
- 「模型配置」分组显示将写入的 provider / model 与 URL；未配置模型时显示「未配置模型」，仍可开始安装；选定模型时步骤计划含 `model` 步（在 `config` 之后、`gateway` 之前）。
- 醒目提示：`仅新增/更新上述应用；不修改其他 PM2 应用与 dump.pm2。`
- 按钮：`[开始安装] [返回修改] [取消]`。

### 4.6 执行进度

- 步骤列表，每项状态：`等待（pending） / 执行中（running） / ✔ 成功（done） / 已就绪跳过（already_ready） / 失败后跳过（skipped） / ✘ 失败（failed） / 已中止（aborted）`，显示耗时。
- `already_ready` 表示检测已就绪、未执行；`skipped` 表示某步失败后由用户选择跳过继续，两者在结果页分开显示。
- 实时日志面板（默认自动滚动，可暂停）。
- 失败时弹出操作条：`[重试该项] [跳过继续] [查看日志] [中止]`，与 TUI 相同；分别向驱动 stdin 发送 `{"cmd":"retry|skip|abort"}`。
- 页面刷新后从服务端恢复进度。
- 同一时间只允许一个安装任务，重复打开页面显示「已有任务在执行」。

### 4.7 结果

- 成功/失败汇总与退出码；「已就绪跳过」与「失败后跳过」分开显示。
- 服务地址列表（网关、TTS、ASR）。
- 所选模型：显示 provider 与 model（及 API Base）；未配置模型时明确标注「未配置模型」。
- 浏览器扩展需填写的三项扩展配置值（网关地址、TTS 地址、客户端标识），每项带复制按钮；平台地址由扩展自身选项页填写，安装器不展示。
- 网关转写配置 JSON 片段，带复制按钮。
- `[下载报告]`（Markdown）、`[查看完整日志]`、`[退出服务]`。
- 无操作 15 分钟后服务自动停止（`--keep-alive` 可关闭）。

## 5. 卸载模式页面

与安装模式共用检测与摘要组件：

1. **组件清单**：只列出检测到的本栈组件，默认全选；取消勾选表示保留；未安装的组件报 `already_ready` 且不执行。
2. **选项**：
   - 删除程序文件（默认否）
   - 删除数据目录（默认否，需勾选「我确认删除（不可恢复）」并显示路径后才能前进）
3. **摘要确认**：列出将删除的 PM2 应用、systemd 单元、容器、目录；注明「不会改动其他 PM2 应用」。
4. **执行进度**：同 4.6（复用同一任务锁、事件、日志与刷新恢复）。
5. **结果**：已删除项、保留项、失败项与日志。

同名但不属于本栈的 PM2 应用会显示「已拒绝并保留」，并计入失败项。

## 6. 错误与边界状态

| 情况 | 页面行为 |
|---|---|
| token 无效/过期 | 错误页，提示到服务器终端查看地址 |
| 已有任务在执行 | 只读进度页 |
| 服务已退出 | 「安装向导已关闭」页 |
| 后端脚本失败 | 进度页显示失败项与日志尾部，提供重试/跳过/中止 |
| 页面刷新/断线重连 | 通过会话恢复当前步骤与日志 |
| 参数缺失 | 对应步骤显示错误，不允许前进 |
| 目录选择失败/无权限 | 对话框内显示可读中文错误（如「无法读取目录：权限不足」），页面不崩；可返回上一级、主目录或手输路径 |

## 7. 与 TUI 的对应关系

| TUI 屏幕 | WebUI 页面 |
|---|---|
| 屏幕 0 欢迎 | 首页（模式选择） |
| 屏幕 1 环境检测 | 4.1 |
| 屏幕 2 组件选择 | 4.2 |
| 屏幕 3 路径与端口 | 4.3 |
| 屏幕 4 语音选项 | 4.4 |
| 屏幕 4.5 模型配置（仅主程序，语音屏之后） | 4.3 的「模型配置」卡 |
| 屏幕 5 摘要确认 | 4.5 |
| 屏幕 6 执行进度 | 4.6 |
| 屏幕 7 结果与后续 | 4.7 |
| 卸载清单/摘要/执行 | 第 5 节 |

## 8. 明确不做

- 不做 HTTPS、用户体系或多用户并发。
- 不下载模型、镜像或系统包。
- 不自动配置浏览器扩展（只展示配置值）。
- 不修改 GPU0 上的服务。
- 不长期常驻；默认任务结束后退出。

## 9. 实现拆分（确认后）

| 步骤 | 内容 | 预估 |
|---|---|---|
| 1 | 后端：token/会话、静态资源、任务锁、日志轮询 API | 1.5 人日 |
| 2 | 前端：检测/选择/参数/摘要四页 | 1.5 人日 |
| 3 | 前端：执行进度、结果、卸载模式 | 1 人日 |
| 4 | `start-installer-webui.sh`、打包、文档 | 0.5 人日 |
| 5 | 在 Kylin 主机端到端验证（含其他 PM2 应用不受影响） | 1 人日 |
| 合计 | | 约 5.5 人日 |

## 10. 驱动协议（v1，冻结）

WebUI 服务只消费 `install-stack.sh` 的 NDJSON 驱动协议，不解析人类可读日志，也不复制安装规则。

```bash
install-stack.sh --driver --action <detect|validate|install|uninstall> [既有参数]
```

- `--driver` 隐含非交互；协议实现位于同级 `install-stack-driver.sh`，仅在 `--driver` 下由 `install-stack.sh` source。只复制 `install-stack.sh` 运行 `--driver` 会明确报缺驱动文件；非 `--driver` 的 TUI 行为与输出不变。
- stdout 每行一个 JSON：首行 `{"v":1,"type":"hello",...}`，末行 `{"v":1,"type":"end","rc":N}`。
- 事件类型（v1 冻结）：`items`（`id,label,value,state:ok|warn|blocked,reason,component?`）、`components`（可用性与原因）、`field`（`field,ok,reason`）、`defaults`（仅 `detect`：`defaults` 对象，含 `prefix,data_dir,gw_port,ws_port,tts_dir,tts_port,tts_host,asr_dir,asr_model_dir,asr_gpu,asr_port,resident_mode,model_api_base,model_id,model_source`，与 `init_defaults()` 同源；后三项为模型配置，`model_source` 可为空）、`plan`（步骤与影响范围）、`step`（`id,state,duration_ms`）、`log`（`line`）、`result`（`exit_code,report_path,log_path,addresses,extension_values,transcript_json,model`，卸载另含 `kept,failed`）。
- 检测页 TTS/ASR 解压前置提示沿用 v1 `items` 事件（`id=tts|asr`、`label=TTS 语音包|ASR 语音包`、`state=warn`、`reason` 承载说明），不新增事件类型或字段；协议 fixture 同步覆盖。
- 模型配置沿用 v1 只增字段：`defaults` 新增 `model_api_base`、`model_id`、`model_source`；`validate` 接受 `model_api_base`（空或合法 http/https URL）与 `model_id`（空或安全字符串）；`plan`/`step` 可出现 id=`model` 的步骤（仅主程序；未配置模型时不进入或标为跳过，不阻塞后续）；`result.model` 为 `{configured,provider,preset,model,api_base,config_path}`，未配置时 `configured=false`，任何字段都不含 API Key；不新增事件类型、不升协议版本，旧解码器忽略新增字段不报错。
- 步骤状态：`pending / running / done / already_ready / failed / skipped / aborted`。`already_ready` 与 `skipped` 语义不同：前者为检测已就绪、未执行（页面显示「已就绪跳过」），后者为失败后用户选择跳过（页面显示「失败后跳过」）。
- stdin 仅在 `install` / `uninstall` 运行中按行接收命令：`{"cmd":"retry|skip|abort"}`。`retry` 只对当前失败步有效；`skip` 把当前失败步记为 `skipped` 并继续后续步骤；`abort` 终止当前步（先 TERM 后 KILL）并以失败结束。
- `result.extension_values` 恰好包含三项扩展配置值：`gateway`（网关地址）、`tts`（TTS 地址）、`client_id`（客户端标识）；平台地址不进入 WebUI 结果页，由扩展自身选项页填写（Markdown 报告保留现有平台地址行）。
- 卸载动作只接受组件枚举、`--keep <comps>`、`--purge`、`--purge-data`；删除路径只来自检测值/默认值/本次安装会话，客户端不能传路径；`remove_dir` 拒绝 `/`、`$HOME`、空路径与 `/etc /usr /var /opt /root /home /tmp` 本身。
- WebUI HTTP 额外接口：`GET /api/state` 顶层返回 `defaults`；`GET /api/dirs?path=<绝对路径>` 只读列出目录（见 4.3，需会话与 Origin/Host 校验）。
