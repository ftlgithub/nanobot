# Spec: 安装向导模型配置（WebUI 卡片 + TUI 同步 + 安装写入 provider/model）

## Problem Statement

当前安装向导只生成最小 `config.json`（gateway + websocket），安装完成后默认模型指向 `anthropic/claude-opus-4-5` 且没有 API Key，用户必须再进产品 WebUI 的「设置 → 模型」手工配置 provider、拉取模型列表、选模型并设为默认，网关才能真正对话。现场实施人员希望安装完成后（含扩展相关配置）即可直接使用，不想再走一遍设置页。

## Solution

在安装向导的参数阶段新增「模型配置」：填写/修改 OpenAI 兼容 provider 的访问 URL（示例 `http://<host>:<port>/v1`），点「获取模型列表」调用 `GET <apiBase>/models` 列出模型并默认选中一个（可改选、失败可手填或暂不配置）；若安装环境（目标 `data_dir/config.json` 优先，其次 `~/.nanobot/config.json`）已有模型配置，则自动填充 URL、拉取列表并默认选中已有默认模型（在列表中）否则首个。安装阶段按用户选择把 provider、preset 与 `agents.defaults` 合并写入目标 `config.json`，保留 gateway / websocket / transcription / MCP / extras 等既有字段，写前备份、相同不写；网关启动后直接使用所选模型。WebUI 与 TUI 两边都加模型配置，共用同一份检测 / 拉取 / 合并写入逻辑。安装结果页与 Markdown 报告体现所选 provider/model（未配置时明确标注）。

## User Stories

1. 作为现场实施人员，我想在参数页看到「模型配置」卡片，填一个 OpenAI 兼容 API Base URL（如 `http://10.0.0.10:8000/v1`），这样我不用去翻产品设置页。
2. 作为现场实施人员，我想点「获取模型列表」就把该 URL 下可用模型列出来并默认选中一个，这样我不用手打模型名。
3. 作为现场实施人员，我想在列表里改选其它模型，这样我能按现场部署的模型决定默认模型。
4. 作为现场实施人员，我想 URL 尾部多写/少写斜杠、末尾误带 `/models` 都能被规范化，这样常见输入不会莫名失败。
5. 作为现场实施人员，我想连接失败、超时、401/403、非 2xx、返回非 JSON、空列表时看到可读的中文提示，而不是一直转圈或只报英文异常。
6. 作为现场实施人员，我想可选填 API Key（密码框，不回显），留空时不写入、也不覆盖该 provider 已有的 key，这样既支持需要鉴权的服务也不逼我填。
7. 作为现场实施人员，我想安装环境里已有模型配置时自动填充 URL、拉取模型并默认选中已有默认模型（不在列表则选首个），这样重装/升级不用重配。
8. 作为现场实施人员，我想在无网络或拉取失败时仍能手填模型名（非必填）或选择「暂不配置」，安装不被阻塞，这样离线现场也能装完。
9. 作为现场实施人员，我想切换数据目录后，如果我没手改过模型字段，就按新目录重新自动检测填充，这样换数据目录不会带错旧配置。
10. 作为现场实施人员，我想在摘要页看到将写入的模型配置（provider / model / URL，或「未配置模型」），这样确认时心里有数。
11. 作为现场实施人员，我想安装完成后结果页显示所选 provider/model（未配置时明确提示），这样我知道网关是否已可直接对话。
12. 作为现场实施人员，我想 Markdown 报告包含模型配置段（provider / preset / model / apiBase / 目标配置文件或未配置提示，绝不含 API Key），这样留档可追溯。
13. 作为现场实施人员，我想 TUI 向导也能配置模型（URL、可选 API Key、获取列表、改选/手填/暂不配置），这样只用 SSH 的场景同样开箱即用。
14. 作为现场实施人员，我想已存在 `config.json` 时安装只合并模型相关字段并先备份、内容相同则不写，这样用户已有配置不被破坏，重装幂等。
15. 作为现场实施人员，我想网关启动后直接使用所选模型对话，而不是默认的 `anthropic/claude-opus-4-5`，这样装完就能用。
16. 作为现场实施人员，我想文档（交互稿、测试验收指南、交付说明、CONFIG-STACK 等）写明模型配置步骤与验收方法，这样测试和实施有据可依。
17. 作为测试人员，我想交付包重出后包含新模块与更新后的脚本/WebUI/文档且校验和正确，这样我拿到的是可直接验证的包。
18. 作为维护者，我想 WebUI、TUI 与安装写入共用同一份模型配置模块，不复制拉取/合并逻辑，这样两个前端与安装阶段不会各自漂移。
19. 作为维护者，我想驱动协议保持 v1 兼容（只增字段、不加新事件类型），这样旧客户端/旧测试不会被破坏。
20. 作为维护者，我想 API Key 只经进程环境传入子进程，不进 argv、日志、报告、会话快照或页面回显，这样凭据不泄漏。
21. 作为维护者，我想模型配置有黑盒测试与结构断言（单一共享模块、无重复实现、仅标准库），这样边界不会悄悄退化。

