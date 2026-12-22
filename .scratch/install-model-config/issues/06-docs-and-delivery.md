# 06: 文档同步与交付包重出（含 `webui/model_config.py`）

**What to build:** 把模型配置功能同步到文档与交付构建：更新《INSTALL-WEBUI-WIZARD.zh-CN.md》（§4.3 参数页模型配置卡、§4.5/§4.7 摘要/结果模型展示、§7 TUI 对应模型屏、§10 驱动协议 v1 新增字段与 `model` 步/`result.model`）、《测试验收指南.zh-CN.md》（5 分钟 WebUI 流程与验收表加入模型配置、失败回退与未配置标注）、《交付说明.md》（目录结构加 `webui/model_config.py` 与模型配置说明）、《CONFIG-STACK.zh-CN.md》（§4.4 安装器写入的模型配置等价 JSON 与命名规则）、《INSTALL-STACK.zh-CN.md》/《INSTALL-WIZARD.zh-CN.md》（TUI 模型屏、`--model-api-base`/`--model-id` 与 `NANOBOT_MODEL_API_KEY`）；`packaging/build-delivery.sh` 的 `required_files`、源文件检查与复制逻辑加入 `webui/model_config.py` 与 `install-stack-model-ui.sh`（TUI 模型屏模块，03 依据 spec §行数护栏移入的独立 sourced 文件，缺它交付包内 TUI 模型屏会降级为「不可用」）；`packaging/tests/delivery.test.sh` 断言交付目录含这两个文件、文档与仓库同步、`SHA256SUMS` 校验通过、无内部痕迹。在本地重跑 `packaging/build-delivery.sh` 刷新交付目录（脚本/WebUI/文档与校验和）并重出 `nanobot-delivery-v0.4.2.tar.gz` 与 `.sha256`（产物被 gitignore，不提交，记录校验结果）。

**Blocked by:** 03、05

**Surface:** backend

**Design:** n/a

