# 01: 共享模型配置模块（检测 / URL 规范化 / 拉取模型列表 / 合并写入）

**What to build:** 新增一个仅用 Python 3 标准库的共享模块 `packaging/webui/model_config.py`，作为安装向导（WebUI 服务端、TUI 与安装步骤）唯一的模型配置逻辑：提供可被 CLI 调用的子命令与可被 import 的函数——(1) 规范化并校验 OpenAI 兼容 API Base URL（去空白、仅 http/https、去尾斜杠、容忍末尾 `/models`）；(2) `GET <apiBase>/models` 拉取模型列表（有 key 时带 `Authorization: Bearer`、10 秒超时、限制响应字节上限与模型数、兼容 `{"data":[{"id":...}]}` / 顶层数组 / `{"models":[...]}`；**重定向硬化**：不自动跟随任意重定向，显式处理 3xx，仅允许目标为 `http://`/`https://`、拒绝 `file://` 等非 http(s) 与非法 Location、最多 3 跳、每跳与总响应体受字节上限约束、不把 Authorization 头带到跨主机目标，把 URL 非法、连接失败、超时、重定向被拒/超限、401/403、非 2xx、非 JSON/结构不符、空列表映射为中文可读错误）；(3) 检测已有配置（目标 `data_dir/config.json` 优先，其次 `~/.nanobot/config.json`；按 `agents.defaults.modelPreset` → `modelPresets` → `providers.<p>.apiBase` 解析，缺 preset 回退 `agents.defaults.model/provider`；只返回 `source/api_base/provider/preset/model/has_api_key` 等元数据，绝不返回 key 明文；损坏 JSON 返回明确错误）；(4) 合并写入（同 `apiBase` 复用既有 provider 名，否则 `custom-<host>`——清洗 host 并**避让内置 provider 名**（`nanobot/config/schema.py` 的 `ProvidersConfig` 内置名/`convert_extra_providers` 会 raise 的保留名）与重名，冲突时加确定性后缀；preset 用模型名，保留名 `default` 或冲突时加后缀；写 `providers.<name>`（`displayName/apiBase/api`，仅非空新 key 才写/覆盖 `apiKey`，留空保留已有 key）、`modelPresets.<preset>.{model,provider}`、`agents.defaults.{modelPreset,model,provider}`；**`modelPresets[preset]` 条目与 `agents.defaults` 引用必须在同一份 JSON 的同一次 `os.replace` 原子写中完成**（schema validator 要求引用存在）；保留所有未知顶层字段、其他 providers/presets 与 `gateway/channels/transcription/mcp/extras`；写前备份为同目录 `config.json.bak.<timestamp>`、原子替换、合并结果相同则不写不备份；非法 JSON 不覆盖）。API Key 只经环境变量 `NANOBOT_MODEL_API_KEY` 传入，不进 argv、日志、stderr、错误文本或输出 JSON。模块不 import `nanobot` 包。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/model_config.py`、`packaging/webui/tests/test_model_config.py`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/01-shared-model-config-module

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/16 head `9d6f94483`（base `sync/v0.4.2`）

- [x] `python3 packaging/webui/model_config.py` 提供 `detect` / `fetch` / `write`（或等价子命令）与结构化 JSON 输出，退出码语义清晰（成功 0、业务/网络失败非 0 且 stdout/stderr 有中文原因）；可被服务端 `import model_config` 复用。
- [x] URL 规范化覆盖：去空白、尾斜杠、末尾 `/models`（不拼出 `/models/models`）、仅允许 http/https；非法 URL 返回中文错误。
- [x] 拉取测试用本地桩 HTTP 服务覆盖：正常列表（`data[].id`、顶层数组、`models[]`）、401、403、500/非 2xx、超时、连接拒绝、非 JSON、空列表；每种错误给出中文可读提示且不泄露 key 或响应体全文。
- [x] 重定向硬化测试覆盖：302 到 `file://` 等非 http(s) 目标被拒绝并报中文错误；重定向超过 3 跳被拒绝；超大响应体（超过字节上限）被中止并报错；合法 http/https 重定向在 ≤3 跳内可正常拉取（且跨主机不携带 Authorization）。
- [x] 检测已有配置：`data_dir/config.json` 优先于 `~/.nanobot/config.json`；preset 路径与 `agents.defaults.model/provider` 回退都能识别；无 `apiBase` 的 provider 不视为可自动填充；返回 `has_api_key` 布尔而非 key；损坏 JSON 返回错误。
- [x] 合并写入：保留未知顶层字段与既有 `gateway/channels/transcription/mcp/extras`、其他 providers/presets、`agents.defaults` 其他字段；同 `apiBase` 复用 provider 名、否则 `custom-<host>` 且清洗 host、避让内置 provider 名（如 host 为 `openai` 等内置名时不得生成同名 provider）与重名冲突加后缀；preset 用模型名并避让 `default`/冲突；留空 key 保留已有 `apiKey`，非空 key 覆盖；写前生成 `config.json.bak.<timestamp>`；相同内容重复写不产生新备份、不改变文件；非法 JSON 文件不被覆盖。
- [x] 原子引用：测试断言写入过程中 `modelPresets[preset]` 条目与 `agents.defaults.modelPreset/model/provider` 引用同一次 `os.replace` 生效（临时文件只出现一次、替换后引用始终存在，无只写引用不写条目的中间态）。
- [x] 所有输出（JSON、错误、日志、stderr）与 argv 中不出现测试用 API Key 明文；模块仅导入标准库、不 import `nanobot`（测试断言）。
- [x] `packaging/webui/tests/test_model_config.py` 全绿（可 `python3 -m unittest` 运行），无新增第三方依赖。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 安装编排脚本、驱动、WebUI 服务端/前端与 TUI 的接入（02–05）。
- 修改产品 WebUI 的模型设置逻辑或 `nanobot/webui/settings_models.py`。
- OAuth、Anthropic 原生协议、模型真实推理校验、模型权重下载。
- 多活跃 provider / 多 preset 管理界面。