## Surface

mixed

- 模型配置检测 / 拉取 / 合并写入模块、安装编排与驱动、WebUI HTTP API 是 backend；WebUI 参数页卡片与 TUI 屏幕是 ui。

## Design System

- mode: existing
- source: `packaging/webui/app/styles.css`（现行 WebUI 样式，基准为 `packaging/webui/prototype/index.html`）、`packaging/webui/prototype/index.html`（已采纳六屏原型）、`packaging/webui/prototype/README.zh-CN.md`（设计语言）、`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`（行为交互稿）
- constraints: 零第三方前端依赖、完全离线；无 CDN、外部字体或图标库；只沿用现有 `:root` 颜色、圆角、间距、卡片、按钮、`.path-row`、`.hint`、`.field-err`、`.pill`、`.kv` 等形态；不新增设计 token、不引入第二套视觉语言；响应式断点沿用 900px / 640px；TUI 沿用 whiptail / 纯文本既有对话框与菜单。

## UX Decision Brief

- Job: 在安装参数阶段一次性配好模型 provider 与默认模型，使安装结束（含扩展配置）后网关即可对话。
- 用户模式 / 频率 / 风险: 现场实施人员，低频、配置性操作；风险在于误改用户已有 `config.json` 与泄漏 API Key——写入必须 merge + 备份 + 幂等，密钥不回显、不入日志/报告/argv。
- 核心路径: 参数页「模型配置」卡 → 自动检测已有配置（预填 URL、拉取、默认选中）或手填 URL → 点「获取模型列表」→ 列表默认选中一个（可改选 / 失败手填 / 暂不配置）→ 可选填 API Key → 摘要显示模型 → 安装写入 → 结果页与报告显示 provider/model。
- 恢复路径: 拉取失败显示中文错误并可重试、手填模型名或选「暂不配置」继续；已有配置 JSON 损坏时给出提示且不覆盖；用户不配置模型时安装照常完成并在结果/报告标注「未配置模型」；页面刷新后从服务端状态恢复 URL、模型列表与已选模型（API Key 不回显）。
- 必需状态: empty（未检测到已有配置、列表为空）、loading（检测中、拉取中、提交中）、partial（URL 已填但拉取失败、仅部分字段就绪）、error（URL 非法、连接失败、超时、401/403、非 2xx、非 JSON、空列表、配置 JSON 损坏）、permission（无 API Key 访问 401/403）、success（已选模型并显示 provider/model）、long-running（安装执行中，模型步骤状态可见）。

## Design

- existing：`design_delta: .scratch/install-model-config/prototype/design-delta.md @ aebd80511`
- `approved by ftl on 2026-12-22 @ aebd80511`（owner 已在 item 114 确认 5 项 GRILL 决策；design-delta 静态审查通过：0 新 token、仅 1 条输入样式规则扩展与 TUI `ui_passwordbox` 适配器）

## Test Plan

