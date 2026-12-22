# 耘智管家语音栈配置手册

> 说明：本文示例主机 IP 统一用 `10.0.0.10`，平台地址示例用 `10.0.0.20`（均为占位，请替换为实际环境地址）。

## 1. 文档信息

| 项 | 内容 |
|---|---|
| 适用版本 | 主包 v0.4.2、扩展 0.1.0、TTS-Metax v0.4.2、ASR-Metax v0.4.2（CPU STT v0.3.5 已退役） |
| 对应安装文档 | `INSTALL-STACK.zh-CN.md`（人工版）、`INSTALL-STACK.ai.md`（AI 版） |
| 已实测环境 | Kylin V11 (Swan25)，2 × MetaX N260 |
| 更新日期 | 2026-12-16 |

本文只讲**安装完成后的配置**：浏览器扩展选项、模型配置、语音转写接线，以及容易遗漏的网络与常驻配置。安装步骤见上述安装文档。

## 2. 配置总览

| # | 配置项 | 位置 | 何时需要 | 必需 |
|---|---|---|---|---|
| 1 | 扩展选项（平台地址、网关、TTS、客户端标识） | Chrome 扩展选项页 | 使用浏览器扩展时 | 是（用扩展时） |
| 2 | 模型与供应商 | 耘智管家 WebUI → 设置 → 模型 | 首次使用或更换模型 | 是 |
| 3 | 语音转写接线 | `<数据目录>/config.json` | 使用语音输入时 | 是（用语音时） |
| 4 | 网关与 WS 地址 | `config.json` + 防火墙 | 局域网客户端访问时 | 视部署 |
| 5 | 常驻与自启（PM2、docker restart） | 主机 | 生产常驻 | 推荐 |
| 6 | extras / skills / MCP | 主包安装目录与 workspace | 需要内部工具时 | 可选 |
| 7 | 时区、名称、主题、语言、宠物 | `config.json` / 扩展选项 | 个性化 | 可选 |

## 3. 扩展选项配置

### 3.1 界面

![扩展选项页](images/extension-options.png)

打开方式：`chrome://extensions` → 找到「耘智管家」→「详情」→「扩展程序选项」。

### 3.2 字段说明

| 字段 | 含义 | 格式 | 示例 |
|---|---|---|---|
| 动环系统地址 | 扩展注入内容的平台页面地址（可多行，每行一个） | 完整 URL，含 `http://` | `http://10.0.0.20` |
| 耘智管家网关地址 | 耘智管家网关的 WebSocket 地址 | `主机:端口`，**不带协议** | `10.0.0.10:8765` |
| 语音合成地址（TTS） | TTS 服务地址 | 完整 URL | `http://10.0.0.10:8081`（端口与 `TTS_PORT` 一致） |
| 客户端标识 | 扩展在网关侧的 client id | 字母/数字/短横线 | `dct-extension`（默认） |
| 语言 | 扩展界面语言 | 下拉选择 | 跟随系统 |
| 主题 | 扩展主题 | 下拉选择 | 跟随系统 |
| 启用宠物（数字人） | 是否显示桌面宠物 | 勾选 | 按需 |

### 3.3 步骤

1. 逐项填写上表前三项（客户端标识保持默认即可）。
2. 点「测试连接」，确认网关可达（成功会显示连接状态与 token 有效期）。
3. 点「保存」，扩展会自动重新加载配置。
4. 打开平台页面，确认扩展面板能建立会话。

### 3.4 校验规则（保存失败时对照）

- 平台地址必须非空，且每行都是合法 URL，否则提示地址无效。
- 网关地址必须匹配 `主机:端口`，写成 `http://10.0.0.10:8765` 会报格式错误。
- TTS 地址可以留空，但填了就必须是合法 URL（含协议）。
- 主机 IP 变化后，网关地址与 TTS 地址都要同步修改（扩展不会自动跟随）。

## 4. 模型配置（WebUI）

### 4.1 界面位置

WebUI（`http://<主机IP>:8765`）→ 左下角/右上角「设置」→「模型」。

![WebUI 模型设置示意图](images/webui-models.png)

> 上图为示意图，用于说明各字段含义；不同版本的 WebUI 布局与控件名称可能略有差异。

### 4.2 各字段

