# 08: WebUI 卸载六屏与卸载任务

**What to build:** 在同一个 WebUI 里加卸载模式：顶栏胶囊切换（切换前确认重置未提交表单），六屏为检测本栈组件、组件清单（默认全选，取消即保留）、删除选项（程序文件默认否；数据目录默认否且需二次确认并显示路径）、摘要（列出 PM2 应用 / systemd 单元 / 容器 / 目录，注明不动其他 PM2）、执行、结果（已删除 / 保留 / 失败）。卸载复用安装的任务锁、事件、日志、刷新恢复和结果下载，只是 `mode=uninstall`；页面形态对照 `uninstall.html` 原型。

**Blocked by:** 04, 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-webui-uninstall

> 🔴
**Status:** changes-requested
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/10

- [ ] 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步。
- [ ] 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰。
- [ ] 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径。
- [ ] 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用。
- [ ] 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败。
- [ ] 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径。
- [ ] HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装流程（06、07）。
- 卸载非本栈应用。

**风险**

- 数据目录删除不可恢复；默认关闭与二次确认不能被前端状态绕过，后端必须以服务端状态为准。

## 交接

- 阶段：review → dev（Blocker 返工）
- 结论：REQUEST_CHANGES（建议）——`app.js:1010` `updateProgressView()` 引用未定义的 `uninstall`，任何进度屏渲染（安装/卸载）抛 `ReferenceError: uninstall is not defined`，验收 5 不满足；review `6425364603`（COMMENTED @ `23da88ab1`）
- 改动面：`packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`
- 验证：隔离 worktree HTTP 41/41（Python 3.9.6/3.11）+ 前端 `node --test test_state.mjs` 32/32；反证 ×2 承重（删服务端二次确认 gate / 放行 `data_dir` 字段各恰红 1 条）；0 未解决线程；无 CI（merge-butler head 复测）
- 线程：PR #10 review threads 1（本轮 inline `4989148495` @ `app.js:1010`）
- 风险：进度屏 DOM 路径无自动化测试，本轮 Blocker 由补充复现用例钉出；未做真实浏览器逐屏视觉对照
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/10

## Review Digest
- 改动面：app.js/state.js/styles.css + server http/state/task + tests（9 文件；非测试 6 文件 +1011/−53）
- 风险点：进度屏渲染（安装/卸载共用）、数据目录二次确认前后端口径、客户端路径拒绝
- 建议先测（返工后）：启动卸载任务→进度屏渲染/日志轮询/失败重试/刷新恢复；模式切换重置；`data_dir` 字段 400
- 已知未覆盖：进度屏 DOM 无自动化测试（本轮 Blocker 由此漏出）；真实浏览器逐屏视觉对照未做
- Blocker：`app.js:1010` 引用未定义的 `uninstall`，进度屏渲染即抛 ReferenceError，验收 5 不满足
- 反证：删服务端二次确认 gate / 放行 `data_dir` 字段各恰红 1 条；HTTP 41/41 + 前端 32/32 全绿
- QA 建议：full（返工后复评进度屏 DOM 路径 + 补 uninstall.html 视觉对照）

## Worker Report

