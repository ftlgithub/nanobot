# 04: WebUI 服务端模型配置 API（detect / fetch、字段白名单与密钥隔离）

**What to build:** 为 WebUI 服务端增加模型配置能力：表单字段允许列表新增 `model_api_base`、`model_id`（走 `/api/form`、`/api/validate` 与安装 argv）；`model_api_key` 只保存在服务端会话内存 secret，不进 `/api/state` 快照、不落盘、不进日志与 argv，启动安装子进程时通过环境变量 `NANOBOT_MODEL_API_KEY` 传递；新增 `POST /api/model-config/detect`（body `{data_dir}`，校验绝对路径、拒绝 `..`/NUL，调用共享模块检测已有配置并用已有 key 拉取模型列表，返回 `found/source/api_base/provider/preset/model/has_api_key/models/selected/status/message`，不回传 key）与 `POST /api/model-config/fetch`（body `{api_base, api_key?}`，可复用会话已有 key 或检测到的已有 key，返回 `models/selected/status/message` 并在服务端记录模型列表/状态以支持刷新恢复）；`/api/state` 增加 `model` 对象（`api_base/provider/preset/model/has_api_key/source/models/selected/status/message/existing_model`），`form` 不含 key；结果快照增加 `result.model`；两个新接口需会话与既有 Origin/Host/Content-Type 校验，错误为中文可读且不泄露 key/响应体；**请求体脱敏**：`detect`/`fetch` 请求体（含 `api_key` 或服务端复用的已有 key）不得进入任何日志（请求日志、服务端日志、stderr、异常/错误文案）、`/api/state`、页面 DOM、报告或会话快照，日志只记路由与状态码/错误类别；fetch 经共享模块的重定向硬化（仅 http/https、≤3 跳、限响应字节）在 API 层映射为中文状态；CSP 与安全响应头不变。

**Blocked by:** 01、02

**Surface:** backend

**Design:** n/a

**模块:** `packaging/webui/server/http.py`、`packaging/webui/server/state.py`、`packaging/webui/server/task.py`、`packaging/webui/tests/test_http.py`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/04-webui-server-model-api

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/19 head `d075a0f0f`（base `sync/v0.4.2`）

- [x] `POST /api/model-config/detect`：对合法绝对 `data_dir` 返回检测结果与自动拉取的模型列表/默认选中；已有配置优先 `data_dir/config.json` 其次 `~/.nanobot/config.json`；非法路径（相对、含 `..`、NUL）返回 400 中文错误；未授权/跨站请求按既有规则拒绝。
- [x] `POST /api/model-config/fetch`：按 `api_base` 与可选 `api_key` 拉取模型列表；未传 key 时可复用会话内已保存 key 或检测到的已有 provider key；返回 `models/selected/status/message`；各类失败（URL 非法、连接失败、超时、重定向到非 http(s)/超过 3 跳/响应体超限、401/403、非 2xx、非 JSON、空列表）映射中文状态且不泄露 key。
- [x] 请求体脱敏测试：`detect`/`fetch` 请求体含 `api_key`（含复用已有 key 场景）时，成功与失败路径下该 key 均不出现在请求日志、服务端日志、stderr、错误响应/文案、`/api/state`、报告或任务快照中（断言捕获的日志文件与响应体）。
- [x] 表单字段白名单支持 `model_api_base`、`model_id`；`/api/validate` 透传模型字段校验；安装任务 argv 带 `--model-api-base`/`--model-id`，`model_api_key` 只经子进程环境变量 `NANOBOT_MODEL_API_KEY` 传递。
- [x] 密钥隔离：`/api/state` 响应、任务快照、日志、请求日志、错误响应与 argv 中均无 key 明文（只有 `has_api_key` 布尔或已配置提示）；刷新页面后 URL/模型列表/已选模型/状态从服务端恢复，key 不恢复显示。
- [x] 结果解码与快照包含 `result.model`（`configured/provider/preset/model/api_base/config_path`），缺失时安全降级。
- [x] 保留既有 CSP 与安全响应头、静态资源路径守卫与所有现有测试；`packaging/webui/tests/test_http.py` 新增用例覆盖 detect/fetch/校验/密钥隔离/刷新恢复/错误路径，全绿且无新依赖。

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

## Review Digest