**模块:** `packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/docs/测试验收指南.zh-CN.md`、`packaging/docs/交付说明.md`、`packaging/docs/CONFIG-STACK.zh-CN.md`、`packaging/docs/INSTALL-STACK.zh-CN.md`、`packaging/docs/INSTALL-WIZARD.zh-CN.md`、`packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-docs-and-delivery

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/25（head `a622b7ef7`，base `sync/v0.4.2`，OPEN/MERGEABLE/CLEAN，review threads 0）

- [ ] 六份文档均更新到位：模型配置步骤与字段、错误回退（手填/暂不配置/未配置标注）、TUI 对应、`--model-api-base`/`--model-id`/`NANOBOT_MODEL_API_KEY`、驱动协议 v1 扩展（`defaults` 新字段、`model` 步、`result.model`）、交付目录含 `webui/model_config.py`；文档不出现真实 API Key。
- [ ] `packaging/build-delivery.sh` 将 `packaging/webui/model_config.py` 复制到交付目录 `webui/model_config.py`，并将 `packaging/install-stack-model-ui.sh` 复制到交付根 `install-stack-model-ui.sh`；两者都进源文件检查、必需文件清单与 `SHA256SUMS` 重算。
- [ ] `packaging/tests/delivery.test.sh` 断言新文件（`webui/model_config.py`、`install-stack-model-ui.sh`）在交付文件集与校验中，且文档同步检查通过；全套测试绿。
- [ ] 本地重跑 `packaging/build-delivery.sh` 成功刷新交付目录，`packaging/build-delivery.sh --check` 通过，`nanobot-delivery-v0.4.2.tar.gz` 与 `.sha256` 重新生成并自校验通过（记录路径与校验输出；产物不入库）。
- [ ] 交付目录内 `install-stack.sh` 可通过 `<delivery>/webui/model_config.py` 正常调用共享模块（冒烟：`--driver --action detect` 或等价检查不报缺文件），且 TUI 模型屏可加载 `<delivery>/install-stack-model-ui.sh`（不再走「模型配置不可用」降级分支）。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 重新打包 `main/`、`voice/` 内的大体积安装产物（仅保留既有产物并刷新脚本/WebUI/文档/校验和）。
- 提交 `packaging/build/` 或 `*.tar.gz`（被 gitignore）。
- 端到端安装与对话验证（07）。
- 新增文档体系或改写无关章节。

## 风险

- 交付目录与仓库的相对路径不同：`install-stack.sh` 调用共享模块必须同时兼容仓库（`packaging/webui/model_config.py`）与交付根（`webui/model_config.py`）。
- 交付测试会检查文档同步与无内部痕迹（如 `.scratch`、内部路径），更新文档时避免引入内部引用。
- 重出 tar.gz 体积大、耗时长，注意磁盘空间并在完成后核对 `.sha256`。

## Review Digest
- 改动面：六份交付文档 + `packaging/build-delivery.sh` + `packaging/tests/delivery.test.sh`，PR #25 head `a622b7ef7`（8 文件 +107/−9，全在声明模块）
- 建议结论：APPROVE（建议），review `6455075780` COMMENTED @ `a622b7ef7`；5/5 验收逐条通过、无 Blocker、0 未解决线程、MERGEABLE/CLEAN、无 CI
- 风险点：票面 5 条复选框未勾；`delivery.test.sh` 关键词断言较松（六份文档另有 `cmp -s` 源同步）；共享 checkout `packaging/build/` 为旧产物，重出包在 dev worktree
- 建议先测：`build-delivery.sh --check` + 交付目录 `install-stack.sh --driver --action detect` 与 `webui/model_config.py detect`；QA/07 取 dev worktree 重出包或自行重建
- 已知未覆盖：真机交付包端到端安装与 TUI 点按（归 07）
- 复测：独立 worktree `delivery.test.sh` PASS=33 FAIL=0、`install-stack.test.sh` PASS=344 FAIL=0；反证 ×1 承重（删 `install-stack-model-ui.sh` 复制行 → delivery 恰 3 红）
- QA 建议：full（非测试 8 文件 +99/−9，交付包重出面）

## 交接

- 阶段：review → qa
- 2026-12-23 收口（dev-butler）：worker `ctx_ed91f7d7487f`（open-design/deepseek-v4.1-flash）完成，PR #25 head `a622b7ef7`。
- 范围：六份交付文档补齐模型配置（步骤/字段/回退/未配置标注/TUI/`--model-api-base`/`--model-id`/`NANOBOT_MODEL_API_KEY`/驱动 v1 只增字段、`model` 步、`result.model`）；`packaging/build-delivery.sh` 把 `packaging/webui/model_config.py` → 交付 `webui/model_config.py`、`packaging/install-stack-model-ui.sh` → 交付根，并纳入源检查/必需清单/权限/`SHA256SUMS`；`packaging/tests/delivery.test.sh` 断言这两份文件、清单覆盖、文档同步与无内部痕迹。
- 测试（worker 自报）：`packaging/tests/install-stack.test.sh` PASS=344 FAIL=0；`packaging/tests/delivery.test.sh` PASS=33 FAIL=0；`packaging/build-delivery.sh --check` 通过（顶层 34 文件、main/ 3、voice/ 3）。
- 交付包已本地重出（未入库）：`nanobot-delivery-v0.4.2.tar.gz` 8,882,529,062 bytes，sha256 `f38060bda3045e8b95832a8e7d7040a1e6c051879dc50fd3f79a5b9554a74bc7`，自校验 OK；交付目录冒烟 `--driver --action detect` rc=0、validate 两字段 ok、`webui/model_config.py` 可调用、sourced 后 TUI 模型屏函数存在。
- 待评审/验收：文档措辞与交付清单由 review 确认；真机交付包端到端安装与 TUI 点按由 07 覆盖（07 依赖本票）。
- 备注：`packaging/build/` 与 `*.tar.gz` 被 gitignore，未提交；04 的文档断言依赖关键词（模型配置/custom-<host>/未配置模型），后续改文案需同步测试。
- QA: full

## Worker Report

- status: done（文档、交付构建、测试与交付包重出完成；PR #25 待评审）
- branch: feat/06-docs-and-delivery @ a622b7ef7（已 push，MR https://github.com/ftlgithub/nanobot/pull/25，base sync/v0.4.2）
- mr: https://github.com/ftlgithub/nanobot/pull/25
- tests: bash packaging/tests/install-stack.test.sh -> PASS=344 FAIL=0；bash packaging/tests/delivery.test.sh -> PASS=33 FAIL=0；packaging/build-delivery.sh --check 通过（34 个顶层文件、main/ 3、voice/ 3）
- acceptance: 六份文档均补齐模型配置步骤/字段/失败回退（手填/暂不配置/未配置标注）/TUI 对应/--model-api-base/--model-id/NANOBOT_MODEL_API_KEY/驱动 v1 只增字段与 model 步/result.model，且无真实 key；build-delivery.sh 将 webui/model_config.py 与 install-stack-model-ui.sh 纳入源检查、必需清单、复制、权限与 SHA256SUMS；delivery.test.sh 断言两文件、清单覆盖、文档同步与无内部痕迹；交付目录已重建并 --check 通过，nanobot-delivery-v0.4.2.tar.gz 重出 8,882,529,062 bytes，sha256 f38060bda3045e8b95832a8e7d7040a1e6c051879dc50fd3f79a5b9554a74bc7，自校验 OK 且 tar 内含两新文件；交付目录 driver detect rc=0、defaults 含 model 字段、validate 两字段 ok、model_config.py 可直接调用、sourced 后 screen_model/ui_passwordbox 均存在
- risks: 1) delivery.test.sh 文档断言依赖具体关键词（模型配置/custom-<host>/未配置模型），后续改文案需同步；2) 交付包体积约 8.9 GB，重建耗时约 5 分钟，本机 packaging/build 产物未提交；3) TUI 模型屏真机点按仍属既有 P3 风险，本票只做冒烟与文件装载验证；4) 文档中示例 URL 用 10.0.0.10 占位，现场需替换
- questions: 无（请评审确认文档措辞与交付清单；如需补真机交付包端到端安装由 07 覆盖）
- tdd: 入口 packaging/tests/delivery.test.sh（交付包 seam）+ packaging/tests/install-stack.test.sh（安装脚本 seam）；先加 3 条断言 -> FAIL=3（交付目录缺 webui/model_config.py 与 install-stack-model-ui.sh、顶层清单未覆盖、文档无模型配置）；改 build-delivery.sh 复制/清单/权限后 FAIL=1（仅文档），补齐六份文档后 PASS=33 FAIL=0；install-stack 全量 PASS=344 FAIL=0
- design-delta: n/a（票面 Design 为 n/a）
