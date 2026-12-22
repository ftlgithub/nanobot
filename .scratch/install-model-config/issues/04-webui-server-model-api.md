# 04: WebUI 服务端模型配置 API（detect / fetch、字段白名单与密钥隔离）

**What to build:** 为 WebUI 服务端增加模型配置能力：表单字段允许列表新增 `model_api_base`、`model_id`（走 `/api/form`、`/api/validate` 与安装 argv）；`model_api_key` 只保存在服务端会话内存 secret，不进 `/api/state` 快照、不落盘、不进日志与 argv，启动安装子进程时通过环境变量 `NANOBOT_MODEL_API_KEY` 传递；新增 `POST /api/model-config/detect`（body `{data_dir}`，校验绝对路径、拒绝 `..`/NUL，调用共享模块检测已有配置并用已有 key 拉取模型列表，返回 `found/source/api_base/provider/preset/model/has_api_key/models/selected/status/message`，不回传 key）与 `POST /api/model-config/fetch`（body `{api_base, api_key?}`，可复用会话已有 key 或检测到的已有 key，返回 `models/selected/status/message` 并在服务端记录模型列表/状态以支持刷新恢复）；`/api/state` 增加 `model` 对象（`api_base/provider/preset/model/has_api_key/source/models/selected/status/message/existing_model`），`form` 不含 key；结果快照增加 `result.model`；两个新接口需会话与既有 Origin/Host/Content-Type 校验，错误为中文可读且不泄露 key/响应体；**请求体脱敏**：`detect`/`fetch` 请求体（含 `api_key` 或服务端复用的已有 key）不得进入任何日志（请求日志、服务端日志、stderr、异常/错误文案）、`/api/state`、页面 DOM、报告或会话快照，日志只记路由与状态码/错误类别；fetch 经共享模块的重定向硬化（仅 http/https、≤3 跳、限响应字节）在 API 层映射为中文状态；CSP 与安全响应头不变。

**Blocked by:** 01、02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/server/http.py`、`packaging/webui/server/state.py`、`packaging/webui/server/task.py`、`packaging/webui/tests/test_http.py`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-webui-server-model-api

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `POST /api/model-config/detect`：对合法绝对 `data_dir` 返回检测结果与自动拉取的模型列表/默认选中；已有配置优先 `data_dir/config.json` 其次 `~/.nanobot/config.json`；非法路径（相对、含 `..`、NUL）返回 400 中文错误；未授权/跨站请求按既有规则拒绝。
- [ ] `POST /api/model-config/fetch`：按 `api_base` 与可选 `api_key` 拉取模型列表；未传 key 时可复用会话内已保存 key 或检测到的已有 provider key；返回 `models/selected/status/message`；各类失败（URL 非法、连接失败、超时、重定向到非 http(s)/超过 3 跳/响应体超限、401/403、非 2xx、非 JSON、空列表）映射中文状态且不泄露 key。
- [ ] 请求体脱敏测试：`detect`/`fetch` 请求体含 `api_key`（含复用已有 key 场景）时，成功与失败路径下该 key 均不出现在请求日志、服务端日志、stderr、错误响应/文案、`/api/state`、报告或任务快照中（断言捕获的日志文件与响应体）。
- [ ] 表单字段白名单支持 `model_api_base`、`model_id`；`/api/validate` 透传模型字段校验；安装任务 argv 带 `--model-api-base`/`--model-id`，`model_api_key` 只经子进程环境变量 `NANOBOT_MODEL_API_KEY` 传递。
- [ ] 密钥隔离：`/api/state` 响应、任务快照、日志、请求日志、错误响应与 argv 中均无 key 明文（只有 `has_api_key` 布尔或已配置提示）；刷新页面后 URL/模型列表/已选模型/状态从服务端恢复，key 不恢复显示。
- [ ] 结果解码与快照包含 `result.model`（`configured/provider/preset/model/api_base/config_path`），缺失时安全降级。
- [ ] 保留既有 CSP 与安全响应头、静态资源路径守卫与所有现有测试；`packaging/webui/tests/test_http.py` 新增用例覆盖 detect/fetch/校验/密钥隔离/刷新恢复/错误路径，全绿且无新依赖。

**Part of:** `.scratch/install-model-config/spec.md`

## Out of Scope

- 前端卡片与渲染（05）。
- 共享模块内部实现（01）与安装脚本/驱动逻辑（02）。
- 修改鉴权模型、HTTPS、多用户会话。
- 在产品 WebUI 中暴露该 API。

## 风险

- 密钥隔离是信任边界：服务端需明确区分「可持久化/可回显字段」与「仅内存 secret」，`detect`/`fetch` 请求体不得进任何日志/回显/错误文本；测试要断言响应/快照/日志/stderr/argv 都不含 key 且子进程环境含 key。
- `/api/model-config/detect` 与 `/fetch` 会发起对外 HTTP 请求：必须有超时、响应字节上限与重定向硬化（共享模块负责，API 层透传中文错误），避免阻塞单线程服务；不把响应体原样回传。
- 会话状态结构扩展需保持刷新恢复与既有卸载/安装状态不回归。

## 交接

（由接手 Bot 填写）