## 风险

- 合并写入是唯一会改用户 `config.json` 的路径：必须保留未知字段、备份、原子写、幂等；任何异常都要 fail-closed（不覆盖原文件）。
- 密钥边界：确保 key 只从环境变量读取、只写入目标 `config.json` 的 `apiKey` 字段，不出现在任何返回值/错误文本/日志/stderr/命令行。
- provider/preset 命名规则（`custom-<host>` 清洗、避让内置 provider 名、后缀、`default` 避让）需稳定可复现，供 02/04 与测试共同依赖；内置名冲突会让网关加载配置时 raise，必须测试覆盖。
- `modelPresets[preset]` 与 `agents.defaults.modelPreset` 必须同文件同次原子写，避免 gateway 读到悬空引用。

## Review Digest

- 改动面：packaging/webui/model_config.py +863、packaging/webui/tests/test_model_config.py +1044（2 文件，落在声明模块内，无票面文件）
- 结论：APPROVE（建议），无 Blocker；GitHub PR #16 review `6451575242` COMMENTED @ `9d6f94483`，0 inline / 0 未解决线程，无 CI
- 风险点：合并写入改用户 config.json（备份/幂等/非法 JSON fail-closed/单次 os.replace 原子引用）；重定向硬化与跨主机丢 Authorization；密钥仅环境变量
- 建议先测：接入后真实拉取模型列表 + 写配置（重定向到 file://、超 3 跳、超大响应、跨主机不带 key）
- 已知未覆盖：`test_fetch_redirect_to_file_scheme_rejected` 的 `file:///` 同时被 hostname 守卫挡下，scheme 守卫未独立钉住（Nit）；同 hostname 跨端口 / https→http 降级仍带 Authorization（Nit，合票面字面）
- 复测：独立 worktree focused 39 OK / webui 全量 84 OK；反证 ×4 承重（去跨主机 auth 丢弃 / 去 provider 冲突避让 / 去字节上限 / 去 preset 避让 各恰红对应用例），恢复复绿
- QA 建议：full（非测试 863 行 > T0 ≤30 行，安全敏感且涉及用户 config.json）

## 交接

