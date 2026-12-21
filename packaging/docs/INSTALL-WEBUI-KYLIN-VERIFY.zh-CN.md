# 安装向导 WebUI Kylin 真机复验（8091 安装/卸载）

## 0. 文档信息

| 项 | 内容 |
|---|---|
| 状态 | PASS（09 预构建交付包首次真机安装失败；按当前同步基线刷新交付包后安装/卸载均通过） |
| 日期 | 2026-12-21 |
| 主机 | Kylin Linux Advanced Server V11 (Swan25)，192.168.12.26，x86_64，2 × MetaX N260，Python 3.11.6，PM2 7.1.2，Chrome 158.0.8127.107 |
| 票 | `.scratch/install-webui/issues/11-kylin-reverify-e2e.md`（item 11） |
| 分支 | `feat/11-kylin-reverify-e2e`（base `sync/v0.4.2`） |
| 相关修复 | 扁平交付根 `find_delivery_file` 已含 `$SCRIPT_DIR/main` 与 `$SCRIPT_DIR/voice`（`4a97f0f9e`，item 98）；本次新增回归测试 `packaging/tests/install-stack.test.sh` 的 `driver-install-flat-delivery` |
| 证据目录 | `/Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/` |

## 1. 结论摘要

- **09 预构建交付包（2026-12-20 03:37）在真机安装失败**：`start-installer-webui.sh` 会先 `cd` 到交付根的 `webui/`，该包内 `install-stack.sh`（`d0a27da4…`）的 `find_delivery_file` 只查 `$SCRIPT_DIR`、`$SCRIPT_DIR/..`、`$SCRIPT_DIR/../main|voice` 与 `$PWD`，没有 `$SCRIPT_DIR/main|voice`，导致 main 步骤报 `缺少主包 tar.gz（交付目录或当前目录）`。该缺陷在源码中已由 item 98（`4a97f0f9e`）修复；09 的交付目录早于 98/99 提交，属于交付产物过期。
- **刷新交付包后真机验收全部通过**：用当前基线源码执行 `packaging/build-delivery.sh` 原地刷新交付目录（35 个文件，`SHA256SUMS` 在 `LC_ALL=C` 下 35/35 OK），在 Kylin 8091 端口完成一次真实安装与一次真实卸载；浏览器探针安装阶段 53/53 项、卸载阶段 38/38 项全部 PASS（0 失败、0 跳过）。
- **其他 PM2 应用与 `dump.pm2` 前后不变**：基线 21 个 PM2 应用（含 `pm2-logrotate` 模块）与卸载后 21 个应用在名称、pm_id、pid、状态、重启次数、脚本路径、cwd、args 上完全一致；`/root/.pm2/dump.pm2` 前后 SHA256 均为 `43c41bcf707a44294dbbf2eeee7b665e3a63c9bc06af0ba4a53c4bd8a4b2d3ff`。既有 systemd 单元、`/root/dct-ai`、TTS/ASR 目录哈希与健康检查均未变。
- **12 屏逐屏对照通过且无自创设计 token**：`webui/app/styles.css` 的 15 个 CSS 变量与 `prototype/index.html`、`prototype/uninstall.html` 完全一致，样式表全部十六进制颜色均来自原型（无新增颜色）；12 屏均为原型已有的 `.topbar`/`.card`/`.row`/`.pill`/`.choice`/`.grid`/`.kv`/`.copy`/`.step`/`.log`/`.bars`/`.btn`/`.note` 组件组合。截图见证据目录 `run-clean/install-*.png`、`run-clean/uninstall-*.png` 与并排对照图 `comparisons/compare-*.png`。
- **真实主机功能全部可用**：结果页 6 个复制按钮在非安全上下文（`http://192.168.12.26:8091`，`navigator.clipboard` 不可用）走 `textarea + execCommand('copy')` 回退，复制值与结果一致且无错误；报告下载字节与服务器 `/api/report` 一致；完整日志与 `/api/log` 逐行一致；退出服务后页面显示「安装向导已关闭」，8091 与测试网关端口无监听、无残留进程。
- **本地测试**：`packaging/tests/install-stack.test.sh` PASS=221 FAIL=0（含新增 flat delivery 回归 2 项）；`packaging/tests/delivery.test.sh` PASS=16 FAIL=0；`python3.12 -m unittest packaging/webui/tests/test_http.py` 45/45 OK；`node --test packaging/webui/tests/test_state.mjs` 43/43。

