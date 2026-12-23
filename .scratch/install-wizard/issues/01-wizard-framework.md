# 01 — 向导框架：whiptail 封装、降级、日志

**What to build:** `install-stack.sh` 的基础框架：参数解析骨架、终端检测、UI 抽象层（`ui_msgbox`/`ui_yesno`/`ui_checklist`/`ui_inputbox`/`ui_gauge`/`ui_text`）、`whiptail` 存在时使用图形框、缺失时降级为纯文本问答、日志文件与统一退出码。

**Blocked by:** 无

> 🟢
**Status:** done

- [x] 入口脚本 `install-stack.sh`，支持 `--version`、`--help`、`--check`、`--yes` 参数骨架
- [x] UI 抽象层：whiptail 路径与纯文本路径共享同一状态机
- [x] 80×24 终端适配，长文本可用滚动查看
- [x] 日志写入 `/tmp/install-stack-<时间戳>.log`，屏幕输出同时记录
- [x] 退出码约定：0 成功、1 至少一项失败、2 参数错误
- [x] 无 `whiptail` 时给出包名提示（Ubuntu `apt install whiptail`，Kylin `yum install newt`）但不执行

## 验证记录（2026-12-16）

- `bash -n` 通过。
- `--version` → `install-stack 0.1.0`；`--help` 输出用法。
- 未知参数与非法端口 → 退出码 2。
- 非 TTY 运行 → 自动纯文本模式，欢迎屏与占位安装屏正常，日志文件生成。
- `--check` → 占位检测屏，退出码 0（检测内容由 ticket 02 实现）。
