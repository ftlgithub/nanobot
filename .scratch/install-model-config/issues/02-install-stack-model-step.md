# 02: 安装编排与驱动接入模型配置（`model` 步骤、参数/环境变量、报告与协议 v1 扩展）

**What to build:** 让 `install-stack.sh` 与 `install-stack-driver.sh` 在安装流程中写入模型配置：新增 CLI 参数 `--model-api-base URL`、`--model-id MODEL`（API Key 只读环境变量 `NANOBOT_MODEL_API_KEY`，不进 argv/日志）；**行数护栏**：`packaging/install-stack.sh` 保持 ≤ 2000 行（当前约 1937 行），`model` 步的检测/拉取/合并写入全部委托 `packaging/webui/model_config.py`，不得在脚本内联 fetch/merge 逻辑，测试加行数与静态结构断言；`init_defaults` 后用共享模块检测已有配置填充默认 `MODEL_API_BASE`/`MODEL_ID`（显式参数优先）；`check_field` 新增 `model_api_base` 与 `model_id` 规则（TUI 与驱动 validate 共用）；`build_steps` 在 `main config` 之后、`gateway` 之前插入 `model` 步（仅选中 main 且可配置时进入；URL 与模型名皆空且无可写已有配置时不进入并记录「未配置模型」；缺少 python3 时不进入并在报告标注）；`detect_model_config`/`run_model_config` 通过 `$SCRIPT_DIR/webui/model_config.py` 调用共享模块写入（失败按普通步骤失败处理，可重试/跳过/中止）；`write_report` 增加「模型配置」段（provider / preset / model / apiBase / 目标配置文件或「未配置模型」，不含 key）；`run_config` 提示文案更新。驱动保持协议 v1：`defaults` 增加 `model_api_base`、`model_id`、`model_source`；`validate` 接受两个模型字段；`plan`/`step` 可出现 id=`model`；`result` 增加 `model:{configured,provider,preset,model,api_base,config_path}`；不新增事件类型、不升版本，旧解码器忽略新增字段不报错。