## 2. 隔离与安全策略

主机上已有运行中的 `nanobot-gateway`（`/root/dct-ai`，18790/8765）、`nanobot-tts`（`/opt/nanobot-tts-linux-x64-metax-v0.4.2`，8081）、ASR 容器 `qwen3-asr`（9100）及两套 systemd 单元，无法改动或删除。本次通过受支持的参数/环境隔离测试栈，未触碰既有数据：

| 项 | 本次取值 | 说明 |
|---|---|---|
| `HOME` | `/root/kylin-reverify/home` | 仅作用于 WebUI 服务及其子进程；`install-stack.sh` 默认 `$HOME/dct-ai` 与卸载目标推导都指向该测试目录 |
| `PM2_HOME` | `/root/.pm2` | 仍操作主机同一个 PM2 守护进程，真实检验共享 PM2 主机上的隔离（验证不新增/删除其他应用） |
| `PM2_NS` | `nanobot-reverify` | 新应用/单元命名为 `nanobot-reverify-gateway`，与既有 `nanobot-gateway` / `nanobot-tts` 隔离 |
| `TTS_DIR` | `/root/kylin-reverify/tts`（不存在） | 卸载检测不会把既有 `/opt/nanobot-tts…` 认作本栈 TTS |
| `TTS_PORT` | `8082` | 结果页 TTS 地址使用隔离端口，不与既有 8081 冲突 |
| 安装目录/数据目录 | `/root/kylin-reverify/home/dct-ai`、`/root/kylin-reverify/home/dct-ai/data` | 来自检测默认值并预填到参数页 |
| 网关/WS 端口 | `18791` / `18792` | 18790/8765 已被既有网关占用，检测页显示占用告警 |
| 组件 | `main,extras` | 未选 TTS/ASR，避免二次启动 13 GB TTS 或删除既有 `qwen3-asr` 容器 |
| 常驻方式 | `pm2` | 验证 PM2 命名空间隔离、systemd 单元写入与卸载清理 |
| WebUI | `./start-installer-webui.sh --port 8091 --bind 0.0.0.0 --keep-alive` | 交付包根启动器；`--keep-alive` 让 HTTP 会话在任务结束后保留，但两阶段各自点击退出/完成并验证服务进程退出 |

卸载检测会看到主机既有的 ASR（`qwen3-asr` 容器与 `/opt/nanobot-asr-linux-x64-metax-v0.4.2`），在清单页显式取消勾选以保留；摘要与结果均确认 ASR 未删除。

## 3. 09 预构建交付包缺陷与刷新

**复现（证据：`attempt-09-prebuilt/`）**：

- 09 交付目录（`/Users/ftl/orca/workspaces/nanobot/09-package-docs-e2e/packaging/build/nanobot-delivery-v0.4.2`，2026-12-20 03:37）在 Kylin 上 `SHA256SUMS` 完整（33/33，含 8.4 GB TTS 包），但 `install-stack.sh` 为 `d0a27da437853e5e147251ec33f81f99f250736596f871eee61fdff30871de9c`，`webui/app/state.js` 为 `b2f2988c…`（早于 item 98/99）。
- WebUI 任务以 `--driver --action install --components main,extras …` 运行，`start-installer-webui.sh` 已把 cwd 切到 `delivery/webui/`，`find_delivery_file` 找不到 `delivery/main/nanobot-offline-linux-x64-v0.4.2.tar.gz`，main 步骤日志：`缺少主包 tar.gz（交付目录或当前目录）`（`attempt-09-prebuilt/task.log`、`install-05-progress*.png`、`probe-install.log`）。
- 主机状态未受失败影响：无测试目录/PM2 应用/单元/端口残留，`dump.pm2` 与基线一致。

**修复与刷新**：

