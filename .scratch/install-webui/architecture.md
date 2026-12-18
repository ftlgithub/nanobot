# install-webui 架构说明

- 日期：2026-12-18
- 状态：Accepted（2026-12-18，owner 接受；驱动与鉴权两条结论见 `docs/adr/0001`、`docs/adr/0002`）
- 输入：`.scratch/install-webui/spec.md`（@4d71e198f）、`packaging/install-stack.sh`、`packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md`、`packaging/webui/prototype/index.html`、`.scratch/install-wizard/spec.md`

## 现状图

| 项 | 内容 |
|---|---|
| 编排脚本 | `packaging/install-stack.sh`，1444 行单文件 bash，`MODE=install\|uninstall\|check\|version\|help`，末尾 `main "$@"` |
| UI seam | `ui_msgbox / ui_yesno / ui_inputbox / ui_checklist / ui_menu / ui_gauge / ui_textfile` + `say`；`UI_MODE=text\|whiptail` 已有两个 adapter，缝已被证明 |
| 步骤引擎 | `build_steps` → `STEPS[]`；`run_steps` 循环 `detect_<name>` / `run_<name>`；`handle_step_failure` 给出 retry/skip/log/abort；`STATUS[]` = pending/skipped/done/failed |
| `--yes` | 非交互跑完整流程，打印 `RESULT: components=... steps=... failed=... report=...`；失败时 `handle_step_failure` 返回 1，后续步骤不再执行（不可重试） |
| 检测 | `detect_env` 填全局变量；`env_report` 直接拼文本行；组件规则在 `component_supported`（带 `UNSUPPORTED_REASON`） |
| 字段规则 | 内嵌在 `prompt_path` / `prompt_port` / `screen_voice`：`dir_ok`、`port_in_use`、`port_owned_by_gateway`、`tts_dir_ok`、`asr_dir_ok`、`asr_model_ok`、`metax_image_ok`；没有非交互的字段校验入口 |
| 卸载 | `screen_uninstall` 直接 `for c in UNINSTALL_SELECTED; uninstall_one`，再 `purge_files`；不走 `STEPS`/`STATUS`，没有步骤事件；`remove_dir` 只拒绝 `/`、`$HOME`、空 |
| 交付布局 | `packaging/build/nanobot-delivery-v0.4.2/` 是扁平目录：`install-stack.sh`、`uninstall-stack.sh`、`docs/`、`main/`、`voice/`、`SHA256SUMS`；没有交付组装脚本，清单逐文件手写 |
| 命名冲突 | 仓库顶层已有产品 WebUI `webui/`（`nanobot/web/dist` 的来源）；本 feature 的「安装器 WebUI」不是它 |
| 测试 prior art | `packaging/tests/install-stack.test.sh`（黑盒、PATH 桩、临时 HOME/prefix）；前端约定 `node --test` |

## 模块与职责

| 模块 | 位置 | 职责 | 不该知道 |
|---|---|---|---|
| 安装器 WebUI 服务 | `packaging/webui/server/`（Python 3 标准库，单进程） | HTTP 路由、静态资源、一次性 token→会话、表单会话状态、单任务锁、驱动子进程与 NDJSON 编解码、事件→状态快照、日志缓冲、报告/日志下载 | 安装规则（glibc/端口/镜像/路径是否合法）、bash 实现细节 |
| 安装器 WebUI 前端 | `packaging/webui/app/`（原生 HTML/CSS/JS，零依赖） | 六屏渲染、失焦触发校验、执行页轮询、复制/下载交互 | 驱动协议、任何服务端文件路径 |
| 驱动 + 编排 | `packaging/install-stack.sh` + `packaging/install-stack-driver.sh`（仅 `--driver` 时 source） | 检测项模型、组件支持规则、字段校验规则、计划、步骤执行、卸载安全护栏、报告 | HTTP、会话、表单、页面 |

### 目录

