# 04 — 执行引擎：编排现有脚本、进度与失败重试

**What to build:** 步骤模型 `detect()` + `run()`，调用现有入口而不复制逻辑：主包 `install.sh`/`install-interactive.sh --yes`、PM2 常驻 `install-voice.sh`、ASR `start-asr.sh`。已就绪步骤显示跳过；执行时显示逐项状态与耗时、总进度；失败时提供重试/跳过/查看日志/中止。

**Blocked by:** 03

> 🟢
**Status:** done

- [x] 步骤注册表与顺序：检测 → 主包 → extras → 配置初始化 → 网关 → TTS → ASR → PM2 接管
- [x] 每步 `detect` 返回 ready/skip/blocked；`run` 调用现有脚本并采集输出
- [x] 配置修改前备份 `config.json.bak-<时间戳>`，写入后 JSON 校验
- [x] 失败菜单：重试该项 / 跳过继续 / 查看日志 / 中止
- [x] 跳过项在报告中标记为失败或跳过
- [x] 全程不调用 `pm2 save/resurrect/kill/delete all/update/startup`；同名外部 PM2 应用时该步拒绝执行
- [x] 重复运行时已就绪步骤全部跳过，不改动文件

## 验证记录（2026-12-16，Kylin V11 + N260）

- 全新实例：`--yes --components main --prefix /tmp/nb-wiz-test --data-dir /tmp/nb-wiz-data --gw-port 18831 --ws-port 18832` → 36 秒内 main/config/gateway 三步全部 `done`；`http://127.0.0.1:18831/health` 返回 ok。
- 最小配置正确写入 `gateway 18831` 与 `websocket 192.168.12.26:18832`。
- 第二次运行：main/config/gateway 全部 `skipped`（幂等）。
- 网关归属检测：通过 `/proc/<pid>/environ` 中的 `_NANOBOT_BACKGROUND_LOG_PATH` 匹配数据目录，避免把其他实例误判为本实例。
- 同名容器保护：ASR 重建前校验容器镜像属于 `vllm-metax`，否则拒绝删除。
- 测试实例已停止并清理，18831/18832 已释放。

## 发现（已在 ticket 05 处理）

远程浏览器扩展要通过 `http://<主机IP>:8765/webui/bootstrap` 取 token 时，官方包的 `is_local_browser_request` 只允许本机回环；`.26` 现有部署是对已安装的 `nanobot/webui/http_utils.py` 打了本地补丁（直接返回 True，旁边留 `.bak` 可还原），仓库源码没有该补丁。经用户确认，已在 ticket 05 做成显式选项 `--lan on|off`（带备份、可还原、需重启网关）。
