# 07: 端到端验收（安装 + 扩展配置后网关直接用所选模型对话）

**What to build:** 用重出的交付包做可重复的端到端验收：在隔离临时目录/端口启动本地 OpenAI 兼容模型桩服务（提供 `/v1/models` 与对话接口），通过 WebUI 与 TUI 两条路径各完成一次安装（含主程序与 extras 扩展配置；TUI 走非交互或桩交互），断言 (1) 目标 `config.json` 写入了所选 provider/preset/`agents.defaults` 且保留 gateway/websocket/transcription/MCP/extras 等既有字段；(2) 网关启动后直接使用所选模型（对网关发起一次对话或按网关配置解析结果验证命中桩模型，不再使用默认 `anthropic/claude-opus-4-5`）；(3) 已有模型配置时自动填充复用、重复安装幂等不产生新备份；(4) 无网络/拉取失败时手填模型或暂不配置可完成安装，结果页与报告正确标注「未配置模型」或所选模型；(5) 结果页/Markdown 报告显示所选 provider/model 且全程不泄露 API Key。把这些检查落成可重复运行的脚本/测试并记录验收证据。

**Blocked by:** 06

**Surface:** backend

**Design:** n/a

**模块:** `packaging/tests/model-e2e.test.sh`

**Worktree:**

> 🔵
**Status:** ready-for-agent

**MR:**

- [ ] 新增可重复运行的端到端验收脚本 `packaging/tests/model-e2e.test.sh`（不依赖外网、不碰真实 PM2/systemd；用本地桩模型服务、临时 HOME/数据目录与交付包/仓库脚本），全绿且退出码可判定。
- [ ] 场景 A（WebUI 路径）：检测 → 参数页模型配置（填桩服务 URL、获取列表、改选模型、填 key）→ 安装 → 目标 `config.json` 的 `providers`/`modelPresets`/`agents.defaults` 正确，既有 `gateway`/`channels.websocket`/extras 字段保留；结果页与报告显示所选 provider/model；key 不出现在页面响应、日志、报告与 argv。
- [ ] 场景 B（TUI 路径）：非交互/桩交互完成模型配置与安装，写入结果与 WebUI 路径一致（同一共享模块），摘要/报告体现模型。
- [ ] 场景 C（已有配置复用与幂等）：预置含模型配置与其它字段的 `config.json`，自动填充 URL 与默认模型、改选覆盖 provider/model 且保留其它字段；再次安装相同选择不写文件、不新增备份。
- [ ] 场景 D（回退）：模型服务不可达时手填模型可写入；选择暂不配置时安装完成且结果/报告标注「未配置模型」，不阻塞其它步骤。
- [ ] 场景 E（网关直接可用）：启动网关（或按网关实际配置加载流程）确认默认模型解析为所选 provider/model 并成功调用桩模型完成一次对话；断言未使用 `anthropic/claude-opus-4-5`。
- [ ] 在交付目录（由 06 重出的 `nanobot-delivery-v0.4.2/`）上跑通上述至少 A/B/E 关键路径，记录执行命令与结果摘要；不提交交付产物。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 修复 01–06 之外的代码；若发现缺陷，回到对应票或开新票处理。
- 真实 GPU/TTS/ASR 模型推理与真实厂商模型服务（用本地桩服务替代，可选真机手工复验另记）。
- 修改安装器产品逻辑或文档（属于 01–06）。

## 风险

- 完整安装主包/extras 较重且依赖交付产物：E2E 脚本应支持用最小配置/桩环境跑通网关模型加载路径，避免每次测试解压大包；交付包关键路径单独记录手工/脚本证据。
- 网关启动方式（PM2/手工）与端口占用可能影响测试隔离：使用临时端口与临时数据目录，清理子进程。
- 验收依赖 06 重出的交付包；若交付目录在本地不存在，需先按 06 重出或说明跳过交付路径仅跑仓库路径（不得静默跳过）。

## 交接

（由接手 Bot 填写）
