# 01: 用户↔会话映射模块（data_dir 存储 / 旧数据迁移 / 原子写 / 过滤与 GC）

**What to build:** 新增 fork 侧的用户↔会话映射模块，作为会话归属的唯一实现：按当前实例数据目录定位映射文件（`<data_dir>/webui/user_session_map.json`，JSON 对象 `{"<session_key>": "<user_id>"}`，权限 0600）；支持关联（`associate`）、解除（`dissociate`）、查询归属（`get_owner`）、按用户过滤会话列表（`filter_sessions`：无映射 legacy 可见、映射本人可见、映射他人隐藏）与清理陈旧键（`gc(valid_keys)`）；首次加载时若新文件不存在且旧 `~/.nanobot/workspace/user_session_map.json`（`get_home_path()/workspace/`）存在，则一次性导入其中有效的字符串键值对并写入新文件，旧文件保留不动，新文件已存在后不再重复导入；损坏的新文件按空映射加载并告警（不崩溃、不主动覆盖），旧文件损坏时跳过导入并告警；写入用进程内锁 + 同目录临时文件 + `os.replace` 原子替换，写入失败只记录告警并保留内存映射；按解析后的 data_dir 路径缓存实例，不同 data_dir 互不干扰。模块不依赖 WebUI/会话管理器内部实现，可独立单测。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/fork/user_session.py`、`tests/fork/test_user_session.py`

**测试 seam:** 新增映射模块公共 API（临时 data_dir + 真实文件黑盒断言：关联/过滤/迁移/GC/损坏/原子写/多实例隔离），`pytest tests/fork/test_user_session.py`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/01-user-session-map-module

> 🟢
**Status:** done
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/17（head `7fbe63be3`，base `sync/v0.4.2`）

- [x] `associate` / `dissociate` / `get_owner` 行为正确：非空 `user_id` 与 `session_key` 才写入；空值忽略；重复关联覆盖 owner；解除不存在的键无副作用。
- [x] `filter_sessions(sessions, user_id)` 遵循规则：无映射（legacy）保留、映射到本人保留、映射到他人隐藏；`user_id` 为空或列表为空时原样返回。
- [x] 存储位置为 `<data_dir>/webui/user_session_map.json`，内容为合法 JSON 对象；文件权限 0600；同一进程内相同 data_dir 返回同一实例、不同 data_dir 互不覆盖。
- [x] 原子写：写入走同目录临时文件 + `os.replace`（无残留临时文件）；并发关联/解除后文件仍是合法 JSON 且内容与内存一致；写入失败（目录只读/磁盘错误）不抛异常、保留内存映射并告警。
- [x] 旧数据迁移：新文件不存在且旧 `~/.nanobot/workspace/user_session_map.json` 存在时导入字符串键值对并创建新文件，旧文件内容与位置不变；新文件已存在时不再读取旧文件（已删除的映射不会复活）；旧文件损坏/非对象时跳过并告警；无旧文件时按空映射启动。
- [x] 损坏的新文件按空映射加载并告警，不崩溃、不主动覆盖；后续 `associate` 能重新写出合法文件。
- [x] `gc(valid_keys)` 移除不在有效键集合中的陈旧映射、保留现存映射；无陈旧项时不重写文件；GC 结果持久化。
- [x] `pytest tests/fork/test_user_session.py` 全绿；模块仅用标准库、不新增第三方依赖。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 网关挂点接入（`new_chat` / 列表过滤 / 删除清理，02）与 `fork_chat` 继承、启动 GC 调用（03）。
- 文档更新与跨仓 e2e（04）；服务端认证身份（见 spec Out of Scope）。

## 风险

- 迁移是一次性的：新文件一旦存在就不再读旧文件，避免把用户已删除的归属复活；旧文件保留便于回滚。
- 映射只有列表级语义，`user_id` 可伪造（非安全边界）；模块不得把它当鉴权依据。
- 旧文件路径来自 v0.3.5 硬编码的 `~/.nanobot/workspace/`，与 v0.4.2 data_dir 不同；测试需覆盖两者路径独立与合并场景。

## 交接

- 阶段：merge → done
- 结论：QA PASS_WITH_RISK（full，8/8）；PR #17 head `7fbe63be3`（base `sync/v0.4.2`）；映射模块行为/持久化/迁移/并发/GC 全过，详见下方 `## QA Evidence`
- 独立复测：隔离 worktree `/Users/ftl/.qa-nanobot-usi01-7fbe63be3` @ `7fbe63be3` focused 20/20、tests/fork 54/54（Py3.13.17 / pytest 9.2.0）、ruff 全过；独立黑盒探针 202/202（8 条验收 + 损坏/不可写/并发/迁移/GC 边界）；反证 ×5 均承重（去 os.replace→pytest 7 failed/探针 19 红、旧路径改不存在→5 failed/探针 3 红、去 legacy 可见→1 failed/探针 4 红、GC 去不重写守卫→1 failed/探针 3 红、0600→0644→5 failed/探针 13 红），恢复后 20/20 + 202/202
- 线程/门禁：PR #17 OPEN / MERGEABLE / CLEAN，head `7fbe63be3` 与 ls-remote/REST 一致；reviews 1 COMMENTED、threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2` merge-tree 无冲突
- 遗留风险：孤立代理字符 `user_id` 写入抛 UnicodeEncodeError（Review Nit，非阻塞，内存已更新但文件停留旧内容）；无 CI checks；新增独立模块、head 尚无调用点，未跑全仓非 fork 测试（已跑 tests/fork 全量 + 独立探针）
- 链接：https://github.com/ftlgithub/nanobot/pull/17 / spec `.scratch/user-session-isolation/spec.md`
- QA: full

