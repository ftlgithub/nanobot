# 07: WebUI 安装任务：执行 / 结果 / 恢复

**What to build:** 从确认页开始一次真实安装任务：服务端单任务锁保证同一时间只有一个安装；后端以 argv 数组启动驱动脚本，消费 NDJSON 事件并维护步骤、进度、日志缓冲与最终结果；执行屏显示进度条、百分比、耗时、每步状态与实时日志（可暂停自动滚动）；失败时可重试该项、跳过继续、查看日志或中止；刷新页面后从服务端恢复；结果屏显示汇总、服务地址、恰好三项扩展配置值、转写 JSON，支持复制、下载 Markdown 报告、查看完整日志与退出服务。

**Blocked by:** 03, 06

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/task.py`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/07-webui-install-task

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 开始任务后再次请求开始返回 409，另一个标签页只看到进度、不能重复启动。
- [ ] 步骤状态、耗时、总进度与日志随事件更新；日志轮询按偏移不丢行；自动滚动可暂停/恢复。
- [ ] 失败时 `retry` / `skip` / `abort` 从页面发出并到达驱动 stdin，页面状态与驱动最终状态一致。
- [ ] 执行中刷新页面后恢复步骤、进度与日志位置，不重复启动子进程。
- [ ] 结果页显示退出码、服务地址、三项扩展配置值（平台地址不显示）、转写 JSON；复制、报告下载、完整日志、退出服务均可用。
- [ ] 中止或退出服务后子进程不残留；`--keep-alive` 语义正确。
- [ ] HTTP 黑盒测试用 `INSTALL_STACK_BIN` 桩驱动覆盖以上路径；状态纯函数测试通过；无外部资源。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 卸载任务（08）。
- 修改安装脚本的步骤逻辑（01–04 已完成）。

**风险**

- 子进程终止与日志关闭顺序不当会留孤儿进程；测试要断言进程组已结束。
