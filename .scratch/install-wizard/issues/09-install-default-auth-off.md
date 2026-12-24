# 09: 安装默认关闭网关认证（新增默认值 `websocketRequiresToken:false` + 局域网 bootstrap 默认开放）

**What to build:** 现在全新安装（`install-stack.sh --yes --components main`）生成的 `$DATA_DIR/config.json` 只有 `gateway.host` 与 `channels.websocket.host/port`，没有 `websocketRequiresToken`（代码默认 `true`）；`--lan` 默认 `ask`，非交互等价 `none`，因此不跑局域网 bootstrap 放行补丁。两处叠加的结果是：装完网关从另一台机器访问 `/webui/bootstrap` 必然 403 `bootstrap is localhost-only`，扩展装好也连不上（2026-12-24 Kylin 全新安装实测；12-21 那次是靠手工改 `websocketRequiresToken:false` 再手工跑 `--lan on` 才通的，重装即丢）。本票把「装完即可用」变成安装器的默认行为：新配置写入 `"websocketRequiresToken": false`，局域网 bootstrap 放行改为默认步骤，`--lan off` 作为显式收回（移除放行并把该键改回 `true`）；已有配置只在键缺失时补默认值、键存在则保留现场设置；同步向导文案、WebUI 参数页默认标签、`--help`、文档与测试。注意扩展侧 `content/websocket.js` 是**无条件**先 `GET /webui/bootstrap` 再拿 `ws_url`/`api_token` 连 WS 的，所以只关 token 不够、只打补丁也不够，两处必须同时生效。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`（`LAN_MODE` 默认值、`run_config`/新增配置默认值步骤、`run_lan`/`run_lan_restore`、plan/summary/help 文案）、`packaging/webui/app/state.js`（`lan_mode` 选项文案）、`packaging/install-stack-driver.sh`（`lan` 步骤 detail/impact）、`packaging/tests/install-stack.test.sh`、`packaging/tests/delivery.test.sh`、`packaging/docs/INSTALL-STACK.zh-CN.md`、`INSTALL-STACK.ai.md`、`交付说明.md`、`测试验收指南.zh-CN.md`

**测试 seam:** `bash packaging/tests/install-stack.test.sh`（黑盒桩运行时，基线 368/0；现有 LAN 用例在第 10 节 `reset_case lan`，`:580`/`:581`）、`bash packaging/tests/delivery.test.sh`（基线 40 条）、装后 `python3 -c` 读 `config.json` 断言键值

**Worktree:** /Users/ftl/orca/workspaces/nanobot/09-install-default-auth-off

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/33

## 默认值口径（本票要实现的语义，不要自行放宽或收紧）

- **全新安装（无 `--lan` 参数，含 `--yes` 与非交互）**：`config.json` 写入 `"websocketRequiresToken": false`；同一轮里默认执行局域网 bootstrap 放行（等价的 `lan` 步骤），网关在放行后重启。
- **已有 `config.json` 复用/升级**：只在该键**缺失**时补 `false`（写前备份 `config.json.bak-install-stack-<ts>`，其它键不动，写入后用 `json.tool` 校验）；键已存在则**保留现场值**——是 `true` 就不改，只在输出里明确提示「检测到 `websocketRequiresToken: true`，已保留；如需扩展开箱可用请改为 `false` 或重跑 `--lan on`」。
- **显式 `--lan on`**：把该键确保为 `false`（改前备份），并确保放行补丁存在（现状的 marker 逻辑与 `detect_lan` 的「补丁晚于网关启动」判定保持不变）。
- **显式 `--lan off`**：移除放行补丁**并**把该键改回 `true`（改前备份），网关重启；`--lan off` 之后系统应回到「仅本机、需 token」的状态。`detect_lan_restore` 的语义不变。
- **幂等**：重复运行不产生多余备份、不改动已符合默认值的内容；第二次运行 `--yes --components main` 应在「配置默认值」这一步判为已就绪而跳过。

## 验收

- [x] **新装默认**：`--yes --components main --prefix <tmp>/prefix --data-dir <tmp>/data ...`（不带 `--lan`）跑完后，`python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["channels"]["websocket"]["websocketRequiresToken"])' <tmp>/data/config.json` 输出 `False`；`http_utils.py` 里存在 `nanobot-install-stack: LAN bootstrap` 标记；网关启动时间晚于补丁写入时间（沿用 `detect_lan` 的判定）。
- [x] **旧配置·键缺失**：预置一份没有该键的 `config.json`，装完键变为 `false`、生成了 `.bak-install-stack-*` 备份、其它键与顺序语义不变（内容按 JSON 比较，不按字节比较）。
- [x] **旧配置·键为 `true`**：保留 `true` 不动、无额外备份，输出里有明确提示与改法；此时不得静默放行（放行仍按 `--lan` 口径决定，避免「配置说关了、补丁却开着」）。
- [x] **`--lan on` 强制开放**：既有 `true` 被改为 `false`（有备份）、补丁存在、网关重启。
- [x] **`--lan off` 完整收回**：补丁移除 + 键变回 `true`（有备份）+ 网关重启；连续执行 `--lan off` 两次不报错、不产生多余备份。
- [x] **幂等**：连续两次默认安装，第二次「配置默认值 + 局域网放行」都判为已就绪并跳过（日志/报告可见），`config.json` 与 `http_utils.py` 的标记不变。
- [x] **文案与入口一致**：`--help` 的 `--lan` 说明（现 `:279`「默认不改变现状」）改为默认开放并提示「接口无鉴权、仅限可信内网」；交互式菜单默认项与「保持现状」选项的处理符合上面的口径；plan/summary/report 的局域网条目与实际执行一致（默认开放时摘要里必须出现「开放局域网网关访问（无鉴权…）」）；`install-stack-driver.sh` 的 `lan` 步骤 detail/impact 文案同步；WebUI 参数页 `lan_mode` 的空值标签（现 `packaging/webui/app/state.js:100`「默认（保持现状）」）改为「默认（开放局域网访问）」。
- [x] **测试**：`packaging/tests/install-stack.test.sh` 增加覆盖上面 1–6 的用例（含备份文件存在性、键值断言、第二次运行的幂等断言），全量 `bash packaging/tests/install-stack.test.sh` 全绿（基线 368，新增后数字以实测为准）；`bash packaging/tests/delivery.test.sh` 全绿（基线 40）。
- [x] **文档**：`INSTALL-STACK.zh-CN.md`（`--lan` 默认值、LAN 小节、安全提示）、`INSTALL-STACK.ai.md`（同口径的代理指令）、`交付说明.md`（安装默认行为一句话 + 安全边界）、`测试验收指南.zh-CN.md`（验收项：装后 config 键为 false、外部机器 `/webui/bootstrap` 返回 200；`--lan off` 后回到 403/需 token）四处同步；并在 `delivery.test.sh` 增加一条文档断言，钉住「`websocketRequiresToken` 默认 `false`」「局域网默认开放」「`--lan off` 收回」「无鉴权仅限可信内网」这几处关键表述。
- [x] **不越界**：不改 `nanobot/` 产品代码（网关仍然只在 `tokenIssueSecret`/`token` 或本机请求时放行 bootstrap，本票靠安装器写配置 + 打放行补丁），不重建 `main/` 离线包，不改 Kylin 现场，不重出交付包。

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