| # | 字段 | 说明 | 示例 |
|---|---|---|---|
| ① | 供应商 | 选择已有 provider 或新建自定义 provider | `custom-wank-triple-station` |
| ② | API Base | 模型的 OpenAI 兼容地址，通常以 `/v1` 结尾 | `http://localhost:33301/v1` |
| ③ | API Key | 云端服务填真实 key；本地 vLLM 一般留空或填任意值 | 空 |
| ④ | 模型 | 模型名，需与后端 `--served-model-name` 一致 | `Qwen3.6-27B-W8A8` |
| ⑤ | 保存 | 写入配置并生效 | — |

### 4.3 步骤

1. 供应商处新建或选择自定义 provider。
2. 填 API Base（本地 vLLM 示例：`http://localhost:33301/v1`）、API Key、模型名。
3. 保存后回到对话页，发一条测试消息，确认有回复。

### 4.4 配置文件等价写法（高级）

WebUI 保存的其实就是 `<数据目录>/config.json` 中的 `providers` 与 `modelPresets`：

```json
"providers": {
  "custom-wank-triple-station": {
    "displayName": "wank-triple-station",
    "apiBase": "http://localhost:33301/v1",
    "api": { "supportedApis": ["chat_completions"], "preferredApi": "chat_completions" }
  }
},
"modelPresets": {
  "Qwen3.6-27B-W8A8": {
    "model": "Qwen3.6-27B-W8A8",
    "provider": "custom-wank-triple-station",
    "contextWindowTokens": 256000
  }
}
```

手改配置前先备份，改完用 `python3 -m json.tool config.json` 校验并重启网关。

#### 安装器写入的等价写法

安装向导（WebUI 与 TUI 共用）的「模型配置」在安装阶段由 `model` 步骤合并写入同一份 `config.json`，等价于下面的片段（`agents.defaults` 是让网关启动即使用所选模型的关键）：

```json
"providers": {
  "<provider>": {
    "displayName": "<显示名>",
    "apiBase": "http://10.0.0.10:8000/v1",
    "api": { "supportedApis": ["chat_completions"], "preferredApi": "chat_completions" }
  }
},
"modelPresets": {
  "<preset>": { "model": "<model>", "provider": "<provider>" }
},
"agents": {
  "defaults": { "modelPreset": "<preset>", "model": "<model>", "provider": "<provider>" }
}
```

- `apiKey` 只在用户填写非空 API Key 时写入/覆盖；留空保留该 provider 已有 `apiKey`，且永不回显、不进入日志或报告。
- **provider 命名**：同一规范化 `apiBase` 已有 provider 时复用其名字；否则新建 `custom-<host>`（`<host>` 取自 URL 主机名并清洗为安全字符）。与内置 provider 名（如 `openai`）或既有 provider 重名但 `apiBase` 不同时追加确定性后缀（`-2`、`-3`…），不会覆盖内置配置。
- **preset 命名**：默认取模型名；`default` 是保留名不可用，遇到保留名或与已有 preset（不同 model/provider）冲突时追加 `-2`、`-3`…，不改动其他 preset。
- `modelPresets[<preset>]` 条目与 `agents.defaults.modelPreset/model/provider` 引用在同一次原子写入中生效（不会出现引用不存在的 preset）；写前把已有文件备份为同目录 `config.json.bak.<时间戳>`，合并结果与现有内容相同则不写、不产生新备份；`gateway`、`channels.websocket`、`transcription`、`mcp`、extras 及其他 provider/preset 原样保留。
- 已有配置的读取顺序：目标数据目录 `config.json` 优先，其次 `~/.nanobot/config.json`；按 `agents.defaults.modelPreset` → `modelPresets` → `providers.<provider>.apiBase` 解析，缺 preset 时回退 `agents.defaults.model/provider`。

## 5. 语音转写配置

### 5.1 目标链路

```text
扩展录音 → 网关 WS transcribe_audio → transcription provider
  → providers.siliconflow.apiBase（本机 ASR 9100）/audio/transcriptions
```

### 5.2 配置（ASR 推荐）

`<数据目录>/config.json`：

```json
"transcription": {
  "enabled": true,
  "provider": "siliconflow",
  "model": "Qwen3-ASR-0.6B",
  "language": null,
  "maxDurationSec": 120,
  "maxUploadMb": 25
},
"providers": {
  "siliconflow": { "apiKey": "not-needed", "apiBase": "http://localhost:9100/v1" }
}
```