- Given 参数页（已选主程序） / When 进入页面且环境无已有模型配置 / Then 显示「模型配置」卡片：URL 输入框（示例 `http://<host>:<port>/v1`）、API Key 密码框、「获取模型列表」按钮、模型选择/手填区域与状态行，不阻塞「下一步」。
- Given URL 填 `http://10.0.0.10:8000/v1/` 或 `http://10.0.0.10:8000/v1/models` / When 点「获取模型列表」 / Then 实际请求规范化为 `GET http://10.0.0.10:8000/v1/models`（去尾斜杠、不重复 `/models`）。
- Given 模型服务返回 `{"data":[{"id":"qwen3-8b"},{"id":"qwen3-32b"}]}` / When 拉取成功 / Then 列出两个模型并默认选中第一个；改选后摘要与后续提交使用改选值。
- Given 模型服务返回 401/403、500、超时、连接拒绝、非 JSON、空 `data` / When 拉取 / Then 分别显示中文可读错误（含原因），不崩溃；提供手填模型名（非必填）与「暂不配置」。
- Given 模型服务返回 302 到 `file:///etc/passwd` 或其它非 http(s) 地址 / When 拉取 / Then 明确拒绝重定向并返回中文错误，不读取本地文件；重定向超过 3 跳同样报错；单次/累计响应体超过字节上限时中止并报错。
- Given `detect`/`fetch` 请求体含 `api_key`（或服务端复用已有 key） / When 请求成功或失败 / Then 该 key 不出现在请求日志、服务端日志、stderr、错误响应/文案、`/api/state`、页面 DOM、报告或会话快照中。
- Given 拉取失败后手填模型名 / When 继续安装 / Then 以手填模型名写入 provider/preset/`agents.defaults`；若未手填且选择暂不配置 / When 继续 / Then 安装照常完成，结果页与报告标注「未配置模型」。
- Given 目标 `data_dir/config.json` 已有 `providers.custom-x.apiBase=http://10.0.0.10:8000/v1` 与默认模型 `qwen3-32b` / When 进入参数页 / Then 自动填充 URL、用已有 key（不回显）拉取列表并默认选中 `qwen3-32b`；若该模型不在列表则默认选首个。
- Given 目标 `data_dir/config.json` 无模型配置但 `~/.nanobot/config.json` 有 / When 进入参数页 / Then 从 `~/.nanobot/config.json` 自动填充并拉取；两者都有时以 `data_dir/config.json` 为准。
- Given 已有配置的默认模型只记录在 `agents.defaults.model/provider`（无 preset） / When 检测 / Then 仍能识别并预填 URL 与模型（按约定优先级回退）。
- Given 已有配置含非法 JSON / When 检测或写入 / Then 提示可读中文错误且不覆盖该文件。
- Given 用户填写 URL 与 API Key / When 安装执行 / Then 写入 `config.json` 的 `providers.<name>`（`displayName`、`apiBase`、`api`，非空 key 才写 `apiKey`）、`modelPresets.<preset>.{model,provider}`、`agents.defaults.{modelPreset,model,provider}`；`gateway`、`channels.websocket`、`transcription`、`mcp`、extras 等既有顶层字段与其他 providers/presets 原样保留。
- Given 已有 `config.json` / When 写入模型配置 / Then 先备份为同目录 `config.json.bak.<timestamp>`，再原子写入；若合并结果与现有内容相同 / When 再次安装 / Then 不写文件也不产生新备份（幂等）。
- Given 已有 provider 的 `apiKey` 且用户留空 API Key / When 写入 / Then 保留原 `apiKey`；用户填了新 key / When 写入 / Then 覆盖该 provider 的 `apiKey`。
- Given 同一 `apiBase` 已有 provider 名 / When 写入 / Then 复用该 provider 名；无匹配 / Then 新建 `custom-<host>`（清洗 host、避让内置 provider 名与重名时追加确定性后缀，例如 host 为 `openai` 时生成的名字不能等于内置 `openai`）。
- Given 模型名为 `default` 或与现有 preset 冲突 / When 生成 preset / Then 避让保留名并追加确定性后缀；不改动其他 preset。
- Given 写入模型配置 / When 检查写入结果 / Then `modelPresets[preset]` 条目与 `agents.defaults.modelPreset/model/provider` 引用在同一次 `os.replace` 原子写中生效（任何时刻读到的 `config.json` 都满足引用存在，无中间态）。
- Given 写入或检测过程 / When 检查 argv、日志、报告、`/api/state` 响应、页面 DOM / Then 不出现 API Key 明文（只有 `has_api_key` 布尔或已配置提示）。
- Given 切换 `data_dir` 且用户未手改模型字段 / When 新数据目录校验通过 / Then 自动按新目录重新检测并回填模型配置；用户已手改 / Then 不覆盖用户输入。
- Given 摘要页 / When 模型已配置 / Then 显示 provider 与 model（及 URL）；未配置 / Then 显示「未配置模型」且允许开始安装。
- Given 安装执行 / When 选中主程序并已配置模型 / Then 步骤计划包含 `model` 步（在 `config` 之后、`gateway` 之前）；未配置模型 / Then 计划不含 `model` 步或标为跳过且不阻塞后续步骤。
- Given 安装成功 / When 查看结果页 / Then 显示所选 provider/model（未配置时明确标注）；Markdown 报告含「模型配置」段（provider / preset / model / apiBase / 目标配置文件或未配置提示，无 key）。
- Given 驱动协议 / When `--driver --action detect|validate|install` / Then 仍为 v1：`defaults` 新增 `model_api_base`、`model_id`（及已有配置提示字段）只增字段；`plan` 可出现 `model` 步；`result` 新增 `model` 对象；不新增事件类型；旧解码器忽略新增字段不报错。
- Given `--driver --action validate` 传非法模型 URL / When 校验 / Then 返回 `field=model_api_base, ok=false` 与中文原因；空值或未配置不视为错误。
- Given TUI 交互式向导 / When 选主程序 / Then 在语音屏之后出现模型配置屏：检测已有配置提示、URL 输入、可选 API Key 密码输入（留空保留已有 key）、获取列表菜单（默认已有模型/首个，可改选/手填/暂不配置）、失败中文提示与重试/手填/暂不配置；无 `python3` 时明确提示并降级跳过不阻塞。
- Given TUI 非交互（`--yes`） / When 提供 `--model-api-base`/`--model-id` 与环境变量 `NANOBOT_MODEL_API_KEY` / Then 按参数写入；未提供时按已有配置默认值或未配置继续；API Key 不出现在进程 argv 与日志。
- Given 安装编排脚本 / When 从仓库或交付目录运行 / Then 通过共享模块 `packaging/webui/model_config.py`（交付目录 `<delivery>/webui/model_config.py`）执行检测/拉取/合并写入，不复制逻辑。
- Given 交付包构建 / When 运行 `packaging/build-delivery.sh` / Then 交付目录包含 `webui/model_config.py`，`SHA256SUMS` 校验通过，文档与仓库同步；交付测试断言新文件在必需清单中。
- Given 安装（含 extras 等扩展配置）完成且模型服务可用 / When 启动网关并发起一次对话 / Then 网关使用所选 provider/model 并成功返回，不再因默认 `anthropic/claude-opus-4-5` 缺 key 失败。
- Given 文档 / When 查阅《INSTALL-WEBUI-WIZARD》《测试验收指南》《交付说明》《CONFIG-STACK》《INSTALL-STACK》《INSTALL-WIZARD》 / Then 均包含模型配置的步骤、字段、错误回退、结果/报告说明与验收方法。
- **结构断言**：
  - `packaging/webui/model_config.py` 必须存在，且是检测/URL 规范化/拉取模型列表/合并写入的唯一实现；`install-stack.sh` 与 WebUI 服务端不得各自内嵌 HTTP 拉取或 config 合并逻辑（静态扫描/测试断言）。
  - `packaging/webui/model_config.py` 仅导入 Python 标准库，不依赖 `nanobot` 包或第三方库；服务端以 `import model_config` 方式复用，`server/__main__.py` 装配入口保持 ≤ 180 行（超出时提示把职责拆到独立模块）。
  - `packaging/install-stack.sh` 总行数 ≤ 2000 行（当前约 1937 行；超限时把逻辑移入共享模块或独立文件）；`model` 步只调用共享模块，不内联 fetch/merge（行数与静态扫描断言在 02 测试）。
  - 依赖方向：前端只经 HTTP JSON 调服务端；服务端与安装脚本都只调用共享模块，不反向依赖前端。

