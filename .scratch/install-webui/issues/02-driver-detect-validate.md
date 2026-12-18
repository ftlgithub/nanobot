# 02: 驱动骨架：`--driver --action detect|validate`

**What to build:** `install-stack.sh` 支持 `--driver --action detect` 和 `--driver --action validate`：stdout 逐行输出 NDJSON（首行 `hello`、末行 `end`，中间 `items` / `components` / `field`），让 WebUI 拿到检测结果、组件可用性与字段级校验，而不解析人类文本。驱动实现放在同级新文件 `install-stack-driver.sh`，只在 `--driver` 时被 source；入口只多 flag、source 与装配。共享金样本 `packaging/webui/tests/fixtures/protocol-v1.jsonl` 供 shell 与 Python 两侧编解码测试共用。

**Blocked by:** 01

**Surface:** backend

**Design:** n/a

**模块:** `packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/tests/install-stack.test.sh`、`packaging/webui/tests/fixtures/protocol-v1.jsonl`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/02-driver-detect-validate

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] `--driver --action detect` 每行都是合法 JSON，首行 `hello`、末行 `end`；事件含检测项（id/label/value/state=ok|warn|blocked/reason，适用时 component）与组件可用性及原因。
- [ ] `--driver --action validate` 对允许列表字段返回 `{field,ok,reason}`；非法端口、网关与 WS 相同、不可写路径、缺 TTS/ASR 目录或模型、不可用镜像时，原因与 TUI 一致。
- [ ] 驱动代码只在 `--driver` 下被 source；不开驱动时 `install-stack.sh` 的 stdout/stderr、退出码与现在一致（回归测试断言）。
- [ ] 驱动模式隐含非交互，不读取 TTY、不弹 whiptail、不写任何安装文件（detect/validate 只读）。
- [ ] shell 侧测试读取共享金样本，不另写一套自洽的期望值。
- [ ] 不新增第三方依赖。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 执行安装/卸载（03、04）。
- WebUI 服务（05）。