- 当前基线 `packaging/install-stack.sh:1119` 已包含 `"$SCRIPT_DIR/main" "$SCRIPT_DIR/voice"`（`4a97f0f9e`，item 98）；本次不重复改源码，新增回归测试：`packaging/tests/install-stack.test.sh` 的 `driver-install-flat-delivery`（从 `webui/` cwd 调用位于交付根的 `install-stack.sh`，要求找到 `main/` 主包并完成安装）。
- 在 Kylin 上用当前基线 `packaging/build-delivery.sh --out <交付目录>` 原地刷新（复用 09 交付包内的 Linux/Extras/ASR/TTS 包，macOS arm64 包取 item 98 产物），生成 35 个文件；`LC_ALL=C sha256sum -c SHA256SUMS` 35/35 OK（`run-clean/delivery-rebuilt-sha256-check.log`）。
- 刷新后关键文件哈希与当前源码一致：`install-stack.sh = a89c6efa4911c15088d39ce6308f59d01e0ae1475bf81ada4d2d6f695b6288fb`、`webui/app/state.js = 8c39e57884f2ac9bee74a43fb8db7ce4eff46c569b071c13839ca704e6d72983`、`webui/app/app.js = d5793605f502b56269defd6d99e618824fbef322d05ab74103ca9d28bc20eef6`、`webui/app/styles.css = 8830c8e4f3b7880adf6472ec23ad6f29ac505f039b7e71f97966ec4a35ce9c72`。
- 刷新后的交付包包含 item 99 的参数页预填/目录选择 UI 与 item 98 的 macOS 检测/交付变更；真机验证以刷新后的交付包为对象（页面 `webui/app/*` 与当前基线源码逐字节一致）。09 预构建包对应旧版本，建议后续从当前基线重新出包替换。

## 4. 真机安装（阶段一）

会话：新启动 `start-installer-webui.sh`（port 8091，一次性 token 位于 `run-clean/webui-url-install.txt`；探针配置与日志见 `run-clean/probe-install.log`、`run-clean/probe-install-results.json`）。

| 检查 | 结果 | 证据 |
|---|---|---|
| 鉴权：无会话 `/api/state` 拒绝（401）；token 换会话后 303 到 `/` 且 URL 无 token；cookie 为 `HttpOnly; SameSite=Strict; Path=/`（无 Secure），`document.cookie` 为空；token 二次使用显示「链接无效或已过期」 | PASS | `run-clean/install-auth-*.json/txt` |
| 安装屏 1 检测：12 行真实检测（Kylin V11、x86_64、glibc 2.38、MXN260 × 2 张/GPU1 可用约 33 GB、/dev/mxcd、内存 125 GB、磁盘 613 GB、端口 18790/8765/9100 被占用含占用进程、工具 pm2/docker/whiptail 有）；重新检测正常；无外部资源请求 | PASS | `run-clean/install-01-detect.png`、`probe-install-results.json` |
| 安装屏 2 选择：四组件齐全，TTS/ASR `✔ 可安装`；选择 main+extras，摘要与顶栏同步 | PASS | `install-02-select-default.png`、`install-02-select.png` |
| 安装屏 3 参数：从 detect 默认值预填（prefix/data 在 `/root/kylin-reverify/home/dct-ai`、端口 18790/8765、TTS 8082、TTS 目录 `/root/kylin-reverify/tts`）；TTS/ASR 字段置灰；重复端口（18791=ws 报「不能与另一个网关端口相同」）与被占用端口 8081（显示占用进程）均阻止下一步；改为 18791/18792 + PM2（隔离）后通过 | PASS | `install-03-params-default.png`、`install-03-params-error.png`、`install-03-params.png` |
| 安装屏 4 确认：显示 6 行（组件/安装目录/数据目录/端口/常驻/局域网）与影响范围「不修改其他 PM2 应用与 dump.pm2」 | PASS | `install-04-summary.png` |
| 安装屏 5 执行：4 步（main/config/gateway/extras）逐步 running→done，实时日志流式输出；总耗时 main 32.5s、config 0.1s、gateway 5.7s、extras 2.1s | PASS | `install-05-progress.png`、`install-05-progress-2.png` |
| 安装屏 6 结果：退出码 0、4 步全部成功；服务地址 `http://192.168.12.26:18792` 与 `http://127.0.0.1:18791/health`；三项扩展值 `192.168.12.26:18792`、`http://192.168.12.26:8082`、`dct-extension`；转写 JSON 为 whisper-large-v3/9090；页面不出现「平台地址」 | PASS | `install-06-result.png`、`install-state.json` |
| 复制：6 个按钮（2 地址 + 3 扩展值 + 复制 JSON）均触发真实 `copy` 事件（`TEXTAREA`，`secure=false`、`hasClipboard=false` 回退路径），复制内容精确匹配，页面无错误、无残留 textarea | PASS | `install-copy-results.json` |
| 完整日志：`查看完整日志` 展开后 71 行与 `/api/log` 逐行一致，按钮变为「隐藏完整日志」，无内联脚本 | PASS | `install-log-view.txt`、`install-log-api.txt`、`install-06-result-full-log.png` |
| 报告下载：下载 `install-report.md`（1527 字节），SHA256 `d5aa663550638ad152be86dbf7f8286926ad1876c260003f09784ec9f315e6a2`，与 `/api/report` 服务器字节一致；报告保留「平台地址」行 | PASS | `install-report.downloaded.md`、`install-report.server.md` |
| 期间主机状态：PM2 22 个应用（21 基线 + `nanobot-reverify-gateway` online），exec `/root/kylin-reverify/home/dct-ai/bin/nanobot`；18791/18792 监听，18791 `/health` 200（`status: ok`）；既有 18790/8081/9100 仍 200；systemd 单元 `nanobot-reverify-gateway.service` enabled 且指向测试目录；`dump.pm2` 哈希不变；既有两单元哈希不变 | PASS | `during-install-*.txt/json` |
| 服务请求日志：5081 字节，无 token/Cookie/查询串 | PASS | `webui-server-request-install.log` |
| 安装后退出服务：点击「退出服务」→ 页面「安装向导已关闭」（无按钮/步骤/摘要）；WebUI 进程消失、8091 释放、服务不再响应；测试网关保持运行供卸载阶段使用 | PASS | `install-closed.png`、`after-exit-processes-install.txt` |

