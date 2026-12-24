# 09: 安装默认关闭网关认证（新增默认值 `websocketRequiresToken:false` + 局域网 bootstrap 默认开放）

**What to build:** 现在全新安装（`install-stack.sh --yes --components main`）生成的 `$DATA_DIR/config.json` 只有 `gateway.host` 与 `channels.websocket.host/port`，没有 `websocketRequiresToken`（代码默认 `true`）；`--lan` 默认 `ask`，非交互等价 `none`，因此不跑局域网 bootstrap 放行补丁。两处叠加的结果是：装完网关从另一台机器访问 `/webui/bootstrap` 必然 403 `bootstrap is localhost-only`，扩展装好也连不上（2026-12-24 Kylin 全新安装实测；12-21 那次是靠手工改 `websocketRequiresToken:false` 再手工跑 `--lan on` 才通的，重装即丢）。本票把「装完即可用」变成安装器的默认行为：新配置写入 `"websocketRequiresToken": false`，局域网 bootstrap 放行改为默认步骤，`--lan off` 作为显式收回（移除放行并把该键改回 `true`）；已有配置只在键缺失时补默认值、键存在则保留现场设置；同步向导文案、WebUI 参数页默认标签、`--help`、文档与测试。注意扩展侧 `content/websocket.js` 是**无条件**先 `GET /webui/bootstrap` 再拿 `ws_url`/`api_token` 连 WS 的，所以只关 token 不够、只打补丁也不够，两处必须同时生效。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`LAN_MODE` 默认值、`run_config`/新增配置默认值步骤、`run_lan`/`run_lan_restore`、plan/summary/help 文案）、`packaging/webui/app/state.js`（`lan_mode` 选项文案）、`packaging/install-stack-driver.sh`（`lan` 步骤 detail/impact）、`packaging/tests/install-stack.test.sh`、`packaging/tests/delivery.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`、`INSTALL-STACK.ai.md`、`交付说明.md`、`测试验收指南.zh-CN.md`

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（黑盒桩运行时，基线 368/0；现有 LAN 用例在第 10 节 `reset_case lan`，`:580`/`:581`）、`bash packaging/tests/delivery.test.sh`（基线 40 条）、装后 `python3 -c` 读 `config.json` 断言键值

**Worktree:** /Users/ftl/orca/workspaces/nanobot/09-install-default-auth-off

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://git.dacentsoft.com:20443/cloud-ops/aiinfra/nanobot/projects/nanobot/-/merge_requests/5

## 默认值口径（本票要实现的语义，不要自行放宽或收紧）

- **全新安装（无 `--lan` 参数，含 `--yes` 与非交互）**：`config.json` 写入 `"websocketRequiresToken": false`；同一轮里默认执行局域网 bootstrap 放行（等价的 `lan` 步骤），网关在放行后重启。
- **已有 `config.json` 复用/升级**：只在该键**缺失**时补 `false`（写前备份 `config.json.bak-install-stack-<ts>`，其它键不动，写入后用 `json.tool` 校验）；键已存在则**保留现场值**——是 `true` 就不改，只在输出里明确提示「检测到 `websocketRequiresToken: true`，已保留；如需扩展开箱可用请改为 `false` 或重跑 `--lan on`」。
- **显式 `--lan on`**：把该键确保为 `false`（改前备份），并确保放行补丁存在（现状的 marker 逻辑与 `detect_lan` 的「补丁晚于网关启动」判定保持不变）。
- **显式 `--lan off`**：移除放行补丁**并**把该键改回 `true`（改前备份），网关重启；`--lan off` 之后系统应回到「仅本机、需 token」的状态。`detect_lan_restore` 的语义不变。
- **幂等**：重复运行不产生多余备份、不改动已符合默认值的内容；第二次运行 `--yes --components main` 应在「配置默认值」这一步判为已就绪而跳过。

## 验收