- 改动面：http.py +284/−3、state.py +160、task.py +51/−4、test_http.py +961/−2（4 文件 +1456/−9，全落声明模块内，无票面文件，仅新增 os/sys 标准库）
- 结论：APPROVE（建议），无 Blocker；GitHub PR #19 review `6453066720` COMMENTED @ `d075a0f0f`，0 inline / 0 未解决线程，无 CI
- 风险点：密钥隔离信任边界（内存 secret 与快照分离、检测 key 按 host 门控、错误日志只留类别）；对外 fetch 走共享模块重定向/字节/超时硬化；模式切换清空 secret
- 建议先测：detect/fetch 成功与刷新恢复；请求体脱敏（响应/state/请求日志/服务端日志/stderr/报告/argv 无 key）；失败矩阵中文状态；表单透传与安装 env
- 已知未覆盖：用户显式提供的会话 key 不绑定目标 host、fetch 在校验 api_base 前写会话 key（Nit，不阻塞）；真实模型服务/网关端到端留待 07
- 复测：隔离 worktree @ head webui 103 OK、node state 44/44、py_compile OK；反证 ×3 承重（去检测 key 跨 host 守卫→1 红；放行 `model_api_key` 进 `clean_fields`→4 红；去 `start_install` env key→2 红）
- QA 建议：full（非测试 495 行/3 文件 > T0 ≤30 行，安全敏感）

## QA Evidence

- run 1797915226 · head `d075a0f0f` · 2026-12-22 13:00

**结论：** PASS_WITH_RISK
**范围：** full（`qa-tier.sh suggest`：review 建议 full、非测试 502 行/3 文件超 T0、安全敏感、无 CI；只升不降取 full。3600s 预算，elapsed 689s 未升档）

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | detect：合法绝对路径返回检测结果与模型列表/默认选中；data_dir 优先 home；相对/`..`/NUL 400 中文；未授权/跨站拒绝 | ✅ | probe 守卫 8 例 + 路径 5 例 + detect 6 例（data_dir 优先、home 回退、无配置、坏 JSON 不 fetch） |
| 2 | fetch：按 api_base + 可选 key 拉取；复用会话/检测已有 key；失败矩阵映射中文且不泄 key | ✅ | probe fetch 成功/复用 5 例 + 失败矩阵 13 例（非法 URL、连接失败、401/403/500、非 JSON、空列表、结构不符、跳 ftp、>3 跳、1MB+、超时） |
| 3 | 请求体脱敏：key 不进请求日志/服务端日志/stderr/错误文案/state/快照 | ✅ | probe 6 个哨兵 key 全链路 grep：响应、state、请求日志、stdout/stderr、任务快照、argv 均无；CP-D 反证红 |
| 4 | 表单白名单 model_api_base/model_id；validate 透传；安装 argv 带两 flag，key 仅经 `NANOBOT_MODEL_API_KEY` | ✅ | probe form/validate/install 9 例（未知字段、bool/控制字符/超长 key 400；argv/env 断言；会话/检测 key 复用与异 base 不复用）；CP-A/CP-B/CP-C 反证红 |
| 5 | 密钥隔离与刷新恢复：state/快照/日志/argv 无 key（仅 has_api_key）；刷新后 URL/模型/选中/状态恢复 | ✅ | probe state 两次 GET 逐字节稳定、无 key、has_api_key 布尔；模式切换清空 secret 后安装不带旧 key |
| 6 | 结果解码与快照含 `result.model`，缺失安全降级 | ✅ | probe 完整 model 解码 6 字段 + 缺失时 configured=false 全空 |
| 7 | 保留 CSP/安全响应头与既有测试；无新依赖 | ✅ | 新接口/错误响应头断言；webui 103 OK / node state 44 pass / py_compile OK；diff 仅加 os/sys 标准库 |

**证据**（`~/.orca/bots/qa-butler/evidence/qa-nb-imc04-d075a0f0f/`）：`SUMMARY.md`、`probe.py`（黑盒：真实 server 子进程 + 假模型服务 + 录制 stub 驱动）、`probe-head.json`（73/73）、`probe-merge.json`（73/73）、`cp{A..D}.out` + `probe-cp{A..D}.json`（反证 ×4 全承重：表单 key 泄露 3 红 / 安装 env 3 红 / 检测 key 跨 base 2 红 / 请求日志泄露 1 红）、`brief-nb-iw04.txt`。隔离 worktree `~/.qa-nanobot-imc04-d075a0f0f` @ head、`~/.qa-nanobot-imc04-merge` @ 试并 `eb411390b`。