## 5. 真机卸载（阶段二）

新启动一份 WebUI 服务（port 8091，新 token；证据目录 `run-clean/`，日志 `probe-uninstall.log`、`probe-uninstall-results.json`）。服务默认在安装模式，探针通过顶栏模式切换（CDP 确认框文案「切换到卸载模式会重置未提交的表单，确定继续吗？」）进入卸载。

| 检查 | 结果 | 证据 |
|---|---|---|
| 鉴权与单次 token（同安装） | PASS | `run-clean/uninstall-auth-*` |
| 卸载屏 1 检测：网关已安装（`nanobot-reverify-gateway` / `systemd nanobot-reverify-gateway.service`）；TTS、STT 未检测到；主机既有 ASR（`qwen3-asr` 容器与 `/opt/nanobot-asr…`）显示已安装 | PASS | `uninstall-01-detect.png` |
| 卸载屏 2 清单：默认勾选已检测的网关 + ASR；取消 ASR 勾选后仅保留网关，服务端卸载表单持久化 `components=gateway`；摘要显示组件「网关」 | PASS | `uninstall-02-select-default.png`、`uninstall-02-select.png` |
| 卸载屏 3 选项：默认不删程序文件/数据目录；勾选两项后显示「我确认删除数据目录」，未确认前「下一步」禁用；确认后摘要更新为程序文件/数据目录「删除」 | PASS | `uninstall-03-options-default.png`、`uninstall-03-options-confirm-required.png`、`uninstall-03-options.png` |
| 卸载屏 4 确认：4 行（停止并移除 PM2 应用 `nanobot-reverify-gateway`、移除 systemd 单元 `nanobot-reverify-gateway.service`、删除程序目录 `/root/kylin-reverify/home/dct-ai`、删除数据目录 `…/dct-ai/data`（已二次确认））；排除保留的 `/opt/nanobot-asr…`；危险按钮样式；影响范围「不会改动其他 PM2 应用与 dump.pm2」 | PASS | `uninstall-04-summary.png` |
| 卸载屏 5 执行：捕获到进度屏（`卸载网关` 进行中、`清理程序文件` 等待、实时日志）；2 步完成（uninstall_gateway 2.34s、purge 2.54s） | PASS | `uninstall-05-progress.png` |
| 卸载屏 6 结果：退出码 0，`已删除 2 项，保留 3 项`；网关「已删除」、TTS/STT「未安装/保留」、ASR「按选择保留」、程序与数据「已删除」 | PASS | `uninstall-06-result.png`、`uninstall-state.json` |
| 完整日志：16 行与 `/api/log` 一致 | PASS | `uninstall-log-view.txt`、`uninstall-log-api.txt`、`uninstall-06-result-full-log.png` |
| 报告下载：1680 字节，SHA256 `da7d9512e0903f64d45fcc63ac476bf3d7061e063c4be957924baff40d67302c`，与 `/api/report` 一致 | PASS | `uninstall-report.downloaded.md`、`uninstall-report.server.md` |
| 卸载后主机：PM2 应用回到 21 个且与基线逐字段一致；`dump.pm2` 哈希不变；`nanobot-reverify-gateway.service` 已移除、既有两单元哈希不变；测试安装/数据目录已删除；既有服务 18790/8081/9100 仍 200、`qwen3-asr` 仍 Up、既有目录/配置哈希不变；18791/18792 不再监听 | PASS | `after-uninstall-*.txt/json`、`post-host.txt`、`baseline-vs-post.txt` |
| 服务请求日志：2109 字节，无 token/Cookie/查询串 | PASS | `webui-server-request-uninstall.log` |
| 点击「完成」退出服务：页面「安装向导已关闭」，WebUI 进程退出、8091 释放、服务不再响应、无残留测试进程/端口、无 JS 异常 | PASS | `uninstall-closed.png`、`after-exit-processes-uninstall.txt` |