## 交接（qa → merge）

- 阶段：merge → done
- MR：内网 MR !5 head `09ba5414f` / base `sync/v0.4.2`，OPEN、`merge_status=can_be_merged`、无冲突、`blocking_discussions_resolved=true`、无 CI；QA 结论走普通 note（非 DiscussionNote），未留可 resolve 线程
- 结论：**PASS_WITH_RISK (full) 10/10**；head 自测 `install-stack.test.sh` 436/0、`delivery.test.sh` 41/0、`model-e2e` 49/0/1、webui 62/64/39 全绿；三组反证承重（`auth_intent` 恒 keep → 9 红、`--lan off` 不改键 → 4 红、去掉放行后重启 → 1 红）
- 独立验证：不依赖 dev 测试桩的三套探针 48/0 + 42/0 + 26/0；行为口径（新装默认 `websocketRequiresToken=false` + 放行补丁 + 网关重启、旧配置键缺失/为 `true`、`--lan on|off`、二次运行幂等、菜单/`--help`/driver/WebUI 文案、四份文档）逐条对照
- 不阻塞·建议修（P2，可另开小票）：`keep` 路径不收回既有放行补丁——「先默认开放、后手改 `true`、再跑安装器」时补丁仍在、局域网 `/webui/bootstrap` 仍 200 并下发 `token`/`api_token`，而报告/摘要都写「未开放 bootstrap / 未开放局域网设置」。修法：`keep` 时若 `lan_marker_present` 要么一并收回，要么如实标注
- 不阻塞·P3：① macOS 上 `detect_lan` 依赖 `/proc`，`lan` 步永不判就绪，二次安装会多重启一次网关（补丁/配置不变；Linux 真机归 `install-wizard/10`）② 文档称「摘要/报告里提示改法」，报告行实际没有改法 ③ 文档示例 config 仍写 `"host": "127.0.0.1"` 却称「安装器默认生成上面的配置」（安装器写 `host_ip`）
- 证据：`~/.orca/bots/qa-butler/evidence/qa-nb-iw09-09ba5414f/`（`SUMMARY.md` + 三套探针源码与输出 + 各套件日志 + 反证日志 + `mr-5.json`）
- 未覆盖（按票面 Out of Scope 归 `install-wizard/10`）：Kylin 真机「外部机器 `/webui/bootstrap` 200 / `--lan off` 后 403」双向、R5 重出交付包、送测单 964 更新

