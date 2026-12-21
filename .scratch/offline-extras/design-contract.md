# Design Contract · offline-extras（后端）

- Feature: nanobot 离线 Extras 包（`.scratch/offline-extras/spec.md`）
- Surface: **backend**（无 UI；命令行安装器 + 离线包，无页面、无设计 token、无原型）
- 性质：接口/模块契约，不改需求与验收。

## 1. 模块边界

| 模块 | 职责 |
|---|---|
| `packaging/extras/installer.py` | 全部安装逻辑（纯 stdlib，Python 3.8+，断网）；可单测 |
| `packaging/extras/install-extras.sh` | 薄包装：定位 `<prefix>/python/bin/python3` → `exec installer.py`，透传参数与退出码 |
| `packaging/extras/stage-assets.sh` | 从开发机/仓库收集 `assets/`（wheels、chart、skills、fastgpt-knowledge） |
| `packaging/extras/assets/` | `wheels/`、`cli-apps/`、`skills/`、`mcp/`、`SOURCES.md`（来源追溯） |
| `packaging/build-extras.sh` | 组装 `nanobot-extras-<version>.tar.gz` + `SHA256SUMS`（产物 git-ignored） |

不调用产品自身的 `install()` / `install_skill()`（会删除 `workspace/skills/cli-app-*` 并走插件路径）；安装器直接种子化 `installed.json` 并投放真实 skill 文件。

## 2. 公共接口契约

`install-extras.sh [<nanobot-prefix>] [<workspace>] [extra installer.py flags...]`
等价于 `installer.py --prefix <p> --workspace <w> [--assets DIR] [--data-dir DIR] [--dry-run] [--json]`。

- **参数优先，缺省探测**：prefix 由 PATH 上 `nanobot` 反推；workspace 由配置读取。
- **校验拒绝**：prefix 非目录、`<prefix>/python/bin/python3`（或 `python`）不可执行、workspace 缺失/不可写、缺资产 → 非零退出并打印可行动错误，**不写任何文件**。
- **退出码**：`0` 成功；`1` 失败（`InstallError`）；`--dry-run` 只打印计划不改文件；`--json` 输出结构化摘要。

## 3. 安装步骤（幂等）

1. 解析/校验 prefix、workspace、data_dir。
2. `pip install --no-index --no-deps` 打包的预编 wheel 进 `<prefix>/python`（`dct-north-cli`、`cli-anything-asset-historical-data`）。
3. 拷 `chart` 目录到 `<data_dir>/cli-apps/chart/`。
4. 软链 3 个 CLI 入口到 `<prefix>/bin/`（已在 PATH 上）。
5. 种子化 `<data_dir>/cli-apps/installed.json`（3 个 App；`entry_point` / `entry_point_path` 指向新位置，**无开发机绝对路径**）。
6. 拷 6 个 skill 到 `<workspace>/skills/`（`alert-analysis`、`dynamic-monitor`、`doc-page`、`cli-app-dct-north-cli`、`cli-app-chart`、`cli-app-cli-anything-asset-historical-data`）。
7. 拷 `fastgpt-knowledge` 到 `<data_dir>/mcp/`，并 merge `~/.nanobot/config.json` 的 `tools.mcpServers.fastgpt-knowledge`（`command` 改写为 `<prefix>/python/bin/python3`，**先备份**原配置）。
8. 打印摘要与后续提示（PATH、MCP 需重载/重启网关）。

**幂等**：重复执行结果一致；不改动既有无关配置项；不删除无关 skill/App。

## 4. 配置与命名契约

- **MCP config merge**：读-改-写 JSON，只写 `tools.mcpServers.fastgpt-knowledge` 一项，保留其它字段与顺序；写入前备份；原文件非法 JSON → 报错退出不覆盖。
- **Skill 命名对齐**：skill 目录名 == `SKILL.md` 的 `name:` == `cli-app-*`（`dct-north-cli` → `cli-app-dct-north-cli`）；`run_cli_app(name="dct-north-cli")` 的 app 名不变；gitlab 仓库 `cloud-ops/dct-north-cli` 不改。
- **来源追溯**：`SOURCES.md` 记录各资产来源 commit/路径；包内 `BUILD-INFO`/sha256 可核对。

## 5. 测试 seam（公共可观察边界）

1. 安装器黑盒（临时目录即可，不依赖网络）：`install-extras.sh` / `installer.py` 退出码；文件落点（`installed.json`、`<workspace>/skills/`、`<data_dir>/mcp/`、`<prefix>/bin/` 软链）；重跑幂等；`--dry-run` 零写入；非法 prefix 拒绝；config merge 保留无关字段且先备份；`installed.json` 无开发机绝对路径。
2. 断网端到端（Linux 容器 `--network none` + macOS 干净 HOME）：装完主包 + extras 后 `SkillsLoader(workspace).list_skills()` 含 6 个预期名且 `cli-app-dct-north-cli` 无重复；`run_cli_app(name)` 三个 App 均经 PATH 解析可调用；MCP server 启动并列出 tools（不验内网 API 连通性）；主包冒烟（bootstrap → 建会话 → 删会话 → health）仍通过。

## 6. 约束与不做

- 不新增第三方依赖（安装器纯 stdlib）；不把 extras 并入主包；不改产品 `install()` / `install_skill()`；A/B/C/D/E 未来入口（CLI 子命令/WebUI/agent 工具/扩展卡片）本次不做。
- 本契约只描述后端模块与接口，不涉及任何 UI 设计（Design=n/a 的实质落点即本文件）。