## 6. 基线与卸载后对照

| 项 | 基线 | 安装期间 | 卸载后 |
|---|---|---|---|
| PM2 应用数 | 21（含 `pm2-logrotate` 模块与既有 `nanobot-gateway`/`nanobot-tts`） | 22（+`nanobot-reverify-gateway` online） | 21，逐字段与基线相同（`baseline-vs-post.txt`） |
| `/root/.pm2/dump.pm2` | `43c41bcf…`（152965 B） | 同基线 | 同基线 |
| `nanobot-gateway.service` / `nanobot-tts.service` | `beedcc4c…` / `db85d116…`（enabled） | 不变 | 不变 |
| 测试单元 | — | `nanobot-reverify-gateway.service` enabled | 已移除 |
| 监听端口 | 18790、8765、8081、9100 等 | +18791、18792、8091 | 仅基线端口（8091/18791/18792 均无） |
| 健康检查 | 18790/8081/9100 = 200 | 同左 + 18791 = 200 | 18790/8081/9100 = 200 |
| 既有目录/配置哈希 | `/root/dct-ai/data/config.json` `0c5c6b96…`、TTS `ecosystem.tts.config.js` `63336c41…`、ASR `start-asr.sh` `a119e113…` | 未变 | 未变 |
| `qwen3-asr` 容器 | Up 2 days | Up | Up 2 days |
| 测试目录 | — | `/root/kylin-reverify/home/dct-ai` 存在 | 已删除（程序与数据目录） |
| 残留进程 | — | 仅测试网关 | 无（WebUI、网关均退出；PM2 日志文件亦清理） |

复验后已删除主机上的测试脚手架 `/root/kylin-reverify`（交付副本、源码、证据、假 HOME）、`/root/.pm2/logs/nanobot-reverify-gateway-*.log` 及本次产生的 `/tmp/installer-*`、`/tmp/install-report-20261221-*.md`、`/tmp/install-stack-20261221-*.log`；清理后主机再次核对与基线一致（`after-cleanup-host.txt`）。

## 7. 逐屏对照（原型 vs 真机）

静态审计（`prototype-static-audit.txt`）：`prototype/index.html`、`prototype/uninstall.html`、`app/styles.css` 的 15 个 CSS 变量逐项相同；`styles.css` 的十六进制颜色集合是原型颜色的子集（无新增颜色）；三者断点均为 1120/900/640；`index.html`/`app.js`/`state.js`/`styles.css` 无 http(s) 外部引用。`app/styles.css` 中仅有的原型外 class 为 item 99 已批准的目录选择弹窗（`dir-*`），非本票新增。