## QA Evidence

- run `1798086443` · head `09ba5414f` · 2026-12-24 · tier full（`qa-tier.sh suggest`=T1 + review `full`，只升不降；预算 3600s，elapsed ≈1 700s）
- **结论：** PASS_WITH_RISK
- **范围：** full（10/10 验收逐条；本机黑盒 + 函数级独立探针；三组反证；四份文档 ↔ 行为对照；范围边界核对）
- 隔离环境：head `/Users/ftl/.qa-nanobot-iw09-09ba5414f`、base `68e4f75cd` `/Users/ftl/.qa-nanobot-iw09-base`、反证 `/Users/ftl/.qa-nanobot-iw09-cp`

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | 新装默认：`websocketRequiresToken=false` + `http_utils.py` 放行标记 + 网关启动晚于补丁 | ✅ | probe-b B1.1–B1.10（真跑向导：键/标记/摘要/报告/步骤结果/重启/无备份）；probe-a A1.1–A1.12（含 `detect_lan` 门关顺序三种分支） |
| 2 | 旧配置·键缺失：补 `false` + `.bak-install-stack-*` + 其它键不变 | ✅ | probe-a A2.1–A2.8（JSON 比较、备份字节、权限 640 保留）、A2b.1（`channels` 缺层自动补）、probe-b — |
| 3 | 旧配置·键 `true`：保留、无备份、有提示与改法、不静默放行 | ✅ | probe-a A3.1–A3.5（steps 不含 lan、计划项带改法）、probe-b B3.1–B3.7（无补丁、报告「保留现有设置」）；**残留补丁场景见下方 P2** |
| 4 | `--lan on` 强制开放：`true`→`false`（有备份）+ 补丁 + 网关重启 | ✅ | probe-a A4.1–A4.5、probe-b B5.1–B5.4（备份里仍是 `true`） |
| 5 | `--lan off` 完整收回 + 连跑两次不报错不多备份 | ✅ | probe-a A5.1–A5.8（补丁移除后源码可 parse、函数体唯一）、probe-b B4.1–B4.7（报告「仅本机」、第二次两步入 both ready） |
| 6 | 幂等：第二次默认安装两步入「已就绪、跳过」，配置与标记不变 | ✅（Linux 口径）/ ⚠️ macOS `lan` 步不判就绪（P3） | probe-a A6.1–A6.4（门关判定为真时不重写/不备份/不重启/标记不翻倍）、probe-b B2.1–B2.6 + NOTE B2.5 |
| 7 | 文案与入口一致：`--help`、交互菜单默认项/保持现状、plan/summary/report、driver、WebUI `lan_mode` 标签 | ✅ | probe-c C1.1–C1.8（pty 下回车取默认=开放、`保持现状`→读现有 config、非交互不弹）、C2.1–C2.4、C3.1–C3.3、C4.1–C4.2；probe-b B1.4/B1.5/B3.5/B3.6 |
| 8 | 测试：`install-stack.test.sh` 覆盖 1–6 且全绿、`delivery.test.sh` 全绿 | ✅ 436/0 · 41/0 | `iw09-install-stack-head.log`、`iw09-delivery-head.log`；另 `model-e2e` 49/0/1、webui 62/62+64+39；反证 cpA 427/9、cpB 432/4、cpC 435/1 |
| 9 | 文档四处同步 + `delivery.test.sh` 文档断言钉住关键表述 | ✅ | probe-c C5.1–C5.5、C5.7；交付目录断言在 `delivery.test.sh:206`（41 条全绿）；P3 见下 |
| 10 | 不越界：不改 `nanobot/`、不重建 `main/` 离线包、不重出交付包 | ✅ | probe-c C6.1–C6.3（`git diff base...head -- nanobot/` 空、`main/ voice/` 空、新模块进 `build-delivery.sh` 三处） |