## Review Digest
- 改动面：nanobot/fork/user_session.py（+188）、tests/fork/test_user_session.py（+428）
- 风险点：原子写/进程内锁并发、旧映射一次性迁移、损坏降级、GC 持久化、0600
- 建议先测：associate 后并发 associate/dissociate 文件仍合法且与内存一致；首次加载导入旧文件且旧文件不变；新文件存在后删除的映射不复活
- 已知未覆盖：孤立代理字符 user_id 写入异常（Nit，不在票面失败范围）
- QA 建议：full（非测试 188 行 > T0 的 30 行；持久化/迁移/并发面）

## Worker Report

status: done
branch: feat/01-user-session-map-module (head 7fbe63be3)
mr: https://github.com/ftlgithub/nanobot/pull/17
tests: pytest tests/fork/test_user_session.py -q -> 20 passed; pytest tests/fork -q -> 54 passed; ruff check -> All checks passed; basedpyright nanobot/fork/user_session.py -> 0 errors; full pytest -q -n 4 --dist loadfile -> 11384 passed, 116 skipped, 7 failed, 8 errors (pre-existing env baseline: codex timeout 45 vs 90, missing optional channel deps telegram/slack_sdk/matrix/feishu, tui_wheels .gitkeep)
acceptance: associate/dissociate/get_owner 正确（空值忽略、重复覆盖、解除不存在键无副作用）; filter_sessions 遵循 legacy/本人可见/他人隐藏与空值透传; 存储为 <data_dir>/webui/user_session_map.json 合法 JSON 且 0600，同 data_dir 缓存同一实例、不同 data_dir 隔离; 原子写同目录临时文件+os.replace 无残留，并发一致，写失败告警并保留内存; 旧映射一次性导入且旧文件保留，新文件存在不复活; 损坏新文件空映射告警不主动覆盖且后续可恢复; gc 清理陈旧键持久化且无陈旧不重写; 仅标准库无新依赖
risks: 迁移一次性（新文件存在后不再读旧文件），旧文件保留便于回滚; 模块不依赖 WebUI/会话管理器内部实现，默认 get_instance(None) 懒加载当前 config.json 父目录; user_id 仅列表级语义非安全边界; 全量测试失败项均为既有环境基线，未发现本次改动引入失败
questions: none
tdd: pytest tests/fork/test_user_session.py；红：先写核心 API 用例因 nanobot.fork.user_session 不存在而 ModuleNotFoundError，原子/并发切片因 inode 未替换、并发读取 JSONDecodeError 及写失败抛 FileExistsError 失败，迁移/损坏/GC 切片分别因未导入旧文件、损坏新文件抛 JSONDecodeError/未告警、gc NotImplementedError 失败；绿：分五片最小实现后 pytest tests/fork/test_user_session.py -q -> 20 passed
design-delta: n/a（票面 Design: n/a）

## QA Evidence

- run 1797907506 · head `7fbe63be3cf111f8ed78b0af141ae07f07d38787` · 2026-12-22 10:49 CST
- **结论：** PASS_WITH_RISK
- **范围：** full（PR #17 2 文件 +616/−0：`nanobot/fork/user_session.py` +188、`tests/fork/test_user_session.py` +428，均在票面模块；`qa-tier.sh suggest` T1 `review_suggest_not_smoke(full)` + 非测试 188 行 > 30 → 交接 `QA: full` 只升不降取 full，3600s 预算，收口 elapsed 183s 未超）
- MR：https://github.com/ftlgithub/nanobot/pull/17 `OPEN` / `MERGEABLE` / `CLEAN`，head `7fbe63be3` 与 ls-remote/REST 一致；reviews 1 COMMENTED、threads 0、comments 0、checks 0；与 `origin/sync/v0.4.2` merge-tree 无冲突