**PR 核对：** #19 OPEN / MERGEABLE / CLEAN，head `d075a0f0f` 与 `ls-remote` 一致，0 review thread；试并 `origin/sync/v0.4.2 64d9d737d` 无冲突，合并后 webui 103 OK / state 44 pass / probe 73/73。

**遗留风险：**
- P3 会话 key 不绑定目标 host：显式/表单 key 会用于后续任意 `api_base`（探针已证换 base 仍复用）。
- P3 `fetch` 在校验 `api_base` 前写入会话 key（实测 `ftp://invalid` 返回 error 后 `state.model.has_api_key=true`，key 不回显）；review 已记 Nit。
- P3 同 hostname 不同端口的重定向仍携带 Authorization（01 模块既定口径，跨 hostname 已证剥离）。
- 无 CI：merge 门禁需 merge-butler 在 head/合并后复跑；本机无 ruff，lint 未复跑。

## 交接

- 阶段：merge → done
- 结论：PASS_WITH_RISK（full）7/7；独立探针 73/73、反证 ×4 全承重、webui 103 OK、state 44/0、py_compile OK；试并 `origin/sync/v0.4.2 64d9d737d` → `eb411390b` 无冲突且测试/探针同绿
- 证据：head `d075a0f0f`；详见上方 `## QA Evidence` 与 `evidence/qa-nb-imc04-d075a0f0f/SUMMARY.md`
- 风险点：P3 会话 key 不绑定 host（任意 base 复用）、fetch 先写会话 key 再校验 api_base、同 hostname 异端口重定向仍带 Authorization、无 CI、本机无 ruff
- 建议先测：合并后复跑 `python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py'` + `node --test packaging/webui/tests/test_state.mjs`；真实模型服务/网关端到端归 07
- 链接：https://github.com/ftlgithub/nanobot/pull/19 / spec `.scratch/install-model-config/spec.md`

## Worker Report

status: done（PR #19 已开，待 review）
branch: feat/04-webui-server-model-api @ d075a0f0f
mr: https://github.com/ftlgithub/nanobot/pull/19
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' -> Ran 103 tests OK；node --test packaging/webui/tests/test_state.mjs -> 44 pass / 0 fail；py_compile 3 个 server 文件 OK
acceptance: 票面 6 项勾选全部覆盖并通过：detect/fetch（路径校验、已有配置优先级、共享模块重定向硬化与中文状态、刷新恢复）、表单/validate 透传模型字段、安装 argv 含 --model-api-base/--model-id 且 key 仅经 NANOBOT_MODEL_API_KEY 环境变量、密钥隔离与请求体脱敏（响应/state/请求日志/任务日志/报告/stderr 均无 key/响应体）、result.model 解码与安全降级、CSP/安全响应头与既有测试保持
risks: 服务端读取已解析 provider 的已有 key 仅用于拉取模型与同 api_base 安装 env（内存保存，不回显；不同 api_base 不复用检测 key 避免凭据外发）；未改 model_config.py（01 已合并）与 install-stack 脚本（02 不在本票）；未做真实模型服务/网关端到端（留待 07）
questions: 无
tdd: 红：先写 ModelConfigHttpTests 的 form/validate/安装/result.model 用例，运行 python3 -m unittest packaging.webui.tests.test_http.ModelConfigHttpTests 因白名单缺 model_api_base 返回 400「未知字段：model_api_base」且缺 result.model（5 failures）；detect 用例先红 404 接口不存在；fetch 用例在 HEAD~1 基础代码上复跑红 404（4 failures）。绿：实现后同一 seam 19 tests OK，全量 webui 103 tests OK、node 44 pass。
design-delta: n/a（票面 Design: n/a）

## Outcome

MR !19 merged at 70e4a6ec; tests: install-stack.test.sh PASS=304 FAIL=0 + python3.11 unittest webui 103 OK + node --test test_state.mjs 44/44 + py_compile OK on clean worktree @ 70e4a6ec (postmerge first run PASS=302 FAIL=2 transient port contention, clean rerun all green)