## Out of Scope

- 多活跃 provider / 多模型 fallback 列表编辑；仅配置单个活跃 provider + 默认模型。
- 修改产品 WebUI 的「设置 → 模型」页面或 `nanobot/webui/settings_models.py`。
- 自动探测/拉取非 OpenAI 兼容协议（如 Anthropic messages 原生格式、OAuth 登录流程）。
- 下载模型权重、启动 vLLM/Ollama 服务或校验模型是否真实可推理。
- 在安装器中管理多套模型配置切换、请求覆盖参数（temperature/maxTokens 等）。
- 保存/加密 API Key 到安装器自身存储；API Key 只写入目标 `config.json`。
- HTTPS、多用户并发、中文以外界面语言。
- 重新打包 `main/`、`voice/` 内的大体积安装产物（交付重出只刷新脚本/WebUI/文档与校验和）。

## Further Notes

- **GRILL 决策（owner 2026-12-22 经 chief 确认，记录于 item 114）**：
  1. API Key：要，可选密码框；留空不写；已有 provider 的 `apiKey` 保留；不回显、不入日志与报告。
  2. 已有配置读取/写入：目标 `data_dir/config.json` 优先，其次 `~/.nanobot/config.json`；取有 `apiBase` 的活跃 provider + model 预填并拉取，在列表则选中否则首个；merge 写入并先备份；相同则不改；改选覆盖 provider/model，其它字段保留。
  3. 拉取失败/空列表：中文报错 + 手填模型名（非必填）+ 允许暂不配置；不阻塞安装；结果页/报告标注未配置模型。
  4. 配置范围/命名：单活跃 provider + model；同 `apiBase` 复用既有 provider 名，否则 `custom-<host>`；preset 用模型名（保留名 `default` 避让）；写 `modelPresets` + `agents.defaults.modelPreset` 并同步 `model/provider`。
  5. TUI：WebUI 与 TUI 同步做，两边都加模型配置，共用安装写入逻辑。
- **配置 schema 形状（来自 `nanobot/config/schema.py` 与 `packaging/docs/CONFIG-STACK.zh-CN.md` §4.4）**：
  ```json
  {
    "providers": {
      "<provider>": {
        "displayName": "<显示名>",
        "apiBase": "http://<host>:<port>/v1",
        "apiKey": "（仅非空时写入；已有则保留；永不回显）",
        "api": {"supportedApis": ["chat_completions"], "preferredApi": "chat_completions"}
      }
    },
    "modelPresets": {
      "<preset>": {"model": "<model>", "provider": "<provider>"}
    },
    "agents": {
      "defaults": {"modelPreset": "<preset>", "model": "<model>", "provider": "<provider>"}
    }
  }
  ```
  `agents.defaults.modelPreset` 优先于 `model/provider`；`default` 是保留 preset 名，不可用。