```
packaging/
  install-stack.sh              # 入口（编排 + TUI 前端）：只多 flag、source 与装配
  install-stack-driver.sh       # 新：NDJSON 驱动，仅在 --driver 下被 source
  tests/install-stack.test.sh   # 黑盒扩展：驱动协议 + TUI 回归
  webui/
    start-installer-webui.sh    # 新：薄启动器（检查 python3 → 生成 token → 起服务）
    server/
      __main__.py               # 只做装配：args → 依赖 → serve
      http.py                   # 路由、JSON 编解码、静态资源（路径守卫）、Origin/Content-Type 守卫
      auth.py                   # 一次性 token 消费、会话表、cookie、空闲过期
      task.py                   # 单任务状态机、子进程 + NDJSON 编解码、命令发送、日志缓冲、快照
      state.py                  # 会话内页面状态机（mode/screen/form/校验结果），纯数据
    app/
      index.html
      state.js                  # 纯函数：状态 JSON → 渲染模型（node --test）
      app.js                    # 轮询、事件绑定、剪贴板、下载
      styles.css                # 以 prototype/index.html 的变量与形态为基准
      screens/*.js
    tests/
      test_http.py              # 黑盒 HTTP seam
      test_state.mjs            # node --test
      fixtures/protocol-v1.jsonl  # 与 shell 侧共用的协议金样本
```

交付目录在根下扁平增加 `start-installer-webui.sh`、`webui/`、`install-stack-driver.sh`，并写进 `SHA256SUMS`。若新增交付组装脚本，把这三个路径放进同一处清单，避免两处手写漂移。

## 接口

### 1. HTTP API（前端 ↔ 服务，主 seam）

服务端持有整份页面状态，前端是它的纯渲染器；刷新 = 重新 `GET /api/state`，不靠前端记忆。

- `GET /` → 静态页面；不返回任何主机数据。
- `GET /?token=...` → 校验并消费 token → `Set-Cookie` → `303 /`；无效/已用 → 固定错误页（不区分原因、不回显 token）。
- `GET /api/state` → 401 或 `{mode, screen, form, detect:{items}, validation:{field:{ok,reason}}, task:{id,kind,status,steps,progress,log_tail,exit_code,result}}`。
- `POST /api/mode` `{mode}`：切换前清空未提交表单（有任务时 409）。
- `POST /api/form`：仅接受当前屏字段的允许列表；服务端保存草稿。
- `POST /api/detect` → 驱动 `--action detect`，保存 items，返回给前端。
- `POST /api/validate` → 驱动 `--action validate`，返回字段级结果。
- `POST /api/task` `{action: start|retry|skip|abort|exit}`：`start` 携带 driver action 与服务端编译好的 argv 白名单；`retry/skip/abort` 写一行 JSON 到现存任务 stdin；已有任务时 `start` 返回 409。
- `GET /api/report`、`GET /api/log`：按角色取当前任务文件，**不接受路径参数**。

约束：写接口一律 `application/json` 并做 Origin/Host/Sec-Fetch-Site 校验；响应 `Cache-Control: no-store`。任务进度用 200ms 轮询即可（标准库单线程 + 一个读线程），不引入 SSE。

### 2. 驱动协议（服务 ↔ 脚本，次 seam）

`install-stack.sh --driver --action <detect|validate|install|uninstall>`，`--driver` 隐含非交互；其余参数沿用现有 flag。每个 action 一次独立进程调用，跨调用无状态。

- stdout 每行一个 JSON：首行 `{"v":1,"type":"hello",...}`，末行 `{"v":1,"type":"end","rc":N}`。
- 事件类型（v1 冻结）：`items`（`id,label,value,state:ok|warn|blocked,reason,component?`）、`components`（可用性与原因）、`field`（`field,ok,reason`）、`plan`（`steps:[{id,title,detail}]` + 影响范围行）、`step`（`id,state:pending|running|done|already_ready|failed|skipped|aborted,duration_ms`）、`log`（`line`）、`result`（`exit_code,report_path,log_path,addresses,extension_values,transcript_json,kept,failed`）。
- stdin 仅在 `install|uninstall` 运行中读取：每行 `{"cmd":"retry|skip|abort"}`；`retry` 只对当前失败步有效，`skip` 把当前失败步记为 `skipped` 并继续，`abort` 终止当前步（TERM 后 KILL）并以失败结束。
- 卸载动作接受的选择只有 `--keep <comps>`、`--purge`、`--purge-data` 以及组件枚举；**路径不由客户端传入**，来自检测结果/默认值/本次安装会话。