- 阶段：merge → done
- 结论：QA PASS_WITH_RISK（full，9/9）；PR #16 head `9d6f94483`；共享模块 CLI/库、URL/拉取/重定向、检测、合并写入、原子引用与密钥隔离全过，详见下方 `## QA Evidence`
- 独立复测：隔离 worktree `@9d6f94483` test_model_config 39/39 OK、webui `test_*.py` 84/84 OK；独立黑盒探针 186/186（CLI 退出码/中文错误、URL 规范化、拉取错误矩阵、重定向硬化、检测优先级、合并/备份/幂等/命名、fail-closed、单次 os.replace + 并发读、仅标准库）
- 线程/门禁：PR #16 OPEN / MERGEABLE / CLEAN，head `9d6f94483` 与 ls-remote/REST 一致；reviews 1 COMMENTED、threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2 e96914573` merge-tree 无冲突
- 遗留风险：同 hostname 跨端口重定向仍带 Authorization（票面字面「跨主机」满足，Review Nit）；非法 Location `http://` 靠 3 跳上限以中文错误拒绝；无 CI checks；02–05 接入不在本票范围
- 链接：https://github.com/ftlgithub/nanobot/pull/16
- QA: full

## Worker Report

status: done
branch: feat/01-shared-model-config-module @ 9d6f94483
mr: https://github.com/ftlgithub/nanobot/pull/16
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_model_config.py' -> Ran 39 tests OK；python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' -> Ran 84 tests OK
acceptance: 票面勾选项全部覆盖并通过（detect/fetch/write CLI 与公共函数、URL 规范化、拉取错误矩阵、重定向硬化、检测优先级与回退、合并保留/命名避让/备份幂等、单次 os.replace 原子引用、密钥隔离、仅标准库）
risks: 无新增依赖；provider 命名规则 custom-<host>（清洗、避让内置名、冲突 -2/-3 后缀）与 preset 避让 default/冲突已固化，供 02/04 复用；detect 未找到配置返回 ok=true/found=false。
questions: 无
tdd: 红：先写 packaging/webui/tests/test_model_config.py（公共 seam 为 CLI + 本地桩 HTTP + 公共函数），运行 python3 -m unittest discover -s packaging/webui/tests -p 'test_model_config.py' 因缺 packaging/webui/model_config.py 失败（FAILED failures=57 errors=3）；绿：实现模块后同一命令 Ran 39 tests OK，全量 webui 84 tests OK。
design-delta: n/a（票面 Design: n/a）

## QA Evidence