- **术语**：沿用 `GLOSSARY.md`（安装器 WebUI、驱动模式 / 驱动协议、检测项、字段校验、组件、步骤、步骤状态、会话、任务、模式）。新增「模型配置」指本次卡片/屏幕填写的 provider URL + 模型 + 可选 API Key；「模型步骤」指安装 `STEPS` 中的 `model` 步。
- **与 ADR 的关系**：驱动协议沿用 `docs/adr/0001-install-stack-ndjson-driver.md` 的 v1 事件集合，只做向后兼容的字段扩展，不新增事件类型，不升协议版本；鉴权沿用 `docs/adr/0002-installer-webui-auth-trust-boundary.md`（新 API 同样需会话与 Origin/Host 校验，API Key 不进日志）。
- **架构命中**：required —— 新建共享模块（模型配置检测/拉取/合并写入），跨安装编排脚本、驱动、WebUI 服务端、WebUI 前端、TUI、文档与交付多个模块；引入对外部模型 API 的 HTTP 调用；`install-stack.sh`、`app.js`、`server/task.py` 等既有文件预计净增可能 > 150 行。
  - ADR: 建议补（模型配置写入策略与密钥传递边界；由 owner 决定是否叫 `architect-butler`）。
- 交付目录 `packaging/build/` 与 `*.tar.gz` 被 gitignore，不提交；交付重出只更新脚本/WebUI/文档与 `SHA256SUMS`。
- 现有 `run_config` 仅在无 `config.json` 时生成最小配置、已有配置直接跳过；本次改为在 `config` 之后新增 `model` 步做合并写入（无变化不写），不改 `run_config` 的创建语义（仅更新其提示文案）。
- 模型列表接口响应兼容 OpenAI 风格 `{"data":[{"id":"..."}]}`（也接受顶层数组或 `{"models":[...]}` 的常见变体，按 `id` 或字符串项提取），设置响应大小与模型数上限。
- 模型服务通常在目标机或内网；拉取由执行安装向导的服务端/TUI 主机发起（与现有 WebUI 运行位置一致）。

## Implementation Decisions