**Blocked by:** 01

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`、`packaging/webui/tests/fixtures/protocol-v1.jsonl`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-install-stack-model-step

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/18 head `742e938b7`（base `sync/v0.4.2`）

- [x] `--model-api-base` / `--model-id` 与 `NANOBOT_MODEL_API_KEY` 驱动安装写入：生成/更新目标 `config.json` 的 `providers`/`modelPresets`/`agents.defaults`；留空 key 保留已有 `apiKey`，非空 key 写入；写入先备份、内容相同不写（重复安装幂等）。
- [x] 已有配置自动复用：未显式传参时按 `data_dir/config.json` 优先、其次 `~/.nanobot/config.json` 取活跃 provider + model 与 URL；`defaults` 事件体现 `model_api_base`、`model_id`、`model_source`。
- [x] `build_steps` 在 `main config` 后、`gateway` 前加入 `model` 步；未配置模型时不加入且不阻塞后续步骤，报告标注「未配置模型」；模型写入失败时该步为 failed 并遵循现有重试/跳过/中止；无 python3 时跳过并标注。
- [x] `write_report` 新增「模型配置」段（provider/preset/model/apiBase/配置文件或未配置提示），报告与日志不出现 API Key 明文。
- [x] 驱动 `validate` 对 `model_api_base` 非法 URL 返回 `ok=false` 与中文原因，空值合法；`plan`/`step` 含 `model` 步；`result.model` 字段齐全且 `configured=false` 时不含假值。
- [x] 协议 v1 兼容：不新增事件类型、不升版本；`packaging/webui/tests/fixtures/protocol-v1.jsonl` 覆盖新增字段；旧字段与既有驱动测试不回归。
- [x] 结构/行数断言：`packaging/install-stack.sh` 总行数 ≤ 2000 行（超限时把逻辑移入共享模块或独立文件）；`model` 步只通过 `webui/model_config.py` 子命令完成检测/拉取/合并写入，脚本内无内联 HTTP 拉取或 config 合并逻辑（测试/静态扫描断言，失败信息写清如何改）。
- [x] `packaging/tests/install-stack.test.sh` 覆盖：显式参数写入、环境变量 key 不入 argv/日志/stderr、已有配置复用、合并保留既有字段、备份与幂等、非法 URL 校验、未配置不阻塞、报告段、无 python3 降级、TUI/`--yes` 既有非模型输出不回归；全套测试绿，无新依赖。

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

## Review Digest

- 改动面：install-stack.sh:model 步/args/报告、install-stack-driver.sh:defaults/validate/result、fixture（4 文件 +304/−8，非测试 76 行/2 文件，落在声明模块内，无票面文件）
- 结论：APPROVE（建议），无 Blocker；GitHub PR #18 review `6452997353` COMMENTED @ `742e938b7`，0 inline / 0 未解决线程，无 CI
- 风险点：`install-stack.sh` 1995≤2000 行数贴线；API Key 仅环境变量且四路不泄漏；model 步失败走既有 retry/skip/abort
- 建议先测：显式参数+env key 写入/备份/幂等；已有配置复用与 defaults 字段；非法 URL/model 校验；写失败与无 python3 降级；协议 v1 result.model
- 已知未覆盖：仅 `--model-id` 无 URL 且无已有配置时 model 步失败（票面仅约束「皆空」不进入）；`MD_HAS_KEY` 未使用
- 复测：隔离 worktree @ head install-stack 304/0、webui 84 OK、node state 44/44；反证 ×3 承重（禁 model 步→14 红；去字段校验→2 红；去 result.config_path→12 红）
- QA 建议：full（非测试 76 行/2 文件 > T0 ≤30 行，涉及用户 config.json 写入与密钥隔离）

## QA Evidence

- run 1797913205 · head `742e938b7` · 2026-12-22 12:52

**结论：** PASS_WITH_RISK
**范围：** full（`qa-tier.sh suggest` → T1，交接 `- QA: full` 只升不降取 full；3600s 预算，用时约 1700s）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 参数/env key 写入 providers/modelPresets/agents.defaults；空 key 保留、非空写入、先备份、幂等 | ✅ | probe A2/A2b/A3/B1–B5 |
| 2 | 已有配置复用（data_dir 优先 → `~/.nanobot` 回退 → 显式参数优先）与 defaults 三字段 | ✅ | probe C1/C2/C3/C3b |
| 3 | `model` 步在 config 与 gateway 之间；未配置不进入不阻塞；失败走既有重试/跳过/中止；无 python3 降级 | ✅ | probe A6/A6b/D1–D5 |
| 4 | 报告「模型配置」段（provider/preset/model/apiBase/配置文件）+ 四路无 key 明文 | ✅ | probe A5/A4/E3b |
| 5 | validate 非法 URL → ok=false + 中文原因、空值合法、plan/step 含 model、`result.model` 齐全且 configured=false 无假值 | ✅ | probe E-* 12 例 / D2c / E3 |
| 6 | 协议 v1：不新增事件类型、不升版本、fixture 覆盖、旧解码器不报错、既有字段不回归 | ✅ | probe E2a/E2b/E2c/G2 |
| 7 | `install-stack.sh` ≤2000 行；model 步只经 `webui/model_config.py`；无内联 fetch/merge | ✅ | probe F1/F2/F2b/F2c/F2d/F3 |
| 8 | 测试套件绿、无新依赖、TUI/`--yes` 非模型输出不回归 | ✅ | stack 304/0、webui 84 OK、state 44/0、probe G1–G4 |

**证据**（`~/.orca/bots/qa-butler/evidence/qa-nb-iw02-742e938b7/`）：`SUMMARY.md`、`probe-head.log`（自建探针 PASS=77 FAIL=0）、`qa-iw02-probe.sh`、`counterproof.log` + `qa-iw02-counterproof.sh`（反证 ×5 全承重：CP-A 19 红 / CP-B 75 红 / CP-C 10 红 / CP-D 静态断言红 / CP-E base 拒新参数）、`stack-head.log`（304/0）、`webui-head.log`（84 OK）、`state-head.log`（44/0）、`edge-model-id-only.jsonl`、`pr18-meta.json`、`pr18.diff`、`tier-suggest.json`。隔离 worktree `~/.qa-nanobot-iw02-742e938b7` @ head + `~/.qa-nanobot-iw02-base` @ base。

**PR 核对：** #18 OPEN / MERGEABLE / CLEAN，head `742e938b7` 与 `ls-remote` 一致，2 条 COMMENTED review、0 review thread、无 CI checks；与 `origin/sync/v0.4.2` `c0d77c641` merge-tree 无冲突。

**遗留风险：**
- P3 全新安装会留一份 `config.json.bak.<stamp>`（config 步先建最小配置，model 步按规则备份它）。
- P3 新装 `config.json` 权限 0644（config 步创建、model 合并保留原 mode，共享模块 0600 分支在安装路径不生效）→ 同机其他用户可读 apiKey。
- P3 仅 `--model-id` 无 URL 且无已有配置时 model 步进入后失败并中止（票面只约束「皆空」）；建议后续把该组合也归入「未配置模型」。
- P3 `install-stack.sh` 1995/2000 行贴线；`MD_HAS_KEY` 解析后未使用。
- 未覆盖：Kylin 真机 / 真实模型服务端到端（归 06/07 票）；无 CI checks。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full）8/8；独立探针 77/77、反证 ×5 全承重、stack 304/0、webui 84 OK、state 44/0
- 证据：head `742e938b7`；详见上方 `## QA Evidence` 与 `evidence/qa-nb-iw02-742e938b7/SUMMARY.md`
- 风险点：P3 ×2 文件面（安装后残留 `.bak`、`config.json` 0644）；仅 `--model-id` 无 URL 会失败中止；行数 1995/2000 贴线
- 建议先测：merge 后跑 `bash packaging/tests/install-stack.test.sh` + `python3 -m unittest discover -s packaging/webui/tests`；真机/真实模型服务归 07
- 链接：https://github.com/ftlgithub/nanobot/pull/18