**验证方式（不信任自测）**

- 三套独立探针不复用 dev 测试桩：`probe-a.sh` 直接 source head 的 `install-stack.sh`+`install-stack-config.sh`（只桩 `http_code`/`proc_start_epoch`/`restart`）48/0；`probe-b.sh` 真跑向导 7 个场景 42/0；`probe-c.sh` 26/0（pty 交互菜单 + 文案/文档/边界）。
- 反证证明新行为承重：`auth_intent` 恒 `keep` → 9 红（默认安装不再开放）；`--lan off` 的 `off` 分支 no-op → 4 红；去掉放行后的 `restart_gateway_if_running` → 1 红；三组均还原复绿。
- base 对照：`68e4f75cd` 的 `install-stack.sh` 只在补丁注释里出现该键、从不写入 config；base `install-stack` 400/0、`delivery` 40/0（票面写的基线 368 是写票时数字，本票 base 已含 07/08）。

**遗留风险：** 见交接里 P2（keep 路径不收回既有放行补丁、报告称「未开放 bootstrap」却局域网可 bootstrap 并下发 token/api_token；绕过办法 `--lan off`）与三条 P3（macOS `lan` 步不判就绪会多重启一次；报告缺少文档承诺的改法提示；文档示例 config 的 `host` 与安装器实际写入不一致）。阻塞项：无。

## Worker Report

tests: install-stack 436/0；delivery 41/0；model-e2e 49/0/1；webui state 62；webui python 103
tdd: seam=bash packaging/tests/install-stack.test.sh。先加 10a–10e 用例（默认安装/键缺失/键为 true/--lan on/--lan off+幂等），实测 18 项红：websocketRequiresToken 未写入、无备份、无 auth_default 步骤、无 LAN 补丁、摘要/报告无开放条目、网关未 restart；实现后同一命令 PASS=436 FAIL=0，另跑 delivery/model-e2e/webui 全绿
design-delta: Design=n/a（票面写 n/a）。按模块逐项：install-stack.sh 的 LAN_MODE 默认值、plan/summary/help/交互菜单、新增配置默认值步骤、report 与 run_config 通过；webui/app/state.js 的 lan_mode 空值标签通过；install-stack-driver.sh 的 lan 步骤 detail/impact 通过（并新增 auth_default 标题/详情）；install-stack.test.sh 与 delivery.test.sh 通过；四处文档通过。唯一偏差：为通过既有「install-stack.sh ≤2000 行」与「不在向导内联 JSON 合并」结构守卫，把网关访问/认证默认值逻辑抽到新模块 packaging/install-stack-config.sh，并同步 build-delivery.sh（交付必需文件/manifest/权限）、model-e2e 夹具与 flat-delivery 用例

## Outcome

MR !33 merged by merge-butler at df69158; tests: bash packaging/tests/install-stack.test.sh PASS
