---
contract: 20261224-1030-install-default-auth-off.md
project: nanobot
slug: install-wizard
from: spec-butler
created: 2026-12-24T11:20+08:00
---

# 回执：安装默认关闭网关认证（扩展开箱可用）

- 契约正本已读：`.scratch/install-webui/intake/20261224-1030-install-default-auth-off.md`（commit `5bc593695`）。
- 裁定来源：owner 2026-12-24「在安装的时候默认关闭认证」，与契约方向一致，无新增决策点；本回执只把「落点」定死。
- 落地票：`.scratch/install-wizard/issues/09-install-default-auth-off.md`（P1，`ready-for-agent`，单票可派，含安装器/向导/文档/测试四块）。
- 默认值口径（票面「默认值口径」段为准）：全新安装写 `channels.websocket.websocketRequiresToken: false` 且局域网 bootstrap 放行成为默认步骤；已有配置只在键**缺失**时补 `false`，键已存在则保留现场值并提示；`--lan on` 显式强制 `false`；`--lan off` 移除放行**并**把键改回 `true`（改前都备份）；重复运行幂等。
- 模块落点确认：`packaging/install-stack.sh`（`LAN_MODE` 默认值、配置默认值步骤、`run_lan`/`run_lan_restore`、plan/summary/help 文案）、`packaging/webui/app/state.js`（`lan_mode` 空值标签）、`packaging/install-stack-driver.sh`（`lan` 步骤文案）、`packaging/tests/install-stack.test.sh` 与 `delivery.test.sh`、四份交付文档。
- 技术路线确认：**不改产品代码**。网关侧 `/webui/bootstrap` 的放行判定与 `websocketRequiresToken` 语义都不动，仍然靠安装器写配置 + 在 `$PREFIX` 的 `site-packages` 上打既有的 `# nanobot-install-stack: LAN bootstrap` 补丁；因此不重建 `main/` 离线包。
- 为什么两者都要：扩展 `content/websocket.js` 无条件先 `GET /webui/bootstrap` 再拿 `ws_url`/`api_token`；只关 token 时该路由仍走 localhost-only 分支 403，只打补丁时扩展仍走 token 流程。验收同时断言两处。
- 发布去向：R3 重出票（`install-wizard/08`）已于 2026-12-23 合并（R4 交付包已上 Kylin、送测单 964 已更新），**R4 不含本票改动**；本票 `done` 后需新开一版重出票（R5）把默认值带进交付包，是否重出由 owner 定。

## 与契约的差异

- 契约「初步方向」里把 bootstrap 放行写成「`--lan` 默认 `on`，或合并进默认 main 步骤」二选一；本票定为「默认执行等价的 lan 步骤、`--lan off` 收回」，并把「已有配置复用」的三种情形（键缺失 / 为 `true` / 为 `false`）逐一写死，避免实现时各自理解。
- 契约提到的「必要时重出交付包/更新 sha（发布与否由 owner 定）」：R3 已合并，本票不承担重出；需要下一版重出票，已在票面 Out of Scope 与交接写明。
