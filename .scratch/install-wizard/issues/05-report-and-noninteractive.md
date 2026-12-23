# 05 — 结果报告与非交互模式

**What to build:** 结束屏与 Markdown 报告生成；`--yes` 非交互模式完整参数化。

**Blocked by:** 04

> 🟢
**Status:** done

- [x] 报告 `/tmp/install-report-<时间戳>.md`（`--report-dir` 可覆盖）：环境摘要、步骤与状态、服务地址、扩展四项配置值、网关转写 JSON 片段、失败项与日志路径
- [x] 结束屏展示地址、扩展配置、转写片段与报告路径
- [x] `--yes` 参数：`--components`、`--pm2`、`--prefix`、`--data-dir`、`--gw-port`、`--ws-port`、`--tts-host`、`--asr-gpu`、`--asr-port`、`--report-dir`（另加 `--lan`、`--platform-url`、`--resident`、`--tts-dir`、`--asr-dir`、`--asr-model-dir`）
- [x] `--yes` 下不再提问，使用默认值或显式参数；输出结构化摘要
- [x] 退出码：0 全部成功、1 至少一项失败、2 参数错误

## 追加需求：局域网开放作为显式选项（2026-12-17）

用户确认需要该选项。实现为 `--lan on|off`：

- `on`：在已安装的 `nanobot/webui/http_utils.py` 末尾追加带标记的覆盖块（允许非回环 peer 访问 `/webui/bootstrap`），原文件先备份为 `*.bak-install-stack-<时间戳>`，随后重启网关使补丁生效；
- `off`：移除标记块并重启网关，恢复官方默认的仅本机行为；
- 不带参数时交互式询问「保持现状 / 开放 / 关闭并还原」，非交互模式默认保持现状；
- 步骤 `lan` / `lan_restore` 具备幂等检测：文件已打补丁但网关进程早于补丁时判定为未就绪并重启。

## 验证记录（2026-12-17，Kylin V11 + N260）

- 全新实例（`/tmp/nb-wiz-test`，18831/18832）：`--lan on` 后从另一台电脑访问 `http://192.168.12.26:18832/webui/bootstrap` 由 403 变为 **200**（临时防火墙放行 18832）。
- 再执行 `--lan off`：步骤 `lan_restore` 执行，重启后同一地址恢复 **403**（官方默认）。
- 报告生成正确：环境摘要、4 个步骤状态、服务地址、扩展四项配置值、转写 JSON 片段、失败项；输出 `RESULT: components=... steps=... failed=0 report=...`。
- 测试实例与临时防火墙规则已清理，18831/18832 已释放。
- 期间修正：`detect_lan_restore` 返回值语义写反（检测函数返回 0 表示“就绪、跳过”）。