| 屏 | 原型 | 真机截图 | 结论与差异说明 |
|---|---|---|---|
| 安装 1 检测 | `prototype/index.html` `#s-detect` | `install-01-detect.png` | 布局、卡片、行、状态胶囊、按钮、摘要一致；真机按真实环境多出 `/dev/mxcd` 行、占用端口所有者行，并为 item 98 已批准的内存/磁盘拆行与主机完整 OS 串；颜色/组件均来自原型 |
| 安装 2 选择 | `#s-select` | `install-02-select.png` | 四张 `.choice` 卡、标签、禁用/可安装胶囊一致；真实主机 TTS/ASR 均可安装（原型示例为 ASR 不可安装，属环境数据）；已选 main+extras |
| 安装 3 参数 | `#s-params` | `install-03-params.png` | 两张 `.card`、两列 `.grid`、`选择…` 目录按钮（原型当前文件已含）、提示块一致；真机 TTS 绑定默认 127.0.0.1、TTS 端口 8082 来自 env 检测（符合规格“默认值来自检测”），原型示例为 0.0.0.0/8081；TTS/ASR 字段随未选置灰 |
| 安装 4 确认 | `#s-summary` | `install-04-summary.png` | 行/注释/按钮形态一致，无新 token；**内容差异**：真机为事实行（组件/安装目录/数据目录/端口/常驻/局域网），原型示例为「将执行」步骤列表。属既有实现（早于本票），见 §8 后续项 |
| 安装 5 执行 | `#s-progress` | `install-05-progress.png` | 进度条、步骤行（名称/说明/胶囊）、实时日志、暂停自动滚动按钮一致；真机 4 步（main/config/gateway/extras）为所选组件对应计划，原型示例含 TTS/ASR 5 步 |
| 安装 6 结果 | `#s-result` | `install-06-result.png` | `.card`+`.kv`+复制按钮、`pre` 转写片段、底部操作一致；真机多「步骤结果」卡（交互稿/规格要求），按钮文案为「退出服务」（规格要求；原型示例为「完成」）；数据为真机实际值 |
| 卸载 1 检测 | `prototype/uninstall.html` `#s-detect` | `uninstall-01-detect.png` | 表格、胶囊、按钮一致；真机按实际检测显示网关已安装、TTS/STT 未检测到、既有 ASR 已安装；顶栏仅显示 IP（卸载检测无 OS items，原型显示 OS 名，见 §8） |
| 卸载 2 清单 | `#s-select` | `uninstall-02-select.png` | `.choice` 卡、已安装/未安装胶囊、禁用项一致；真机取消 ASR 勾选后仅保留网关，符合“取消勾选表示保留”；卡片描述为通用文案（原型示例带具体名） |
| 卸载 3 选项 | `#s-options` | `uninstall-03-options.png` | 默认态截图 `uninstall-03-options-default.png` 与原型一致；真机勾选删除数据后出现「我确认删除数据目录」卡片（交互稿/规格要求的二次确认，原型静态图未画该状态）；「下一步」在确认前禁用 |
| 卸载 4 确认 | `#s-summary` | `uninstall-04-summary.png` | 行/影响范围/危险按钮一致；真机按本次选择为 4 行（网关/单元/测试程序目录/测试数据目录），未包含保留的 ASR 容器行（原型示例多选 ASR） |
| 卸载 5 执行 | `#s-progress` | `uninstall-05-progress.png` | 与原型同结构（进度条、步骤列表、实时日志）；步骤详情「清理程序文件」固定列出 4 个目录文案与本次仅选网关不一致，见 §8 P3 |
| 卸载 6 结果 | `#s-result` | `uninstall-06-result.png` | 行/胶囊/操作一致；真机为成功结果（网关与程序数据「已删除」、TTS/STT「保留/未安装」、ASR「按选择保留」），原型示例为含 ASR 失败项的演示态 |

结论：12 屏均复用原型组件与 token，无 ticket 11 新增的自创控件、颜色或 token；与静态原型示例的差异来自真实主机数据、所选组件/保留项与交互稿要求的动态状态（二次确认、步骤结果卡、退出服务），以及下方记录的既有实现差异。

## 8. 发现与后续项