| # | 验收标准 | 结果 | 证据 |
|---|---|---|---|
| 1 | `associate`/`dissociate`/`get_owner`：非空才写、空值忽略、重复覆盖、解除缺失键无副作用 | ✅ | 探针 c1（202/202，`probe-head.log`）：持久化/覆盖/空值不建文件/缺失与空键解除 mtime+inode 不变/unicode 往返重载；shipped focused 20/20（`focused-head.log`） |
| 2 | `filter_sessions`：legacy 保留、本人可见、他人隐藏；空 `user_id`/空列表原样返回 | ✅ | 探针 c2：user-a/b/c 可见集、未知用户仅 legacy、无 key/非字符串 key 按 legacy、顺序与对象不变、空 user/None/空列表返回原对象；反证去 legacy 可见→pytest 1 failed + 探针 4 红（`cpC-*.log`） |
| 3 | 存储路径/合法 JSON/0600；同 data_dir 同实例、不同 data_dir 隔离 | ✅ | 探针 c3：`<data_dir>/webui/user_session_map.json`、JSON 对象、0600、无多余文件；`..`/尾斜杠/symlink 解析后同一实例；多实例文件与内存互不覆盖；`get_instance(None)` 随 `config.json` 父目录；反证 0600→0644→pytest 5 failed + 探针 13 红（`cpE-*.log`） |
| 4 | 原子写（同目录 tmp + `os.replace`、无残留）、并发一致、写失败告警保留内存 | ✅ | 探针 c4：spy `os.replace` 恰 1 次且 tmp 在同目录 `.tmp`、替换前已含完整新 JSON、inode 变化、无残留；48 键 12 线程并发 + 外部读线程 0 次非法 JSON、文件==内存==重载；只读目录/替换抛 OSError/映射路径为目录均不抛异常、告警、保留内存、清 tmp、恢复后全量落盘 0600；反证去 `os.replace` 直写→pytest 7 failed + 探针 19 红（`cpA-*.log`） |
| 5 | 旧数据一次性迁移：导入有效项、旧文件不变、新文件存在不复活、旧损坏跳过告警、无旧文件空启动 | ✅ | 探针 c5：有效字符串键值导入并建 0600 新文件、旧文件 bytes/mtime/位置不变、非法值告警跳过；dissociate 后重建不复活；新文件存在后改/删旧文件不读取；已有空新文件不导入；损坏/非对象/二进制/不可读旧文件告警跳过且不建新文件；`data_dir==home` 两路径独立；迁移写失败告警保留内存；反证旧路径改不存在→pytest 5 failed + 探针 3 红（`cpB-*.log`） |
| 6 | 损坏新文件按空映射告警、不崩溃、不主动覆盖；后续 `associate` 可恢复 | ✅ | 探针 c6：`{broken`、数组、非法值对象、`null`、数字、字符串、非法 UTF-8 七种损坏均空映射 + 警告路径 + 文件 bytes/mtime 不变；`associate` 后重写合法 JSON/0600/无残留/重载可见；合法+非法混合仅加载合法项告警且加载阶段不覆盖 |
| 7 | `gc(valid_keys)` 清理陈旧、保留现存、无陈旧不重写、结果持久化 | ✅ | 探针 c7：generator 有效键集、陈旧删除现存储+重载、0600；无陈旧时 mtime/inode 不变且 `os.replace` 0 次；`gc(set())` 持久化 `{}`；空映射不建文件；反证去不重写守卫→pytest 1 failed + 探针 3 红（`cpD-*.log`） |
| 8 | `pytest tests/fork/test_user_session.py` 全绿；仅标准库、无新增依赖 | ✅ | 隔离 worktree `~/.qa-nanobot-usi01-7fbe63be3` @ head：focused 20/20（`focused-head.log`）、tests/fork 54/54（`fork-head.log`）、`ruff check` All checks passed（`ruff.log`）；AST imports 仅 stdlib + `nanobot.config.home` / 懒加载 `nanobot.config.loader`，无第三方（`module-hygiene.log`）；PR 仅 2 文件、pyproject 零改动；base 无该模块 collection 失败（`focused-base.log`） |

**证据：** `~/.orca/bots/qa-butler/evidence/qa-nb-usi01-7fbe63be3/`（`qa_probe.py` + `probe-head.log` 202/0、`focused-head.log` 20/0、`fork-head.log` 54/0、`ruff.log`、`module-hygiene.log`、`cpA–E-*.log` + `cp-restore-*.log`、`pr17.json`/`pr17-threads.json`/`pr17.diff`、`focused-base.log`）
**遗留风险：** 孤立代理字符 `user_id`（如 `user-\ud800`）`associate` 抛未捕获 `UnicodeEncodeError`（Review 已知 Nit；实测内存映射已更新、文件停留旧内容、tmp 已清理；票面写入失败仅约束磁盘 OSError，非阻塞，建议后续捕获 `UnicodeError` 或 `ensure_ascii=True`）；无 CI checks；新增独立模块、head 尚无调用点（`git grep user_session` 仅模块与测试），未跑全仓非 fork 测试（已跑 tests/fork 全量 + 独立探针）。

## Outcome

MR !17 merged by merge-butler at decb2651b into sync/v0.4.2; tests: pytest tests/fork/test_user_session.py -q 20/20, pytest tests/fork -q 54/54, ruff All checks passed (head and merge commit)
