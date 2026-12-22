# 06: 文档同步与交付包重出（含 `webui/model_config.py`）

**What to build:** 把模型配置功能同步到文档与交付构建：更新《INSTALL-WEBUI-WIZARD.zh-CN.md》（§4.3 参数页模型配置卡、§4.5/§4.7 摘要/结果模型展示、§7 TUI 对应模型屏、§10 驱动协议 v1 新增字段与 `model` 步/`result.model`）、《测试验收指南.zh-CN.md》（5 分钟 WebUI 流程与验收表加入模型配置、失败回退与未配置标注）、《交付说明.md》（目录结构加 `webui/model_config.py` 与模型配置说明）、《CONFIG-STACK.zh-CN.md》（§4.4 安装器写入的模型配置等价 JSON 与命名规则）、《INSTALL-STACK.zh-CN.md》/《INSTALL-WIZARD.zh-CN.md》（TUI 模型屏、`--model-api-base`/`--model-id` 与 `NANOBOT_MODEL_API_KEY`）；`packaging/build-delivery.sh` 的 `required_files`、源文件检查与复制逻辑加入 `webui/model_config.py` 与 `install-stack-model-ui.sh`（TUI 模型屏模块，03 依据 spec §行数护栏移入的独立 sourced 文件，缺它交付包内 TUI 模型屏会降级为「不可用」）；`packaging/tests/delivery.test.sh` 断言交付目录含这两个文件、文档与仓库同步、`SHA256SUMS` 校验通过、无内部痕迹。在本地重跑 `packaging/build-delivery.sh` 刷新交付目录（脚本/WebUI/文档与校验和）并重出 `nanobot-delivery-v0.4.2.tar.gz` 与 `.sha256`（产物被 gitignore，不提交，记录校验结果）。

**Blocked by:** 03、05

**Surface:** backend

**Design:** n/a

**模块:** `packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/docs/测试验收指南.zh-CN.md`、`packaging/docs/交付说明.md`、`packaging/docs/CONFIG-STACK.zh-CN.md`、`packaging/docs/INSTALL-STACK.zh-CN.md`、`packaging/docs/INSTALL-WIZARD.zh-CN.md`、`packaging/build-delivery.sh`、`packaging/tests/delivery.test.sh`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/06-docs-and-delivery

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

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

## 交接

（由接手 Bot 填写）