### 3. 脚本内部 seam（只在 `install-stack.sh` 内）

- **检测项模型**：`detect_items` 填充 `ITEM_ID/LABEL/VALUE/STATE/REASON`；`env_report` 改为该模型的文本渲染器。检测数据只有一份，文本与 NDJSON 是两个渲染器。
- **字段规则**：`check_field <field> <value>` 返回 0/1 并在 `FIELD_REASON` 给原因；`prompt_path` / `prompt_port` / `screen_voice` 改为调用它（规则搬家，不是复制）。字段清单：`prefix, data_dir, gw_port, ws_port, tts_dir, tts_port, tts_host, asr_dir, asr_model_dir, asr_gpu, asr_port, resident_mode, lan_mode, components`。
- **步骤事件**：新增 `ui_step <id> <state> [ms]`（text/whiptail 下为空实现，驱动下发 `step` 事件），由 `run_steps` 在状态迁移处调用；不从 `ui_gauge` 的文案推断步骤。
- **卸载步骤化**：`build_uninstall_steps` 把选中的 `uninstall_<comp>` 与可选的 `purge` 放进 `STEPS`，用同一个 `run_steps`；`detect_uninstall_<comp>` = `! <comp>_installed`（未装 → `already_ready`）。
- **安全护栏**：`remove_dir` 拒绝清单从 `/`、`$HOME` 扩到 `/ /etc /usr /var /opt /root /home /tmp` 本身；卸载删除目标必须来自检测值。

## 依赖方向

```
app/ (静态前端) ──HTTP JSON──> server/ (Python) ──argv + NDJSON──> install-stack.sh ──source──> install-stack-driver.sh
                                                                        └─ 只调用既有 install.sh / install-voice.sh / start-asr.sh
```

- 单向无环：前端不知道驱动协议；服务端不知道安装规则；脚本不知道 HTTP/会话。
- 服务端唯一可注入点：`INSTALL_STACK_BIN`（默认 `<script_dir>/../install-stack.sh`），测试指向桩脚本。
- 前端零外部资源，完全离线；页面不会向任何第三方发请求（同时是 Referer 泄露防线）。

## 关键决策

- **驱动放在 `install-stack.sh` 的同一模块集内（sibling 文件），不另起进程去 source 它**：已有 `ui_*` seam 的 text/whiptail 两个 adapter 证明这条缝是真的，驱动是第三个 adapter；独立脚本 source 入口只是把同一组 bash 全局变量换个文件放，还多一层假接口。详见 ADR-0001。
- **服务端持有页面状态**：刷新恢复（故事 20）与「另一标签页只读」（故事 21）由服务端一份状态决定；前端不存业务状态，就没有两处真相。
- **卸载复用任务机制、不复用安装屏幕**：任务锁、事件、日志、刷新恢复、结果下载完全相同（`mode=uninstall`）；卸载的屏幕、清单、二次确认是表单层的事。
- **不算鉴权账的项不做**：不上 TLS、不上账号；代价与边界见 ADR-0002。

## 鉴权与会话

| 项 | 结论 |
|---|---|
| token | `secrets.token_urlsafe(32)`；`secrets.compare_digest` 比较；锁内原子消费，二次使用同一错误页；不写日志/不回显 |
| cookie | 会话 id 为独立随机值；`HttpOnly; SameSite=Strict; Path=/`；无 `Secure`（无 TLS，如实写明后果）；服务退出即失效 |
| CSRF | `SameSite=Strict` 为主；写接口要求 `Content-Type: application/json`；`Origin` 必须等于 `http://<Host>:<port>` 或缺失；`Host` 必须是本机 IP 字面量或 `localhost`（同时挡 DNS rebinding）；`Sec-Fetch-Site: cross-site` 拒绝 |
| 路径穿越 | 静态文件用启动时建的表或 `realpath` + `commonpath`；拒绝 `%2e%2e`、`%2f`、`\0`；下载接口不接受路径参数，按角色取当前任务文件 |
| 日志脱敏 | 请求日志不记 query string（token 在 URL）与 cookie；错误页不回显 token/路径；所有日志与字段以文本渲染 |
| 响应头 | `Referrer-Policy: no-referrer`、`X-Content-Type-Options: nosniff`、`Cache-Control: no-store`；`Content-Security-Policy: default-src 'self'`（前端不用内联脚本、不外链） |
| root 面 | 服务以 root 跑：子进程一律 argv 数组；字段值走允许列表（端口数字、路径不以 `-` 开头、不含换行/NUL、组件枚举）；卸载路径不来自客户端；不额外传环境变量 |

