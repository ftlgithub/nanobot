# 0001 install-stack.sh 通过 `--driver` NDJSON 模式暴露机器接口

- 状态：Accepted（2026-12-18，owner 接受）
- 日期：2026-12-18
- 范围：`packaging/install-stack.sh`、`packaging/install-stack-driver.sh`、`packaging/webui/server/`

## 背景

安装器 WebUI 是同一套安装编排的第二个前端，需要脚本给出「检测项 + 字段级校验 + 步骤级进度 + 失败后可重试/跳过/中止」。现有 `install-stack.sh`（1444 行）只有 TUI 前端：检测是文本 `env_report`，字段规则内嵌在 `prompt_path` / `prompt_port` / `screen_voice` 的交互循环里，步骤事件靠 `run_steps` 的 `ui_gauge` 文案，`--yes` 走同一循环且非交互失败即停（`handle_step_failure` 返回 1），没有字段校验入口。直接解析 `--yes` 的 stdout/日志，会把组件可用性规则与字段规则复制进 Python，且拿不到实时步骤事件与重试能力。脚本已有 `ui_*` seam（`UI_MODE=text|whiptail` 两个 adapter）与 `STEPS` 步骤引擎，第三个前端应挂在这条已有缝上。

## 决策

1. `install-stack.sh` 增加 `--driver --action <detect|validate|install|uninstall>`：stdout 为 NDJSON（首行 `hello`，末行 `end`，中间 `items/components/field/plan/step/log/result`），stdin 仅在执行中接收 `retry|skip|abort`；每次调用无状态，其余参数沿用现有 flag。
2. 驱动代码放同级新文件 `install-stack-driver.sh`，只在 `--driver` 时由 `install-stack.sh` source；入口文件只增加 flag 解析、source 与一小段装配。驱动只覆写 `ui_*`、`say`、`handle_step_failure` 并新增 `ui_step`，不改业务全局。
3. 三处规则从交互代码提到共用函数，TUI 与驱动调同一份：`detect_items`（`env_report` 改为其文本渲染器）、`check_field`（`prompt_path/prompt_port/screen_voice` 改为调用它）、`ui_step`（新增；text/whiptail 下为空实现）。
4. 步骤状态在协议里区分 `already_ready`（检测已就绪、未执行）与 `skipped`（失败后用户选择跳过）、`failed`、`aborted`；选择 `skip` 才继续后续步骤。
5. 卸载进入同一 `STEPS` 循环（`build_uninstall_steps`，含可选 `purge` 步），复用 `run_steps` 与同一事件 schema。

## 被否方案

| 方案 | 否掉的原因 |
|---|---|
| `--driver` 全量内联进 `install-stack.sh` | 协议代码与编排逻辑混在一处（1444 → 约 1650+ 行），TUI 路径的读者被迫读协议代码；「既有文件被撑大」的退化信号没有处理 |
| 独立 `driver.sh` 作为独立进程 source `install-stack.sh`（给 `main` 加 guard） | 优点是入口几乎不动；但那是同一组 bash 全局变量/函数跨文件耦合，还多一层假接口。脚本要改成可被 source，内部任意重命名同时破坏两个入口，且 source 会执行脚本顶层语句。与方案「同级文件 + 仅 `--driver` source」相比没有收益 |
| 不改脚本：WebUI 调 `--yes` 并解析 stdout/日志 | 字段校验与组件可用性原因必须复制进 Python（双份规则，正是本 feature 要避免的）；`--yes` 失败即停，没有 retry/skip；步骤实时进度只能解析人类文案；用户故事 18、19、37 作废 |

## 后果

- `install-stack.sh` 入口只多 flag/source/装配；协议集中在一个命名模块里，可单独审阅。规则提取是搬家不是叠加：TUI 与 WebUI 不再可能给出不同的校验结果。
- 交付目录新增 `install-stack-driver.sh`，须写入 `SHA256SUMS`；只复制 `install-stack.sh` 运行 `--driver` 会明确报缺文件，非 `--driver` 路径完全不受影响。
- 协议一被 WebUI 消费即成为版本化契约：破坏性改动升 `v`，用 `packaging/webui/tests/fixtures/protocol-v1.jsonl` 共享金样本钉住两侧编解码。
- 现有 `packaging/tests/install-stack.test.sh` 必须证明：不开 `--driver` 时输出与行为不变。

## 风险

- 规则提取可能改变 TUI 的提示顺序或文案：以现有黑盒测试全绿 + Kylin 真机一次 TUI 冒烟兜底。
- 驱动覆写 `say` / `ui_gauge` / `ui_step` / `handle_step_failure` 依赖 bash 后定义覆盖前定义；若日后把这些函数改成 `local -r` 或子 shell 内调用会失效，协议金样本测试会立刻暴露（事件缺失）。
- `validate` 每次起一个 bash 进程：只在失焦时调用（不逐键），量级 10–50ms，可接受。
