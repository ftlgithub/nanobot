# 07: 端到端验收（安装 + 扩展配置后网关直接用所选模型对话）

**What to build:** 用重出的交付包做可重复的端到端验收：在隔离临时目录/端口启动本地 OpenAI 兼容模型桩服务（提供 `/v1/models` 与对话接口），通过 WebUI 与 TUI 两条路径各完成一次安装（含主程序与 extras 扩展配置；TUI 走非交互或桩交互），断言 (1) 目标 `config.json` 写入了所选 provider/preset/`agents.defaults` 且保留 gateway/websocket/transcription/MCP/extras 等既有字段；(2) 网关启动后直接使用所选模型（对网关发起一次对话或按网关配置解析结果验证命中桩模型，不再使用默认 `anthropic/claude-opus-4-5`）；(3) 已有模型配置时自动填充复用、重复安装幂等不产生新备份；(4) 无网络/拉取失败时手填模型或暂不配置可完成安装，结果页与报告正确标注「未配置模型」或所选模型；(5) 结果页/Markdown 报告显示所选 provider/model 且全程不泄露 API Key。把这些检查落成可重复运行的脚本/测试并记录验收证据。

**Blocked by:** 06

**Surface:** backend

**Design:** n/a

**模块:** `packaging/tests/model-e2e.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-e2e-model-ready

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/26

- [x] 新增可重复运行的端到端验收脚本 `packaging/tests/model-e2e.test.sh`（不依赖外网、不碰真实 PM2/systemd；用本地桩模型服务、临时 HOME/数据目录与交付包/仓库脚本），全绿且退出码可判定。
- [x] 场景 A（WebUI 路径）：检测 → 参数页模型配置（填桩服务 URL、获取列表、改选模型、填 key）→ 安装 → 目标 `config.json` 的 `providers`/`modelPresets`/`agents.defaults` 正确，既有 `gateway`/`channels.websocket`/extras 字段保留；结果页与报告显示所选 provider/model；key 不出现在页面响应、日志、报告与 argv。
- [x] 场景 B（TUI 路径）：非交互/桩交互完成模型配置与安装，写入结果与 WebUI 路径一致（同一共享模块），摘要/报告体现模型。
- [x] 场景 C（已有配置复用与幂等）：预置含模型配置与其它字段的 `config.json`，自动填充 URL 与默认模型、改选覆盖 provider/model 且保留其它字段；再次安装相同选择不写文件、不新增备份。
- [x] 场景 D（回退）：模型服务不可达时手填模型可写入；选择暂不配置时安装完成且结果/报告标注「未配置模型」，不阻塞其它步骤。
- [x] 场景 E（网关直接可用）：启动网关（或按网关实际配置加载流程）确认默认模型解析为所选 provider/model 并成功调用桩模型完成一次对话；断言未使用 `anthropic/claude-opus-4-5`。
- [x] 在交付目录（由 06 重出的 `nanobot-delivery-v0.4.2/`）上跑通上述至少 A/B/E 关键路径，记录执行命令与结果摘要；不提交交付产物。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 修复 01–06 之外的代码；若发现缺陷，回到对应票或开新票处理。
- 真实 GPU/TTS/ASR 模型推理与真实厂商模型服务（用本地桩服务替代，可选真机手工复验另记）。
- 修改安装器产品逻辑或文档（属于 01–06）。

## 风险

- 完整安装主包/extras 较重且依赖交付产物：E2E 脚本应支持用最小配置/桩环境跑通网关模型加载路径，避免每次测试解压大包；交付包关键路径单独记录手工/脚本证据。
- 网关启动方式（PM2/手工）与端口占用可能影响测试隔离：使用临时端口与临时数据目录，清理子进程。
- 验收依赖 06 重出的交付包；若交付目录在本地不存在，需先按 06 重出或说明跳过交付路径仅跑仓库路径（不得静默跳过）。

## Review Digest
- 改动面：packaging/tests/model-e2e.test.sh（1 文件 +842，全在声明模块，无票面文件）
- 风险点：E 场景真实网关进程未读配置选模型（桩 shim + 真实 loader 交叉验证）；`--delivery` 主包/extras 为桩 tarball
- 建议先测：`NANOBOT_E2E_PYTHON=<py3.11+ 带依赖> bash packaging/tests/model-e2e.test.sh`；`--delivery <06 交付目录>`；`bash packaging/tests/install-stack.test.sh`
- 已验：A–E 7/7 验收逐条核对；隔离 worktree repo 51/51、`--delivery` 51/51、install-stack 344/0；反证 ×3 承重（禁 model 步 19 红 / 泄露 key A/B 3 红 / 破幂等 C 1 红）
- 已知未覆盖：真实网关进程对话、真实主包/extras 包体解压（按票面风险允许桩环境；06/`delivery.test.sh` 与真机 QA 兜底）
- QA 建议：full（842 行端到端验收覆盖 WebUI/TUI/网关/交付目录与密钥泄漏面）

## QA Evidence

- run 1 · head `877e72092` · 2026-12-22 16:52
**结论：** PASS_WITH_RISK（7/7）
**范围：** full
**档位：** `qa-tier.sh suggest` T1（review_suggest=full）→ 交接 `QA: full`，只升不降取 full；预算 3600s，elapsed 286s

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 可重复脚本、不依赖外网/真 PM2/systemd、退出码可判定 | ✅ | repo 51/0 两次、无 venv 49/0/1SKIP、坏参数 rc2（`e2e-repo*.log`） |
| 2 | A WebUI 全链路 + config 合并 + 结果/报告 + key 不泄漏 | ✅ 18/18 | `e2e-repo.log`、`independent-inspect.log` |
| 3 | B TUI 写入与 WebUI 同子树 | ✅ 8/8 | `e2e-repo.log`（compare_model，忽略 apiKey） |
| 4 | C 复用、改选覆盖、重跑幂等不加备份 | ✅ 10/10 | `e2e-repo.log`（cmp+inode+备份计数） |
| 5 | D 不可达手填 / 暂不配置标注 | ✅ 9/9 | `e2e-repo.log` |
| 6 | E 默认模型解析为所选并完成对话、非 anthropic | ✅ 5/5 | `e2e-repo.log`（真实 `load_config` 交叉验证） |
| 7 | 06 交付目录上跑通 A/B/E | ✅ | `e2e-delivery.log` 51/0；`delivery-compare.txt` 脚本与 head 逐字节同 |

- 合并：`git merge-tree` 与真实合并树同为 `c64892f9d`（merge `f5f633b1f`），合并树跑 51/0；PR REST 回读 OPEN/MERGEABLE/CLEAN/changed_files=1
- 反证 ×5 全承重：CP1 去 defaults.model 4 红｜CP2 禁 model 步 14 红｜CP3 key 进日志 8 红｜CP4 破幂等 1 红｜CP5 交付副本禁 model 步 13 红
- 独立回读：config 保留 gateway/websocket/transcription/tools+extras；key 仅在 `providers.apiKey`/env/桩请求日志，argv 无；结果态与报告显示 provider/preset/model
- **遗留风险：** E 用 config 契约 + 真实 loader，未起真实网关进程（票面允许）；`--delivery` 主包/extras 为桩 tarball；结果页断言基于 `/api/state` 非 DOM；`mktemp` 固定 `/tmp`、PATH 收窄；review 遗留 3 个旧 `/tmp/model-e2e-*`（本轮 5 跑均清理）
- 证据目录：`evidence/qa-nb-imc07-877e72092/`（SUMMARY/各场景日志/CP1–5/独立回读/pr26.json/merge-check/delivery-compare）

## 交接

- 阶段：merge → done
- MR：https://github.com/ftlgithub/nanobot/pull/26（head `877e72092`，base `sync/v0.4.2` 1e39650f0）；OPEN / MERGEABLE / CLEAN，0 未解决线程，无 CI
- 结论：PASS_WITH_RISK (full) 7/7，建议合并（树 `c64892f9d`）
- 不回归：`bash packaging/tests/install-stack.test.sh` PASS=344 FAIL=0（head 独立 worktree）
- 证据：`evidence/qa-nb-imc07-877e72092/SUMMARY.md`
- QA: full

## Worker Report

status: succeeded — 新增 packaging/tests/model-e2e.test.sh，A–E 场景全绿，已提交并开 PR
branch: feat/07-e2e-model-ready (commit 877e72092)
mr: https://github.com/ftlgithub/nanobot/pull/26
tests: NANOBOT_E2E_PYTHON=<py3.13 带依赖> bash packaging/tests/model-e2e.test.sh → PASS=51 FAIL=0 SKIP=0；同一脚本 --delivery <06 交付目录> → PASS=51 FAIL=0 SKIP=0；无 3.11+ 依赖环境默认跑 → PASS=49 FAIL=0 SKIP=1（仅真实 loader 交叉验证显式 SKIP）；bash packaging/tests/install-stack.test.sh → PASS=344 FAIL=0（连跑 3 次一致）
acceptance: A WebUI 真实安装向导服务端→detect/fetch/改选 qwen3-32b/填 key→安装 main+extras，config 合并正确且保留 gateway/websocket/transcription/tools 字段，结果态与 /api/report+Markdown 显示 provider/model，key 不在页面响应、/api/log、服务端日志、安装日志、报告、argv（仅子进程 env）；B TUI --yes 写出与 A 相同的 providers/modelPresets/agents.defaults（忽略 key 值比较），摘要/报告含模型，key 不泄漏；C detect 自动回填 URL/默认模型且不打印已有 key，改选覆盖且保留原 provider/key/其它字段，相同选择重跑 inode 不变、无新备份；D 不可达服务 fetch 报中文连接失败，手填 manual-model 仍写入，暂不配置安装完成且报告/摘要标注未配置模型；E 真实 load_config+resolve_preset+get_provider_* 解析为 custom-127-0-0-1/qwen3-32b（非 anthropic/claude-opus-4-5）并完成桩 /v1/chat/completions 对话，网关步骤 --config 指向该文件
risks: 本 worktree 无 06 交付目录，验收用 06 worktree 的 nanobot-delivery-v0.4.2 的脚本/WebUI/model_config 代码 + 桩主包/extras 包（按票面风险说明避免解压 100MB+ 包，未提交交付产物），真实包体完整性依赖 06/delivery.test.sh；E 真实 loader 交叉验证需 NANOBOT_E2E_PYTHON 指向 3.11+ 且装好依赖的解释器，缺失时显式 SKIP（FAIL 仍决定退出码）；install-stack.test.sh 的 macOS 端口检测用例在个别运行中出现过 2 个既有的环境相关失败，随后连跑 3 次均 PASS=344 FAIL=0
questions: 无
tdd: seam = 真实 CLI/HTTP 行为（webui server 的 /api/model-config/detect|fetch、/api/form、/api/validate、/api/task、/api/state、/api/report；install-stack.sh --yes；model_config.py detect/fetch CLI；真实 nanobot.config.loader + 桩 /v1/chat/completions）。首跑红点：(1) repo 模式复制 install-stack 根目录下不存在的 start-installer-webui.sh 导致 WebUI 起不来（实际在 webui/ 下）；(2) B 摘要断言把用户输入的带尾斜杠 URL 当成报告里规范化后的 apiBase，grep 不匹配；(3) E 真实 loader 调用把 str 传给 load_config（需 Path），且预置 config 用了 schema 不接受的顶层 mcp/extras/customTop（应写 tools.mcpServers）。逐项定位后修复，最终 repo 51/51、交付目录 51/51 全绿（无 SKIP）
design-delta: n/a（票面 Design = n/a；本票仅新增测试脚本，无 UI/视觉改动）

## Outcome

MR !26 merged by merge-butler at d82cb5e; tests: bash packaging/tests/install-stack.test.sh PASS