- [ ] **新装默认**：`--yes --components main --prefix <tmp>/prefix --data-dir <tmp>/data ...`（不带 `--lan`）跑完后，`python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["channels"]["websocket"]["websocketRequiresToken"])' <tmp>/data/config.json` 输出 `False`；`http_utils.py` 里存在 `nanobot-install-stack: LAN bootstrap` 标记；网关启动时间晚于补丁写入时间（沿用 `detect_lan` 的判定）。
- [ ] **旧配置·键缺失**：预置一份没有该键的 `config.json`，装完键变为 `false`、生成了 `.bak-install-stack-*` 备份、其它键与顺序语义不变（内容按 JSON 比较，不按字节比较）。
- [ ] **旧配置·键为 `true`**：保留 `true` 不动、无额外备份，输出里有明确提示与改法；此时不得静默放行（放行仍按 `--lan` 口径决定，避免「配置说关了、补丁却开着」）。
- [ ] **`--lan on` 强制开放**：既有 `true` 被改为 `false`（有备份）、补丁存在、网关重启。
- [ ] **`--lan off` 完整收回**：补丁移除 + 键变回 `true`（有备份）+ 网关重启；连续执行 `--lan off` 两次不报错、不产生多余备份。
- [ ] **幂等**：连续两次默认安装，第二次「配置默认值 + 局域网放行」都判为已就绪并跳过（日志/报告可见），`config.json` 与 `http_utils.py` 的标记不变。
- [ ] **文案与入口一致**：`--help` 的 `--lan` 说明（现 `:279`「默认不改变现状」）改为默认开放并提示「接口无鉴权、仅限可信内网」；交互式菜单默认项与「保持现状」选项的处理符合上面的口径；plan/summary/report 的局域网条目与实际执行一致（默认开放时摘要里必须出现「开放局域网网关访问（无鉴权…）」）；`install-stack-driver.sh` 的 `lan` 步骤 detail/impact 文案同步；WebUI 参数页 `lan_mode` 的空值标签（现 `packaging/webui/app/state.js:100`「默认（保持现状）」）改为「默认（开放局域网访问）」。
- [ ] **测试**：`packaging/tests/install-stack.test.sh` 增加覆盖上面 1–6 的用例（含备份文件存在性、键值断言、第二次运行的幂等断言），全量 `bash packaging/tests/install-stack.test.sh` 全绿（基线 368，新增后数字以实测为准）；`bash packaging/tests/delivery.test.sh` 全绿（基线 40）。
- [ ] **文档**：`INSTALL-STACK.zh-CN.md`（`--lan` 默认值、LAN 小节、安全提示）、`INSTALL-STACK.ai.md`（同口径的代理指令）、`交付说明.md`（安装默认行为一句话 + 安全边界）、`测试验收指南.zh-CN.md`（验收项：装后 config 键为 false、外部机器 `/webui/bootstrap` 返回 200；`--lan off` 后回到 403/需 token）四处同步；并在 `delivery.test.sh` 增加一条文档断言，钉住「`websocketRequiresToken` 默认 `false`」「局域网默认开放」「`--lan off` 收回」「无鉴权仅限可信内网」这几处关键表述。
- [ ] **不越界**：不改 `nanobot/` 产品代码（网关仍然只在 `tokenIssueSecret`/`token` 或本机请求时放行 bootstrap，本票靠安装器写配置 + 打放行补丁），不重建 `main/` 离线包，不改 Kylin 现场，不重出交付包。

**Part of:** `.scratch/install-wizard/spec.md`（story 31 与「默认关闭网关认证」实现决定）

## Out of Scope

- 改网关产品默认（例如给 `websocketRequiresToken` 换默认值，或给 `is_local_browser_request` 加正式配置开关）——那会动 `nanobot/` 源码、要重建 `main/` 离线包，需另立产品票。
- 用 `tokenIssueSecret` 做局域网鉴权的方案（扩展现在不带任何认证头请求 `/webui/bootstrap`，走这条路要同时改扩展，属另一件事）。
- 重建离线包与重出交付包、更新送测单 964 与 Kylin 上传：本票只改安装器与文档；R3 重出票（`install-wizard/08`）已于 2026-12-23 合并（交付包 R4 `140f9cd8…`），**不含本票改动**，需要时另开一版重出票（R5）把它带上。
- 真机复验：本票只做本机黑盒测试；Kylin 上「装完外部机器 `/webui/bootstrap` 200、`--lan off` 后回到 403」两个方向留给下一版重出票的 qa 阶段。
- 12-23 那次「LAN bootstrap 403 不动」的历史决定：已被 owner 2026-12-24 的新口径覆盖，不需要回滚任何旧票（那张票当时已删除）。

## 风险

- 放行补丁替换的是**共享函数** `is_local_browser_request`（`nanobot/webui/http_utils.py`），它同时被 `settings_routes` 的仅本机动作与 `ws_http` 的若干本地判定使用：默认开放等于把这些判定也放宽到局域网。这是 owner 要的「开箱可用」的直接代价，必须在四处文档里写明「接口无鉴权、仅限可信内网、配合防火墙白名单」，且 `--lan off` 必须真的收回。
- 补丁写在 `$PREFIX/python/.../site-packages/nanobot/webui/http_utils.py`：重装或升级 wheel 会覆盖它，所以只能在「每次安装」时重打（现有 marker + `detect_lan` 已按此设计，本票不要把补丁挪到一次性脚本里）。
- 只改配置或只打补丁都不成立：仅 `websocketRequiresToken:false` 时 `/webui/bootstrap` 仍 403（`ws_http.py` 的 localhost-only 分支与 token 无关），仅打补丁时扩展仍走 token 流程且可能 401。验收里两处都要断言。
- 旧配置里键为 `true` 时保留现场值是刻意的（不覆盖别人的安全设置），但会让人误以为「装了没生效」——提示文案必须写清怎么改，否则现场又回到手工排查。
- `packaging/tests/delivery.test.sh` 已到 40 条（07/08 的断言都在里面）：新增文档断言时按现有 `check "..."` 风格追加，跑全量确认没有打红别人的用例。