CPU STT（v0.3.5）已退役，不再提供该回退。

要点：

- `apiBase` 填到 `/v1` 即可，耘智管家会自动拼接 `/audio/transcriptions`；直接填完整端点也支持。
- `apiKey` 必须有值（本地服务填占位符 `not-needed`），为空时转写会被跳过。
- `channels.transcriptionProvider` 是已废弃的旧字段，若存在会作为回退；新旧字段不一致时以顶层 `transcription.provider` 为准。

### 5.3 应用与验证

```bash
cp config.json config.json.bak-$(date +%Y%m%d-%H%M%S)
python3 -m json.tool config.json > /dev/null && echo json_ok
bash <prefix>/nbctl.sh restart
<prefix>/python/bin/python3 - <<'PY'
import asyncio
from pathlib import Path
from nanobot.config.loader import load_config
from nanobot.audio.transcription import resolve_transcription_config, transcribe_audio_file
cfg = load_config(Path("<数据目录>/config.json"))
eff = resolve_transcription_config(cfg)
print(eff.provider, eff.api_base, eff.model)
print(asyncio.run(transcribe_audio_file("/tmp/sample.wav", eff)))
PY
```

期望：`api_base` 指向所配服务，输出正确中文文本。

## 6. 网关与网络配置

### 6.1 端口

| 配置 | 默认 | 说明 |
|---|---|---|
| `gateway.host` / `gateway.port` | `0.0.0.0` / `18790` | HTTP 网关：健康检查、管理接口 |
| `channels.websocket.host` / `port` | 主机 IP / `8765` | WS：WebUI、扩展、消息收发 |

`channels.websocket.host` 建议填**主机当前 IP**（客户端通过它连接）；填 `0.0.0.0` 时客户端需自行知道地址。主机 IP 变化后必须同步修改并重启。

### 6.2 局域网访问

```bash
# 查看当前监听
ss -ltnp | grep -E ':(18790|8765)\b'
# 放行（按需，仅对特定网段）
firewall-cmd --permanent --add-port=8765/tcp --add-port=18790/tcp
firewall-cmd --reload
```

语音端口（8081/9100）默认只绑 `127.0.0.1`；仅测试时开放，且建议限定来源网段：

```bash
TTS_HOST=0.0.0.0 pm2 restart nanobot-tts --update-env
firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="10.0.0.0/24" port port="8081" protocol="tcp" accept'
firewall-cmd --reload
```

### 6.2.1 远程扩展访问网关的注意点

官方包的 `/webui/bootstrap` 默认只接受**本机回环**请求。扩展运行在另一台电脑时，取 token 会被拒绝（403 `bootstrap is localhost-only`）。当前 `.26` 部署能远程访问，是因为对已安装的 `nanobot/webui/http_utils.py` 做了本地策略补丁（旁边保留 `.bak` 可还原），并非官方包默认行为。

建议：仅在可信内网、配合防火墙来源白名单时开放；如需正式做法，应在网关前放置带鉴权的反向代理，而不是直接放开 bootstrap。

用安装向导时可用 `install-stack.sh --lan on` 显式开放（会先备份被修改的文件），`--lan off` 还原；不带该参数则保持现状。

### 6.3 代理

内网部署一般不需要代理；如需设置，用 `network.proxy` 或环境变量，并确保 `NO_PROXY` 包含本机与内网地址（语音包已内置 `NO_PROXY=*`）。

### 6.4 IP 变化后的同步清单

1. `config.json` 的 `channels.websocket.host`
2. 扩展选项的「网关地址」与「语音合成地址」
3. 防火墙规则（如按 IP 写了 rich rule）
4. `/etc/hosts` 或 DNS 记录（如有）
5. 重启网关

## 7. 其他常用配置

