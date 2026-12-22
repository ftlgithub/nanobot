# 02: 安装编排与驱动接入模型配置（`model` 步骤、参数/环境变量、报告与协议 v1 扩展）

**What to build:** 让 `install-stack.sh` 与 `install-stack-driver.sh` 在安装流程中写入模型配置：新增 CLI 参数 `--model-api-base URL`、`--model-id MODEL`（API Key 只读环境变量 `NANOBOT_MODEL_API_KEY`，不进 argv/日志）；**行数护栏**：`packaging/install-stack.sh` 保持 ≤ 2000 行（当前约 1937 行），`model` 步的检测/拉取/合并写入全部委托 `packaging/webui/model_config.py`，不得在脚本内联 fetch/merge 逻辑，测试加行数与静态结构断言；`init_defaults` 后用共享模块检测已有配置填充默认 `MODEL_API_BASE`/`MODEL_ID`（显式参数优先）；`check_field` 新增 `model_api_base` 与 `model_id` 规则（TUI 与驱动 validate 共用）；`build_steps` 在 `main config` 之后、`gateway` 之前插入 `model` 步（仅选中 main 且可配置时进入；URL 与模型名皆空且无可写已有配置时不进入并记录「未配置模型」；缺少 python3 时不进入并在报告标注）；`detect_model_config`/`run_model_config` 通过 `$SCRIPT_DIR/webui/model_config.py` 调用共享模块写入（失败按普通步骤失败处理，可重试/跳过/中止）；`write_report` 增加「模型配置」段（provider / preset / model / apiBase / 目标配置文件或「未配置模型」，不含 key）；`run_config` 提示文案更新。驱动保持协议 v1：`defaults` 增加 `model_api_base`、`model_id`、`model_source`；`validate` 接受两个模型字段；`plan`/`step` 可出现 id=`model`；`result` 增加 `model:{configured,provider,preset,model,api_base,config_path}`；不新增事件类型、不升版本，旧解码器忽略新增字段不报错。

**Blocked by:** 01

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`、`packaging/webui/tests/fixtures/protocol-v1.jsonl`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-install-stack-model-step

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `--model-api-base` / `--model-id` 与 `NANOBOT_MODEL_API_KEY` 驱动安装写入：生成/更新目标 `config.json` 的 `providers`/`modelPresets`/`agents.defaults`；留空 key 保留已有 `apiKey`，非空 key 写入；写入先备份、内容相同不写（重复安装幂等）。
- [ ] 已有配置自动复用：未显式传参时按 `data_dir/config.json` 优先、其次 `~/.nanobot/config.json` 取活跃 provider + model 与 URL；`defaults` 事件体现 `model_api_base`、`model_id`、`model_source`。
- [ ] `build_steps` 在 `main config` 后、`gateway` 前加入 `model` 步；未配置模型时不加入且不阻塞后续步骤，报告标注「未配置模型」；模型写入失败时该步为 failed 并遵循现有重试/跳过/中止；无 python3 时跳过并标注。
- [ ] `write_report` 新增「模型配置」段（provider/preset/model/apiBase/配置文件或未配置提示），报告与日志不出现 API Key 明文。
- [ ] 驱动 `validate` 对 `model_api_base` 非法 URL 返回 `ok=false` 与中文原因，空值合法；`plan`/`step` 含 `model` 步；`result.model` 字段齐全且 `configured=false` 时不含假值。
- [ ] 协议 v1 兼容：不新增事件类型、不升版本；`packaging/webui/tests/fixtures/protocol-v1.jsonl` 覆盖新增字段；旧字段与既有驱动测试不回归。
- [ ] 结构/行数断言：`packaging/install-stack.sh` 总行数 ≤ 2000 行（超限时把逻辑移入共享模块或独立文件）；`model` 步只通过 `webui/model_config.py` 子命令完成检测/拉取/合并写入，脚本内无内联 HTTP 拉取或 config 合并逻辑（测试/静态扫描断言，失败信息写清如何改）。
- [ ] `packaging/tests/install-stack.test.sh` 覆盖：显式参数写入、环境变量 key 不入 argv/日志/stderr、已有配置复用、合并保留既有字段、备份与幂等、非法 URL 校验、未配置不阻塞、报告段、无 python3 降级、TUI/`--yes` 既有非模型输出不回归；全套测试绿，无新依赖。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- TUI 交互式模型配置屏幕与密码输入（03）。
- WebUI 服务端 API 与前端卡片（04、05）。
- 文档与交付包刷新（06）。
- 修改 `run_config` 生成最小配置的语义（仍仅在无 `config.json` 时创建）。

## 风险

- `install-stack.sh` 已近 2000 行（约 1937 行）：本票新增代码必须极薄，检测/拉取/合并全部委托共享模块，并加 ≤ 2000 行与无内联 fetch/merge 的测试断言，避免破退化线。
- 密钥传递：确保 `NANOBOT_MODEL_API_KEY` 不进入 argv、日志、报告与 `driver_emit` 任何事件；测试显式断言。
- 协议扩展需保持 v1 解码器向后兼容（旧服务端只提取已知字段），金样本同步更新。

## 交接

（由接手 Bot 填写）