## Worker Report

status: done
branch: feat/02-install-stack-model-step @ 742e938b7
mr: https://github.com/ftlgithub/nanobot/pull/18
tests: bash packaging/tests/install-stack.test.sh -> PASS=304 FAIL=0; python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' -> Ran 84 tests OK; node --test packaging/webui/tests/test_state.mjs -> tests 44 pass 44 fail 0
acceptance: 票面勾选项全部覆盖并通过（显式参数/环境变量 key 写入与留空保留、已有配置 data_dir 优先/home 回退复用与 defaults 字段、main config 后 gateway 前 model 步、write_report 模型配置段、validate/plan/step/result.model 与协议 v1 兼容、≤2000 行与无内联 fetch/merge 静态断言、install-stack.test.sh 全场景覆盖）
risks: 无新增依赖；install-stack.sh 为 1995 行贴近 2000 行上限，后续票新增逻辑应继续放共享模块或独立文件；检测/写入用 python3 -B 避免 HOME 缓存写入保持 driver detect/validate 只读；API Key 仅经环境变量由共享模块读取（脚本/驱动不引用该变量名，测试静态+运行时断言无明文）
questions: 无
tdd: 测试入口 bash packaging/tests/install-stack.test.sh + packaging/webui/tests/fixtures/protocol-v1.jsonl；扩展测试后首次运行 8 FAIL（model_parse 布尔值解析崩溃导致 defaults/result.model 为空、显式首跑受既有 fail_once 泄漏影响、abort 竞态、无 python3 断言方式），修复后连续两次 PASS=304 FAIL=0；webui test_*.py 84 OK、node test_state.mjs 44 pass 不回归
design-delta: n/a（票面 Design: n/a）

## Outcome

MR #18 merged at 64d9d737d8f1e85119b4876ad7e80188b5d46bc2 (head 742e938b79f4c421ec63f8ecc7e3369cb60e2d78); tests @ head and merge commit: bash packaging/tests/install-stack.test.sh PASS=304 FAIL=0; python3.11 -m unittest discover -s packaging/webui/tests -p 'test_*.py' Ran 84 OK; node --test packaging/webui/tests/test_state.mjs 44/44 pass. MR note issuecomment-7937818582.