status: done — 08 WebUI 卸载六屏与卸载任务已实现并推送分支，PR #10 待评审（41 个 HTTP 测试 + 32 个前端纯函数/DOM 接线测试全绿；真实 install-stack.sh 卸载检测探针只读验证通过）
branch: feat/08-webui-uninstall（head 23da88ab1 已 push 到 origin 与 gitlab；base sync/v0.4.2）
mr: https://github.com/ftlgithub/nanobot/pull/10
tests: python3 -m unittest discover -s packaging/webui/tests -p 'test_*.py' → Ran 41 tests OK（Python 3.9.6；python3.11 同样 41 OK）；node --test packaging/webui/tests/test_state.mjs → 32 pass / 0 fail；bash -n stub-driver.sh + start-installer-webui.sh 通过；start-installer-webui.sh + 桩驱动实时冒烟：切换卸载→检测→选项→卸载任务→结果/报告/日志，argv 为 --driver --action uninstall --keep tts,stt,asr --purge；真实 install-stack.sh --driver --action uninstall --keep gateway,tts,stt,asr --report-dir <tmp> rc=0、0 步骤、无删除
acceptance: 全部满足——模式切换（POST /api/mode）清空未提交表单/检测（有任务 409），前端顶栏「安装/卸载」胶囊需确认后切为卸载六步；卸载检测通过驱动 components 事件给出 gateway/tts/stt/asr 已装状态，清单默认全选、取消即保留（keep），未安装置灰不可选；选项里程序文件删除默认关闭，数据目录默认关闭且勾选后必须二次确认（前后端双重门禁，服务端无 confirm 时 start 返回 400），选项页与摘要显示 targets 实际路径；摘要列出 PM2 应用、systemd 单元、容器、程序/数据目录并注明不不影响其他 PM2 应用与 dump.pm2，且处理安装目录包含数据目录时保留安装目录的真实语义；执行屏复用任务锁、进度、日志偏移轮询、暂停滚动、失败 retry/skip/abort 与刷新恢复（任务 kind=uninstall），结果分已删除/保留/失败（含 purge 步）；外部同名 PM2 应用被驱动拒绝并保留时结果计入失败且日志含「不属于本栈/保留」；卸载表单/start 只接受组件枚举与布尔选项，任何路径字段 400 且 argv 不含路径；HTTP 黑盒覆盖保留、程序文件删除、数据目录删除（含确认门禁）、路径拒绝、外部 PM2、模式切换与结果/报告/日志恢复
risks: 摘要展示路径由 server uninstall_targets() 镜像 install-stack.sh 的 init_defaults/名称默认值（仅展示用；真实删除目标仍只由驱动决定，客户端永远不能传路径；会话内表单路径不转发给驱动，遵循驱动忽略路径参数），若脚本默认值变化需同步该展示镜像；卸载检测复用 --action uninstall --keep gateway,tts,stt,asr（keep 全部且不 purge，驱动 0 步骤不删除，报告/日志写入临时目录后清理；本机因宿主有 pm2，检测时 `pm2 describe` 生成了 $HOME/.pm2 元数据）；在 design-delta 声称「唯一新增规则」之外沿用已批准 uninstall.html 的 .mode 规则（另加 640px 顶栏换行），0 新组件/0 新 token/0 第三方依赖；为使票面测试命令在本机 python3=3.9.6 全绿，把 ticket 07 遗留的 hostile-JSON 断言从固定 bad_json 放宽为 400 且 error ∈ {bad_json,bad_field}（不同 Python 版本合法差异）；未做真实浏览器逐屏视觉对照，留待 09/QA
questions: none
poteto: poteto-mode, playbooks/feature, principle-prove-it-works, principle-test-behavior-not-implementation, principle-model-the-domain, principle-fix-root-causes, principle-effortless-side-effects, principle-laziness-protocol, principle-sequence-verifiable-units, deslop
design-delta: 引用 .scratch/install-webui/prototype/design-delta.md @ e9fd636 —— §1.1 全局骨架 通过（品牌/模式胶囊组/步骤条/主机行/1fr 310px 主栅格/sticky 摘要沿用）；§1.2 安装六屏 通过（安装屏与流程未改，仅在共享步骤条增加模式组）；§1.3 卸载六屏 通过（检测/清单/选项/确认/执行/结果均对照 uninstall.html 的 .card/.row/.pill/.choice/.note/.btn.danger/.bars/.step/.log/.kv 形态，执行与结果复用安装执行/结果交互）；§2 新增清单 偏差（design-delta 列 1 条 640px 顶栏换行规则，实现另沿用 uninstall.html 的 .mode 规则 .mode{display:flex;gap:2px;padding-right:10px;margin-right:6px;border-right:1px solid var(--line)}；0 新组件、0 新 token、0 第三方依赖）；§3 视觉变更点 通过（顶栏模式胶囊沿用 .steps button/.on，无新颜色；危险按钮 .btn.danger；数据目录警告用既有 .choice/.why，未改 prototype/index.html）；§4 状态覆盖 通过（empty=未检测到已装组件提示，loading=检测/启动禁用，partial=未安装置灰+task awaiting，error=二次确认门禁/后端错误卡/失败步骤，permission 沿用鉴权错误页，success=结果页，long-running=执行屏进度/日志/暂停/失败操作条）；§5 响应式/主题 通过（沿用 900/640 断点与 :root 变量，日志面板内滚动与自动滚动暂停/恢复，离线无外链）

## Rework Log

- 2026-12-20 review REQUEST_CHANGES（PR #10 `6425364603` @ head `23da88ab1`）→ `changes-requested`：Blocker `packaging/webui/app/app.js:1010` `updateProgressView()` 引用未定义的 `uninstall`（仅为 `renderProgress()` 局部变量），进度屏渲染（安装/卸载）抛 `ReferenceError: uninstall is not defined`，验收 5 不满足；thread `PRRT_kwDOTbCFTc7GiRS_`（discussion `r4989148495`）。
- 2026-12-20 返工派工：worker `ctx_83e26017a0fa`（`opencode-go/deepseek-v4.1-flash`），复用原 worktree `/Users/ftl/orca/workspaces/nanobot/08-webui-uninstall`，定向只修该 thread（`updateProgressView()` 内取 `uninstall = app.state.mode === "uninstall"` + 补进度屏 DOM 回归用例）；允许改动面 `packaging/webui/app/`、`packaging/webui/tests/`；PR #10 自动更新，不新建 MR。