- run 1797903668 · head `9d6f94483b55fc82a5d07bdb0b79d26488e8be53` · 2026-12-22 09:46 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #16 2 文件 +1907/−0：`packaging/webui/model_config.py` +863、`packaging/webui/tests/test_model_config.py` +1044，均在票面模块；`qa-tier.sh suggest` T1 `review_suggest_not_smoke(full)` → 交接 `QA: full` 只升不降取 full，3600s 预算，收口 elapsed 350s 未超）
- MR：https://github.com/ftlgithub/nanobot/pull/16 `OPEN` / `MERGEABLE` / `CLEAN`，head `9d6f94483` 与 ls-remote/REST 一致；reviews 1 COMMENTED、threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2 e96914573` merge-tree 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | CLI `detect`/`fetch`/`write` 结构化 JSON 与退出码清晰，可被服务端 import 复用 | ✅ | 独立探针 186/186（`probe.log`）：empty detect rc0/ok/found=false、非法 URL fetch rc1 中文 stdout+stderr、缺参 rc2；`module-hygiene.log`：`python3 -S` 下 `import model_config` 成功并调用公共函数 |
| 2 | URL 规范化：去空白/尾斜杠/末尾 `models`，仅 http/https，非法中文错误 | ✅ | 探针 URL 矩阵 7 正常例（含 `/v1/models/`→`/v1`、endpoint 不重复 `/models`）+ 13 非法例（ftp/file/ws/缺主机/坏端口/userinfo/query/fragment/空白/控制字符）全过；shipped `UrlNormalizeTests` 绿 |
| 3 | 拉取错误矩阵中文可读、不泄露 key/响应体全文 | ✅ | 探针桩服务：`data[].id`/顶层数组/`models[]`、去重、Bearer 仅带 key 时发送；401/403/500/404/非 JSON/空列表/结构不符/超时/连接拒绝均非 0 + 中文，BODY-MARKER 与 key 不出现在 stdout/stderr（`probe.log`） |
| 4 | 重定向硬化：非 http(s) 拒绝、≤3 跳、字节上限、跨主机不带 Authorization | ✅ | 探针：`file://evilhost/...`（含 hostname，独立钉住 scheme 守卫）等 4 类非法目标首跳拒绝；3 跳混合 301/302/307 成功、第 4 跳未请求即拒；跨主机 `127.0.0.1`→`localhost` 第二跳无 Authorization；>1MiB 拒、重定向+最终累计字节超上限拒；650 模型截 500（`probe.log`） |
| 5 | 检测已有配置：data_dir 优先、preset 与 defaults 回退、无 apiBase 不可填充、has_api_key 布尔、损坏 JSON 报错 | ✅ | 探针 detect 场景 10+：data_dir 优先于 home、home 回退、preset 路径（含 `api_key` 蛇形）、缺 preset 回退 defaults、无 apiBase 回退 home/单源 found=false、损坏 JSON 中文报错且 home 原件不动；任何输出/错误无 key 明文（`probe.log`） |
| 6 | 合并写入保留字段、复用/命名避让与后缀、key 覆盖/保留、备份、幂等、非法 JSON 不覆盖 | ✅ | 探针：新写结构/0600；富配置保留 gateway/channels/transcription/mcp/extras/未知顶层/其他 provider+preset/agents.defaults 其他字段；同 apiBase 复用 provider（尾斜杠归一）、空 key 保留旧 key、非空覆盖；`custom-<host>` 清洗、内置名避让、冲突 -2/-3、preset `default`→`default-2` 与冲突 -2；备份字节等同原文件、同内容二次写 bytes/mtime/备份不变；损坏 JSON 与 4 种错型均 fail-closed 且无临时/备份残留（`probe.log`） |
| 7 | `modelPresets[preset]` 与 `agents.defaults` 引用同一次 `os.replace` 原子写 | ✅ | 探针 spy `os.replace` 恰 1 次且目标为 config、同目录单一 `.config.json.*.tmp` 内已含匹配 preset 与 defaults 引用；并发读线程跨 70 次原子写每次都解析到完整 JSON 且引用存在、无 torn/dangling（`probe.log`） |
| 8 | 所有输出与 argv 不出现 API Key 明文；仅标准库、不 import nanobot | ✅ | 探针全流程输出收集零 secret（`probe.log`）；`--api-key` 参数被拒且不回显；`module-hygiene.log`：AST imports 仅 stdlib（argparse/copy/datetime/http/json/os/re/shutil/socket/stat/sys/tempfile/typing/urllib），`nanobot_imported: false`，`python3 -S` 导入通过 |
| 9 | `test_model_config.py` 全绿、无新增第三方依赖 | ✅ | 隔离 worktree `/Users/ftl/.qa-nanobot-mc01` @ `9d6f94483`：`test_model_config.py` Ran 39 OK（`test_model_config.log`）；webui `test_*.py` Ran 84 OK（`webui-full.log`）；PR 仅 2 个新增文件、无依赖清单改动 |

**证据：** `~/.orca/bots/qa-butler/evidence/install-model-config-01-20261222/`（`probe.log` + `qa_probe.py` 186/0、`test_model_config.log` 39 OK、`webui-full.log` 84 OK、`module-hygiene.log`、`same-host-redirect-risk.log`、`brief.txt`、`pr16.json`/`pr16-threads.json`/`pr16.diff`、`head.txt`）
**遗留风险：** 同 hostname 跨端口重定向仍带 Authorization（`same-host-redirect-risk.log` 复现；票面「跨主机」字面满足，Review 已记 Nit，建议后续按 scheme+host+port 严格隔离）；非法 Location `http://` 被 urllib 解析为当前 URL、靠 3 跳上限在 4 次请求后以中文「重定向次数过多」拒绝而非首跳拒（有界无害）；无 CI checks；02–05 接入（install-stack/TUI/WebUI 服务端）不在本票验收范围。

## Outcome

MR !16 merged by merge-butler at 22d3f2dc; tests: python3.11 -m unittest discover -s packaging/webui/tests -p 'test_model_config.py' 39 OK + -p 'test_*.py' 84 OK (head 9d6f9448 & merge 22d3f2dc)