1. **交付产物过期（已在本票内修复路径）**：09 预构建交付包（2026-12-20 03:37）缺少 item 98 的 `find_delivery_file` 修复（`$SCRIPT_DIR/main|voice`）与 item 99 的前端预填/目录选择，直接从交付根启动 WebUI 时 main 步骤失败。源码在当前基线已修复；本次以当前源码刷新交付包并通过真机验收，并新增 `driver-install-flat-delivery` 回归测试防再回归。建议后续从当前基线重新生成/替换交付产物（`packaging/build/nanobot-delivery-v0.4.2.tar.gz` 等）。
2. **P3 · 卸载执行屏文案误导**：`install-stack-driver.sh` 的 `driver_step_detail()` 在 `purge` 分支固定打印 `程序目录：PREFIX、TTS_DIR、STT_DIR、ASR_DIR（数据目录：…）`，与本次实际选择的组件/保留项无关；真机截图 `uninstall-05-progress.png` 中仅卸载网关并保留 TTS/STT/ASR 时仍列出全部四个目录。实际删除按 `UNINSTALL_PURGE` 只作用于所选组件（后验：TTS/ASR 目录与健康检查完好）。建议新票或回对应票修正为按 `UNINSTALL_PURGE` 列出，避免操作员误判删除范围。
3. **P3 · 交付校验计数本地化**：`packaging/build-delivery.sh --check` 用 `grep -c ': OK$'` 统计校验通过数，在中文 locale 下 `sha256sum -c` 输出「成功」，导致日志显示「0 个文件按顶层 SHA256SUMS 校验」（退出码仍为 0）；`LC_ALL=C` 实测 35/35 OK。建议后续回对应票改为 `LC_ALL=C sha256sum` 或同时匹配本地化输出。
4. **P3 · 界面与静态原型的既有内容差异**（非本票引入、无新 token/控件）：安装确认屏为事实行而非原型的「将执行」步骤列表；安装结果屏多「步骤结果」卡且按钮为「退出服务」（原型示例为「完成」）；安装检测屏按 item 98 增加 `/dev/mxcd` 与端口占用明细；卸载检测顶栏无 OS 名（卸载检测无 items）；卸载清单卡使用通用描述。建议由对应实现票/新票决定是否与原型文案/内容对齐。
5. **真机验证脚手架说明（环境限制，非产品缺陷）**：主机 Chrome 158 headless 在无桌面 keyring 的 root shell 中首次请求会卡在 cookie 加密密钥加载，需 `--password-store=basic`；空闲页面截图需外部帧驱动（探针内 `Page.startScreencast`）避免 `Page.captureScreenshot` 等待。均为验证脚本参数，与安装器 WebUI 无关。另因 firewalld 仅放行既有端口，浏览器探针直接在主机上访问 `http://192.168.12.26:8091`，也如实覆盖了非安全上下文下的复制回退路径。

## 9. 证据清单（本地目录）

根目录：`/Users/ftl/.orca/bots/qa-butler/evidence/kylin-iw11-20261221/`

| 路径 | 内容 |
|---|---|
| `baseline-*`、`post-*`、`baseline-vs-post.txt`、`after-cleanup-host.txt` | PM2 jlist（原始与规范化）、dump.pm2 基线与 SHA、systemd/端口/docker/目录哈希快照、对照结论、清理后复核 |
| `attempt-09-prebuilt/` | 09 预构建包失败证据：安装进程截图、探针日志、task.log、server 请求日志、09 交付 `SHA256SUMS` 与关键哈希 |
| `run-clean/probe-install.log`、`probe-install-results.json` | 安装阶段探针 53 项逐项结果与数据（含鉴权、检测、表单、摘要、结果、复制、日志、报告、主机期间状态、退出） |
| `run-clean/install-*.png`、`install-report.{downloaded,server}.md`、`install-copy-results.json`、`install-log-*.txt`、`install-state.json`、`during-install-*`、`after-exit-processes-install.txt`、`webui-*install*` | 安装 6 屏截图与附加状态/证据 |
| `run-clean/probe-uninstall.log`、`probe-uninstall-results.json` | 卸载阶段探针 38 项逐项结果与数据 |
| `run-clean/uninstall-*.png`、`uninstall-report.{downloaded,server}.md`、`uninstall-log-*.txt`、`uninstall-state.json`、`after-uninstall-*`、`after-exit-processes-uninstall.txt`、`webui-*uninstall*` | 卸载 6 屏截图与附加状态/证据 |
| `prototypes/proto-*.png`、`comparisons/compare-*.png`、`prototype-static-audit.txt` | 原型参考渲染、12 屏并排对照图、token/class/断点/外链静态审计 |
| `local-tests/`、`kylin-delivery-sha256-check.log`、`run-clean/delivery-rebuilt-sha256-check.log`、`delivery-rebuilt-SHA256SUMS.txt` | 本地测试（install-stack 221/0、delivery 16/0、test_http 45/45、test_state 43/43）与交付清单校验 |
| `iw11_real_probe.mjs` | 真机 CDP 探针脚本（安装/卸载两阶段、可复跑） |
| `run-first-attempt/`、`harness-diagnostics/` | 首次探针因断言/报告字段与页面帧节流产生的中间尝试与 Chrome netlog 诊断（最终结论以 `run-clean/` 为准） |