- **共享模块**：新增 `packaging/webui/model_config.py`（仅 Python 3 标准库，不 import `nanobot`），提供四类纯行为：URL 规范化与校验、`GET <apiBase>/models` 拉取与中文错误映射、已有配置检测（返回 `source/api_base/provider/preset/model/has_api_key` 等，绝不返回 key 明文）、配置合并写入（备份、幂等、保留未知字段、原子写、不输出 key）。安装脚本通过 `python3 <script_dir>/webui/model_config.py ...` 子命令调用（仓库与交付根同为 `webui/model_config.py` 相对路径，无需双布局特判）；WebUI 服务端 `sys.path` 加入 `webui/` 后 `import model_config`；TUI 与 WebUI 的安装写入走同一条路径。模型 API Key 只经环境变量 `NANOBOT_MODEL_API_KEY` 传给子进程，不进 argv、日志、报告、会话快照。
- **URL 与拉取**：URL 去空白、仅允许 `http://` 或 `https://`、去尾斜杠、容忍末尾 `/models`（避免拼成 `/models/models`）；请求带 `Authorization: Bearer <key>`（仅当有 key）、10 秒超时、限制响应体大小（字节上限）与模型数量；**重定向硬化**：不自动跟随任意重定向，显式处理 3xx——仅允许目标为 `http://`/`https://`（拒绝 `file://` 等非 http(s) 协议与非法 Location）、最多跟随 3 跳（超限报错）、每跳及总响应体均受字节上限约束、不把 Authorization 头带到跨主机目标；错误分类并映射中文提示：URL 格式非法、连接失败、超时、重定向被拒/超限、401/403（鉴权失败）、非 2xx（含状态码）、响应非 JSON/结构不符、空列表；不把响应体或 key 写入错误文本/日志。
- **已有配置检测**：目标 `data_dir/config.json` 优先，其次 `~/.nanobot/config.json`；解析顺序为 `agents.defaults.modelPreset` → `modelPresets[preset]`（取 `model`/`provider`）→ `providers[provider].apiBase`，若缺 preset 则回退 `agents.defaults.model/provider`；provider 必须有非空 `apiBase` 才视为可自动填充（否则继续尝试下一个来源）；`has_api_key` 只表示该 provider 是否已有 `apiKey`；损坏 JSON 返回明确错误且不参与自动填充。
- **合并写入**：写前若文件存在则复制备份为 `config.json.bak.<YYYYMMDD-HHMMSS>`；读取现有 JSON（缺失则 `{}`），保留所有未知顶层字段、其他 providers/presets、`gateway/channels/transcription/mcp/extras`；provider 选择：与现有某 provider 规范化 `apiBase` 相同则复用其名，否则 `custom-<host>`（host 取 URL 主机名，清洗为安全字符；**必须避让内置 provider 名**——与 `nanobot/config/schema.py` 的 `ProvidersConfig` 内置名/`convert_extra_providers` 会 raise 的保留名冲突时追加确定性后缀，如 `-2`；重名且 apiBase 不同时同样追加 `-2`、`-3`…）；写 `displayName`、`apiBase`、`api`（`supportedApis:["chat_completions"]`、`preferredApi:"chat_completions"`，保留既有 `api` 其他字段），仅当提供非空 key 时写/覆盖 `apiKey`；preset 名取模型名，`default` 保留名或与已有 preset（不同 model/provider）冲突时追加 `-2`、`-3`…；写 `modelPresets[preset].{model,provider}`（保留既有字段）并设 `agents.defaults.modelPreset/model/provider`（保留 `agents.defaults` 其他字段）——**新增/更新 `modelPresets[preset]` 条目与 `agents.defaults.modelPreset/model/provider` 引用必须在同一份 JSON 的同一次 `os.replace` 原子写中完成**（schema validator 要求 `modelPreset` 引用存在于 `modelPresets`，否则网关启动报错）；若合并后对象与现有文件语义相同则不写、不备份；写入采用同目录临时文件 + `os.replace` 原子替换；文件非法 JSON 时报错不覆盖。
- **安装编排（shell）**：`install-stack.sh` 新增 `--model-api-base URL`、`--model-id MODEL` 两个参数，API Key 只读环境变量 `NANOBOT_MODEL_API_KEY`；**行数护栏**：`packaging/install-stack.sh` 保持 ≤ 2000 行（当前约 1937 行），`model` 步的检测/拉取/合并写入全部委托 `packaging/webui/model_config.py`，不得在脚本内联 fetch/merge 逻辑，测试加结构/行数断言；`init_defaults` 后由共享模块检测已有配置填充 `MODEL_API_BASE`/`MODEL_ID`（命令行显式值优先）；`check_field` 新增 `model_api_base`（空或合法 http/https URL）与 `model_id`（空或非空安全字符串，无控制字符/换行）规则，TUI 与驱动 validate 共用；`build_steps` 在 `main config` 之后、`gateway` 之前插入 `model` 步（仅选中 main 且模型 URL 与模型名至少有一项或已有配置可写时进入；两者皆空则不进入并记录「未配置模型」）；新增 `detect_model_config`/`run_model_config` 调用共享模块写入；「未配置模型」不是失败也不阻塞后续步骤，但模型配置写入失败按普通步骤失败处理（可见、可重试/跳过/中止）；`write_report` 增加「模型配置」段（provider / preset / model / apiBase / 目标配置文件或「未配置模型」，不含 key）。
- **TUI**：在语音屏之后增加模型配置屏（仅主程序）：检测已有配置并提示来源与已填 URL/模型；URL 输入（可跳过）；可选 API Key 密码框（whiptail `--passwordbox`，text 模式用不回显输入，留空保留已有 key，新增 `ui_passwordbox`）；「获取模型列表」用 `ui_menu` 列出模型（默认已有模型优先，否则首个；含「手动输入模型名」「暂不配置」）；失败时中文提示并给重试/手填/暂不配置；无 `python3` 时提示并跳过模型配置不阻塞安装；摘要/计划文案体现模型或「未配置模型」；`prepare_install` 在 `--yes`/无 TTY 下按 flags/env → 已有配置默认 → 未配置的顺序处理。
- **驱动协议（v1 兼容）**：`defaults` 事件增加 `model_api_base`、`model_id`、`model_source`（可为空）；`validate` 接受 `model_api_base`、`model_id` 字段；`plan`/`step` 可出现 id=`model` 的步骤；`result` 增加 `model` 对象 `{configured, provider, preset, model, api_base, config_path}`（未配置时 `configured=false`，不包含 key）；不新增事件类型、不升版本；旧解码器忽略新增字段不报错；金样本 `protocol-v1.jsonl` 覆盖新增字段。
- **WebUI 服务端**：表单字段允许列表新增 `model_api_base`、`model_id`（走 `/api/form` 与 `/api/validate`、安装 argv）；`model_api_key` 只保存在服务端会话内存 secret，不进 `/api/state` 快照、不落盘、不进日志与 argv，启动安装子进程时通过环境变量 `NANOBOT_MODEL_API_KEY` 传递；新增两个需会话与 Origin/Host/Content-Type 校验的写接口：`POST /api/model-config/detect`（`{data_dir}`，绝对路径校验、拒绝 `..`/NUL，返回检测结果 + 用已有 key 拉取的模型列表与默认选中，key 不回传）与 `POST /api/model-config/fetch`（`{api_base, api_key?}`，可复用会话内已有 key 或检测到的已有 key，返回 `models/selected/status/message`，并在服务端记录模型列表与状态以支持刷新恢复）；**请求体脱敏**：`detect`/`fetch` 的请求体（含 `api_key` 或已有 key）不得进入任何日志（请求日志、服务端日志、stderr、异常/错误文案）、`/api/state`、页面 DOM、报告或会话快照，日志只记路由与状态码/错误类别；`/api/state` 增加 `model` 对象（`api_base/provider/preset/model/has_api_key/source/models/selected/status/message/existing_model`），`form` 不含 key；安装结果快照与结果页增加 `result.model`；错误响应中文可读且不泄露 key/响应体；保留 `CSP default-src 'self'`。
- **WebUI 前端**：`FIELDS` 增加 `model_api_base`、`model_api_key`、`model_id`（归属 `model` 卡，仅主程序相关），`paramsModel` 增加第三张卡「模型配置」（放在主程序卡之后、语音卡之前；或按 design-delta 定序）：URL 全宽输入 + 「获取模型列表」按钮（复用 `.path-row`/`.btn.small`）、API Key 密码框（已有 key 时 placeholder/提示「已配置，留空保留」）、模型选择区（拉取成功用 `<select>` 列出并默认选中已有模型/首个；失败或空列表用文本输入手填模型名，非必填）、状态行（加载中 / 已获取 N 个模型 / 中文错误 / 自动填充来源）；切换 `data_dir` 且用户未手改模型字段时重新 detect 自动填充；摘要、确认、侧栏、结果页显示模型（provider/model 或「未配置模型」）；`canContinue` 允许未配置模型继续；`resultModel` 增加 model 段；`styles.css` 仅新增密码输入框复用既有 input 样式的 1 条规则，不新增 token；全部文本渲染走转义。
- **文档与交付**：同步《INSTALL-WEBUI-WIZARD.zh-CN.md》（参数页 §4.3 模型配置、结果页 §4.7、TUI 对应 §7、驱动协议 §10）、《测试验收指南.zh-CN.md》（5 分钟流程与验收表加模型配置）、《交付说明.md》（目录结构加 `webui/model_config.py`、说明模型配置）、《CONFIG-STACK.zh-CN.md》（§4.4 模型配置等价 JSON 与安装器写入说明）、《INSTALL-STACK.zh-CN.md》/《INSTALL-WIZARD.zh-CN.md》（TUI 模型屏与 `--model-api-base`/`--model-id` 参数）；`packaging/build-delivery.sh` 的 `required_files` 与复制逻辑加入 `webui/model_config.py`，重算 `SHA256SUMS`；`packaging/tests/delivery.test.sh` 断言新文件在清单与校验中。
- **安全与兼容**：API Key 不回显、不入日志/报告/argv/会话快照/错误消息；`detect`/`fetch` 请求体（含 `api_key`）不入任何日志与回显；所有外部输入走允许列表与长度限制；URL 仅 http/https、重定向仅允许 http/https 且最多 3 跳、限制超时与响应字节；模型配置写入保留未知字段、避让内置 provider 名、preset 条目与 `agents.defaults` 引用同一次原子写、备份、幂等；驱动协议 v1 向后兼容；TUI 非模型路径输出不变；`install-stack.sh` 保持 ≤ 2000 行；不新增第三方依赖。
- **架构命中**：required —— 新建共享模块（模型配置检测/拉取/合并写入），跨安装编排脚本、驱动、WebUI 服务端、WebUI 前端、TUI、文档与交付多个模块；引入对外部模型 API 的 HTTP 调用；`install-stack.sh`、`app.js`、`server/task.py` 等既有文件预计净增可能 > 150 行。
  - ADR: 建议补（模型配置写入策略与密钥传递边界）