## 测试 seam

1. **HTTP 黑盒（主 seam）**：真实服务 + 临时目录 + 随机端口 + `INSTALL_STACK_BIN` 指向桩驱动；覆盖 token 单次与过期、401、409、事件→状态、retry/skip/abort、刷新恢复、卸载保留、路径穿越、转义、服务退出。
2. **驱动协议（次 seam）**：扩展 `packaging/tests/install-stack.test.sh`，黑盒跑 `--driver --action ...`，断言事件序列与 `retry/skip/abort` 的响应，并断言**不开 `--driver` 时输出不变**（TUI 回归）。
3. **共享金样本**：`packaging/webui/tests/fixtures/protocol-v1.jsonl`，Python 编解码测试与 shell 测试都读它。Python 与 bash 各写一份编解码，没有共同样本就会各自通过、互不兼容。这是唯一建议新增的 seam。
4. **前端纯函数**：`app/state.js` 用 `node --test`；只测「状态 JSON → 渲染模型」，不造假 DOM。
5. **结构断言**：`__main__.py` 只装配（行数上限）、静态资源无外链。算 lint，不算行为 seam。

结论：spec 的 3 个 seam 成立，补第 3 项共享金样本，其余不加。spec 的测试写「PATH 前置桩 `install-stack.sh`」，需改为 `INSTALL_STACK_BIN`（服务按绝对路径启动，PATH 桩不生效）。

## 迁移顺序

1. 脚本侧规则提取：`detect_items` + `check_field` + `ui_step`。纯重构，TUI 行为不变，现有黑盒测试全绿。
2. 驱动骨架：`--driver --action detect|validate`（`hello/items/components/field/end`），只读。
3. 驱动执行：`--action install`（`plan/step/log/result` + stdin 命令）；卸载步骤化 + `remove_dir` 护栏。
4. WebUI 服务：auth + state + 静态 + detect/validate 路由（无任务）。
5. WebUI 任务：单任务锁 + 子进程 + 状态快照 + 日志轮询 + 命令通道 + 报告/日志下载 + 退出。
6. 前端六屏 + 卸载六屏（卸载视觉待原型补齐并签字）。
7. 交付组装（三处新文件进交付目录与 `SHA256SUMS`）、离线资源扫描、Kylin 真机端到端（含其他 PM2 应用不受影响）。

## 与既有 ADR / spec 的关系

- 仓库此前没有 ADR 与 GLOSSARY；本 feature 起编号 `docs/adr/0001`、`0002`（均 Proposed）与根 `GLOSSARY.md`。
- spec 的「驱动协议」「鉴权」「安全」结论与 ADR-0001/0002 一致；本文件不复制 ADR 正文。
- 交互稿 `packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md` §0 与 `packaging/webui/prototype/README.zh-CN.md` §0 仍写「后端复用 `install-stack.sh --yes`」，与 spec 的驱动协议冲突，以 spec + ADR-0001 为准。
- 报告 `write_report` 仍写「平台地址」一行，而 spec 已定结果页只展示三项、平台地址由扩展选项页填写；报告是否保留该行需 spec-butler 定。
- 既有 TUI spec `.scratch/install-wizard/spec.md` 的步骤状态用「跳过」表示「已就绪」；本 feature 起协议区分 `already_ready` 与 `skipped`（见 `GLOSSARY.md`），TUI 文案不变。