| 配置 | 位置 | 示例 |
|---|---|---|
| 时区 | `agents.defaults.timezone` | `Asia/Shanghai` |
| 机器人名称/图标 | `agents.defaults.botName` / `botIcon` | `nanobot` / `🐈` |
| 上下文与 token 上限 | `agents.defaults` | `contextWindowTokens`、`maxTokens` |
| 图片支持 | `agents.defaults.supportsImages` | `true` |
| MCP 服务 | `tools.mcpServers` | 见实例的 `fastgpt-knowledge` 示例 |
| Web 搜索 | `tools.web.search.provider` | `duckduckgo` |
| 并发生成 | `tools.maxSessionMessagesPerMinute` | `6` |
| PM2 自启 | 主机 | `pm2 startup` + `pm2 save` |
| ASR 容器自启 | docker | 已内置 `--restart unless-stopped` |
| 扩展语言/主题/宠物 | 扩展选项页 | — |

多实例约束：不同实例不要共享 workspace，也不要复用同一对端口。

## 8. 配置检查清单

- [ ] 扩展三项地址格式正确，点「测试连接」成功
- [ ] WebUI 模型配置保存后能正常对话
- [ ] `curl http://127.0.0.1:18790/health` → `ok`
- [ ] `curl http://127.0.0.1:8765/webui/bootstrap` → 200
- [ ] TTS `/health` → `{"status":"ok"}`，扩展点播有声
- [ ] 转写 `api_base` 指向正确服务，语音输入能得到文字
- [ ] `ss -ltnp` 中端口监听地址符合预期（回环或局域网）
- [ ] 防火墙只放行必要端口
- [ ] 主机重启后网关、TTS、ASR 均自动恢复
- [ ] 主机 IP 变化时已按 6.4 同步

## 9. 常见配置错误

| 现象 | 原因 | 处理 |
|---|---|---|
| 扩展保存提示「网关地址无效」 | 填了 `http://host:port` | 只填 `主机:端口` |
| 扩展保存提示「地址无效」 | 平台地址缺协议或拼写错误 | 使用完整 URL |
| 扩展能开面板但无会话 | 网关地址错误或网关未启动 | 检查 `gatewayHost`、`ss -ltnp` 8765 |
| 模型无回复 | provider/base/key/模型名错误 | 对照 4.2，检查本地 vLLM 是否在跑 |
| 语音输入无文字 | `apiBase` 为空或 `apiKey` 为空 | 按第 5 节补齐 |
| 转写报 404 | `apiBase` 指向了错误路径 | 填到 `/v1`，或完整 `/audio/transcriptions` |
| 转写超时 | ASR 过载或显存不足 | 查 ASR 日志与 `mx-smi`，调低 `ASR_MAX_LEN` 或提高 `ASR_GPU_MEM` |
| TTS 无声音 | `ttsServerUrl` 未指向实际 TTS | 改为 `http://<主机IP>:8081` |
| TTS 报 `Unsupported languages: ['zh']` | 语言参数错误 | 改 `auto` 或 `chinese` |
| `/health` 返回 503 | WS 频道未运行 | 查网关日志，确认 8765 端口 |
| 局域网无法访问 | 服务绑在回环或防火墙未放行 | 设 `*_HOST=0.0.0.0` 并放行端口 |
| IP 变化后全部异常 | 多处仍写旧 IP | 按 6.4 逐项同步 |

## 10. 配置项速查

| 键 | 所在位置 | 示例值 |
|---|---|---|
| `donghuanUrls` | 扩展选项 | `http://10.0.0.20` |
| `gatewayHost` | 扩展选项 | `10.0.0.10:8765` |
| `ttsServerUrl` | 扩展选项 | `http://10.0.0.10:8081`（按 TTS_PORT） |
| `clientId` | 扩展选项 | `dct-extension` |
| `providers.<name>.apiBase` | config.json / WebUI | `http://localhost:33301/v1` |
| `modelPresets.<name>.model` | config.json / WebUI | `Qwen3.6-27B-W8A8` |
| `transcription.provider` | config.json | `siliconflow` |
| `transcription.model` | config.json | `Qwen3-ASR-0.6B` |
| `providers.siliconflow.apiBase` | config.json | `http://localhost:9100/v1` |
| `gateway.port` | config.json | `18790` |
| `channels.websocket.host` | config.json | `10.0.0.10` |
| `channels.websocket.port` | config.json | `8765` |

## 11. 相关文档

- `INSTALL-STACK.zh-CN.md`：安装手册（人工版）
- `INSTALL-STACK.ai.md`：安装手册（AI 代理版）
- `交付说明.md`（交付根）：完整交付说明
- `voice/语音交付说明.md`（交付根）：TTS/ASR 语音包说明
