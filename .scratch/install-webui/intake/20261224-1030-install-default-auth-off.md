---
project: nanobot
from: chief-butler
via: owner chat 2026-12-24
urgency: high
created: 2026-12-24T10:30+08:00
---

# 安装默认关闭网关认证（扩展开箱可用）

## owner 原话

> 2. 需要在安装的时候默认关闭认证

## 背景

- 2026-12-24 10:07 测试在 Kylin（192.168.12.26）全新安装到 `/root/dct-ai`，扩展从另一台机器连接报 403。实测 `GET http://192.168.12.26:8765/webui/bootstrap` → `403 bootstrap is localhost-only`。
- 根因不是 token 认证，而是两处默认值叠加：
  1. `install-stack.sh` 的 `run_config` 生成的最小 `config.json` 不含 `channels.websocket.websocketRequiresToken`，代码默认 `true`；旧现场可用的 12-21 配置里是手工写的 `"websocketRequiresToken": false`（见 qa-butler 证据 `evidence/kylin-delivery-02b904d3/config-before.json`）。
  2. `/webui/bootstrap` 对非 loopback 请求要求 `is_local_browser_request()` 为真，默认交付的 `nanobot/webui/http_utils.py` 只允许本机；12-21 现场靠 `install-stack.sh --lan on` 往 site-packages 追加的 monkey-patch 才能从局域网取到 token（同目录 `config-before.json` 配套补丁；install-wizard/04 说明）。
- 交付包默认 `--lan` 是 `ask`（非交互时等价 `none`，不改现状），所以每次重装/清装后两处手工改动都丢失，扩展再次 403。owner 12-23 曾决定「LAN bootstrap 403 不动、不出票」，本次因测试重装再撞到，owner 12-24 明确改为：安装时默认关闭认证。
- 今天已在 Kylin 临时恢复可用（`websocketRequiresToken: false` + 跑 `install-stack.sh --lan on`，网关 10:27 重启，外部 `/webui/bootstrap` 200、`/health` 200），但这是手动补丁，重装仍会丢。

## 初步方向（未拍板）

1. `install-stack.sh` 生成/合并默认配置时写入 `"websocketRequiresToken": false`（已有配置复用时也确保该键为 false 或以安装参数为准），并让默认安装同时具备局域网 bootstrap 访问能力（例如 `--lan` 默认 `on`，或把 bootstrap 放行合并进默认 main 步骤；保留 `--lan off` 作为显式收回开关）。
2. 交互式向导/WebUI 参数页的「局域网网关访问」默认值与提示文案同步调整（默认开放需明示「接口无鉴权、仅限可信内网」），`--help`/交付说明/测试验收指南同步。
3. 补 `packaging/tests/install-stack.test.sh`（及 driver/WebUI 参数校验若有断言）覆盖：全新安装后 `config.json` 含 `websocketRequiresToken:false`、安装后 `http_utils.py` 带 LAN 放行、`--lan off` 可关闭；必要时重出交付包/更新 sha（发布与否由 owner 定）。

## 交给 spec 的问题

- 按现有 slug（nanobot / install-wizard 或 install-webui）拆成一张可直接派的票，明确默认关闭认证的落点（config 生成 + `--lan` 默认值/patch 是否合并为默认步骤）、旧配置复用时的行为、`--lan off` 语义、文档/测试范围与是否需要重出交付包。

## 确认

- ack file: `20261224-1030-install-default-auth-off.ack`
