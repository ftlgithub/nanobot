# Glossary

本仓库共用术语。术语冲突时以 `docs/adr/` 的结论为准；本表只收会被两个以上模块使用、且容易说岔的词。

## 安装器 WebUI

本 feature 的短生命周期安装向导 Web 服务及其页面（源码 `packaging/webui/`，交付时在交付目录根下 `webui/`）。
**不是**：产品 WebUI（仓库顶层 `webui/`，构建产物 `nanobot/web/dist`）；也不是 `nanobot gateway` 自带的聊天界面。

## 驱动模式 / 驱动协议

`install-stack.sh --driver` 暴露的机器接口：stdout 为 NDJSON 事件流，stdin 接收 `retry` / `skip` / `abort`，按 `--action detect|validate|install|uninstall` 每次独立调用。
**不是**：`--yes`（面向人类的非交互模式，输出文本、失败即停）；也不是 `--check`（只打印文本检测）。

## 检测项

一次环境检测里的一条结果：`id / label / value / state(ok|warn|blocked) / reason`，可附带受影响组件。TUI 的 `env_report` 与驱动的 `items` 事件是同一份数据的两个渲染器。
**不是**：字段校验结果；也不是组件可用性本身（那是按组件聚合的结论）。

## 字段校验

对单个表单字段取值的规则判定（`check_field <field> <value>` → 通过/原因），如端口范围与占用、目录可写、`ecosystem.tts.config.js` 存在、镜像存在。TUI 的 `prompt_*` 与驱动的 `validate` 调同一份。
**不是**：组件可用性（`component_supported`，看架构/glibc/显卡（mx-smi）/docker）。

## 组件

`main` / `extras` / `tts` / `asr` 之一，是选择与安装的单位。
**不是**：服务、进程或模块。文档里说「服务」时指运行时的 gateway/TTS/ASR，不指组件。

## 步骤

`STEPS` 数组里的一项，成对调用 `detect_<id>` 与 `run_<id>`；shell 侧实际名字是 `gateway` / `config` / `main` / `lan` / `extras` / `tts` / `asr` / `purge` 等。
**不是**：页面（screen）。六屏分别是页面，一屏可对应多个步骤，一个步骤也可跨屏（检测/校验不占步骤）。

## 步骤状态

`pending` 等待、`running` 执行中、`done` 成功、`already_ready` 检测到已就绪而未执行、`failed` 失败、`skipped` 失败后用户选择跳过、`aborted` 用户中止。
**不是**：「跳过」一个词两种用法。自本 feature 起，`already_ready` 只表示「检测已就绪」（TUI 文案仍写「已安装，跳过」），`skipped` 只表示「失败后跳过」；脚本内部旧的 `STATUS[i]="skipped"` 指前者，迁移时改名。

## 会话

服务端内存里的一次浏览器访问身份及其页面状态（模式、当前屏、表单草稿、校验结果、任务引用）；由 token 换取，cookie 只携带会话 id。
**不是**：token（一次性凭据，用完即废）；也不是安装任务。

## 会话归属（网关）

网关 WebUI 的会话级归属：`<data_dir>/webui/user_session_map.json` 记录「会话键 → `user_id`」，`new_chat` 建关联、`fork_chat` 继承源会话、删除或启动 GC 清理；列表按 `user_id` 过滤，无映射的 legacy 会话对带 `user_id` 的请求仍可见，不带 `user_id` 时返回全量。
**不是**：安全边界（`user_id` 由客户端 query/envelope 提供，持有网关令牌者可伪造或按会话键直连）；也不是上文「安装器 WebUI」的会话。

## 任务

一次驱动进程执行，`kind` 为 `install` 或 `uninstall`；同一时刻最多一个，持有步骤状态、进度、日志缓冲与结果。
**不是**：会话；一个会话在生命周期内可以先后发起多个任务（如安装后切卸载）。

## 模式

两个层面：页面/任务模式为 `install | uninstall`；脚本 `MODE` 为 `install | uninstall | check | version | help`。文中未限定时「卸载模式」指页面与驱动的 uninstall。
**不是**：`UI_MODE`（`text | whiptail | driver`，前端形态）。