## Testing Decisions

好的测试只验证外部行为：给定桩模型服务 / 桩配置 / 桩环境，得到可观察的配置写入结果、HTTP 响应、驱动事件与退出码；不测试内部私有函数与页面实现细节。

**测试 seam（按高低排序，尽量少）：**

1. **共享模块 CLI（新，高 seam）**：`python3 packaging/webui/model_config.py <detect|fetch|write>` 的黑盒测试（Python `unittest` 或 shell），用本地临时 HTTP 服务桩模拟 `/models` 的正常、401/403、500、超时、非 JSON、空列表、尾斜杠/`/models` 变体、非 http(s) 重定向、超过 3 跳重定向、超大响应体；断言输出 JSON、退出码、写出的 `config.json`（含内置 provider 名避让与 preset 引用同次原子写）、备份文件与幂等；断言任何输出/错误/日志中不出现测试 API Key（除 `config.json` 中用户明确写入的字段）。
2. **WebUI HTTP API（主 seam，沿用现有）**：真实服务 + 桩驱动 `INSTALL_STACK_BIN` + 本地桩模型服务 + 临时 HOME/数据目录；断言 `/api/model-config/detect`、`/api/model-config/fetch`、`/api/form`、`/api/state`、`/api/validate`、`/api/task` 的行为、刷新恢复、密钥隔离（响应/快照/日志/argv 无 key，子进程环境有 `NANOBOT_MODEL_API_KEY`）、非法路径/URL 拒绝与中文错误。
3. **`install-stack.sh` 黑盒（次 seam，沿用现有 harness）**：PATH 桩 + 临时 HOME/prefix；断言 TUI/`--yes`/`--driver` 下 `--model-api-base`/`--model-id`/`NANOBOT_MODEL_API_KEY` 的写入、已有配置复用、备份/幂等、无 python3 降级、未配置不阻塞、`plan` 含/不含 `model` 步、`result.model` 与报告「模型配置」段、API Key 不入日志/argv；共享金样本 `protocol-v1.jsonl` 覆盖新增字段且旧样本兼容。
4. **前端纯函数（沿用 `node --test`）**：`FIELDS`/`paramsModel` 的模型卡渲染模型（列表/手填/未配置/错误/加载状态）、`summaryModel`/`confirmModel`/`resultModel` 的模型展示、`formPayload` 字段（key 不落入摘要显示）、`canContinue` 未配置可继续；少量 DOM 挂载测试密码输入与转义。
5. **交付测试（沿用）**：`packaging/tests/delivery.test.sh` 断言交付目录含 `webui/model_config.py`、文档同步、`SHA256SUMS` 校验通过、无内部痕迹。
6. **结构断言（lint）**：共享模块存在且仅标准库；`install-stack.sh`/服务端无重复的 HTTP 拉取或 merge 实现；`install-stack.sh` ≤ 2000 行、`server/__main__.py` 行数上限；前端无外部资源引用。

