# 08: WebUI 卸载六屏与卸载任务

**What to build:** 在同一个 WebUI 里加卸载模式：顶栏胶囊切换（切换前确认重置未提交表单），六屏为检测本栈组件、组件清单（默认全选，取消即保留）、删除选项（程序文件默认否；数据目录默认否且需二次确认并显示路径）、摘要（列出 PM2 应用 / systemd 单元 / 容器 / 目录，注明不动其他 PM2）、执行、结果（已删除 / 保留 / 失败）。卸载复用安装的任务锁、事件、日志、刷新恢复和结果下载，只是 `mode=uninstall`；页面形态对照 `uninstall.html` 原型。

**Blocked by:** 04, 07

**Surface:** ui

**Design:** `.scratch/install-webui/prototype/design-delta.md @ e9fd636`

**模块:** `packaging/webui/server/`、`packaging/webui/app/`、`packaging/webui/tests/`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/08-webui-uninstall

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

- [ ] 模式切换会重置未提交表单并需确认；步骤条切换为卸载六步。
- [ ] 检测清单默认全选，取消勾选表示保留，不进入摘要；未安装组件不出现或置灰。
- [ ] 数据目录删除未二次确认时不能前进；程序文件删除默认关闭；摘要显示实际路径。
- [ ] 摘要列出将删除的 PM2 应用、systemd 单元、容器、目录，并注明不影响其他 PM2 应用。
- [ ] 执行屏复用进度、日志、失败操作与刷新恢复；结果分已删除、保留、失败。
- [ ] 外部同名 PM2 应用被拒绝并保留，结果显示为失败；客户端不能传删除路径。
- [ ] HTTP 黑盒测试覆盖保留、程序文件删除、数据目录删除与外部 PM2 场景；前端纯函数测试通过。

**Part of:** `.scratch/install-webui/spec.md`

## Out of Scope

- 安装流程（06、07）。
- 卸载非本栈应用。

**风险**

- 数据目录删除不可恢复；默认关闭与二次确认不能被前端状态绕过，后端必须以服务端状态为准。