## Review Digest
- 改动面：12 文件 +445/−137（非测试 9 文件 +299/−124）；MR !5 head `09ba5414f` / base `sync/v0.4.2`，diff 无票面文件、无 `nanobot/` 产品代码
- 风险点：`auth_intent` 单一意图同时驱动 `websocketRequiresToken` 与 `http_utils.py` 放行补丁；默认开放等于放宽 `is_local_browser_request` 的全部调用方，仅限可信内网，`--lan off` 双向收回
- 证据：验收 10/10 逐条核对；隔离 worktree `install-stack.test.sh` 436/0、`delivery.test.sh` 41/0、`model-e2e.test.sh` 49/0/1、`test_state.mjs` 62/62、webui python 103 OK；反证 `auth_intent` 恒 `keep` → 414/22，去 `run_lan` 重启 → 恰 1 红，均还原复绿；0 未解决线程、无 CI、`review-gate.sh` pass
- 建议先测：新装默认 `websocketRequiresToken=false` + marker + 摘要/报告开放条目；旧配置键缺失/键 `true`/`--lan on`/`--lan off`/二次运行幂等（10a–10e）；交付目录含 `install-stack-config.sh` 与四处文档断言
- 已知未覆盖：`state.js:602` WebUI 确认摘要仍写「网关保持现状」、另三份交付文档仍写「默认保持现状」（不阻塞，见交接）；Kylin 真机双向 200/403 与 R5 重出按 Out of Scope 归 `install-wizard/10`
- 建议结论：APPROVE（建议），MR !5 review note `12560` @ `09ba5414f`
- QA 建议：full（非测试 9 文件 +299/−124 > T0，含安装器默认安全策略变更）

## 交接（review → qa）

- 阶段：review → qa（首评 APPROVE 建议，无 Blocker；review 侧不合并，merge 归 merge-butler）
- MR：内网 MR !5 head `09ba5414f` / base `sync/v0.4.2`，OPEN、无冲突、0 未解决线程、无 CI、review note `12560`（`## 评审结论：APPROVE（建议）`）
- 结论：**APPROVE（建议）**；10/10 验收逐条核对通过；两处反证确认新用例承重（22 红 / 1 红），还原复绿
- 独立复核：隔离 worktree 实跑 `install-stack.test.sh` 436/0、`delivery.test.sh` 41/0、`model-e2e.test.sh` 49/0/1、`test_state.mjs` 62/62、webui python 103 OK，与 Worker Report 一致；`review-gate.sh` rc=0 pass
- 不阻塞建议修：`packaging/webui/app/state.js:602` 的 `facts()` 对 `lan_mode=""` 仍输出「网关保持现状」，与参数页新标签「默认（开放局域网访问）」及实际默认开放矛盾（`test_state.mjs:314,1492` 同钉旧文案）；`INSTALL-WIZARD.zh-CN.md:43,125`、`INSTALL-WEBUI-WIZARD.zh-CN.md:129`、`CONFIG-STACK.zh-CN.md:227` 仍写「默认保持现状」（票面四份文档之外）
- 不阻塞 Nit：`delivery.test.sh:207` 文档断言只 grep `websocketRequiresToken` 未钉 `false` 取值；备份名按秒时间戳，同秒连续改键会覆盖前一份 `.bak-install-stack-*`
- 复验建议（qa）：按票面验收 1–9 与 `测试验收指南.zh-CN.md` 第 12 项；真机 Kylin 外部机器 `/webui/bootstrap` 200、`--lan off` 后 403/需 token 与 R5 重出按 Out of Scope 留 `install-wizard/10`
- QA: full

## Worker Report

tests: install-stack 436/0；delivery 41/0；model-e2e 49/0/1；webui state 62；webui python 103
tdd: seam=bash packaging/tests/install-stack.test.sh。先加 10a–10e 用例（默认安装/键缺失/键为 true/--lan on/--lan off+幂等），实测 18 项红：websocketRequiresToken 未写入、无备份、无 auth_default 步骤、无 LAN 补丁、摘要/报告无开放条目、网关未 restart；实现后同一命令 PASS=436 FAIL=0，另跑 delivery/model-e2e/webui 全绿
design-delta: Design=n/a（票面写 n/a）。按模块逐项：install-stack.sh 的 LAN_MODE 默认值、plan/summary/help/交互菜单、新增配置默认值步骤、report 与 run_config 通过；webui/app/state.js 的 lan_mode 空值标签通过；install-stack-driver.sh 的 lan 步骤 detail/impact 通过（并新增 auth_default 标题/详情）；install-stack.test.sh 与 delivery.test.sh 通过；四处文档通过。唯一偏差：为通过既有「install-stack.sh ≤2000 行」与「不在向导内联 JSON 合并」结构守卫，把网关访问/认证默认值逻辑抽到新模块 packaging/install-stack-config.sh，并同步 build-delivery.sh（交付必需文件/manifest/权限）、model-e2e 夹具与 flat-delivery 用例