**必须覆盖的场景**：见 `## Test Plan`（URL 规范化、拉取错误矩阵、已有配置自动填充与回退、手填/暂不配置、merge 保留字段、备份/幂等/原子写、provider/preset 命名与避让、密钥隔离、切换 data_dir 重检、TUI 交互与 `--yes`、驱动 v1 兼容、结果/报告展示、交付重出、真实/模拟模型端到端可用）。

**Prior art**：`packaging/tests/install-stack.test.sh` 的黑盒桩 harness、`packaging/webui/tests/test_http.py` 的真实服务 + 桩驱动、`packaging/webui/tests/test_state.mjs` 的 `node --test`、`packaging/tests/delivery.test.sh`。

**手工验收**：在 Kylin 主机用交付包走 WebUI 与 TUI 各一次完整安装（含 extras），用内网真实或本地模拟 OpenAI 兼容模型服务验证网关直接使用所选模型对话；再验证已有 `config.json` 复用、无网络回退与重装幂等，并对照 design-delta 检查视觉。

## 交接记录（2026-12-22）

- feature-slug: `install-model-config`
- spec: `.scratch/install-model-config/spec.md`
- 设计契约: `.scratch/install-model-config/prototype/design-delta.md @ aebd80511`（existing，静态审查通过；0 新 token、1 条输入样式扩展、TUI `ui_passwordbox`）
- 票：`.scratch/install-model-config/issues/`（7 张，全部 `ready-for-agent`）
- 就绪（无阻塞）：01
- 依赖：02 ← 01；03 ← 02；04 ← 01 + 02；05 ← 04；06 ← 03 + 05；07 ← 06
- 建议 frontier：01 → 02 → 03 / 04 并行 → 05 → 06 → 07
- 架构命中：required（新建共享模块、跨 6+ 模块、引入外部模型 API HTTP 调用、既有文件预计净增 > 150 行）；ADR 建议补，是否叫 `architect-butler` 由 owner 决定。
- 架构轻审（architect-butler，item 116）：可开工、无 Blocker；4 条 Should-fix 已落入 spec 与票 01/02/04/05（item 118）——`install-stack.sh` ≤ 2000 行且全委托共享模块、fetch 重定向硬化（仅 http/https、≤3 跳、限响应字节）、`detect`/`fetch` 请求体（含 key）不入任何日志/回显/快照、provider 名避让内置名且 `modelPresets` 条目与 `agents.defaults` 引用同一次 `os.replace` 原子写。ADR-0003 建议由 chief/owner 另定（本 feature 不改 ADR）。
