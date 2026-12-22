# 01: 用户↔会话映射模块（data_dir 存储 / 旧数据迁移 / 原子写 / 过滤与 GC）

**What to build:** 新增 fork 侧的用户↔会话映射模块，作为会话归属的唯一实现：按当前实例数据目录定位映射文件（`<data_dir>/webui/user_session_map.json`，JSON 对象 `{"<session_key>": "<user_id>"}`，权限 0600）；支持关联（`associate`）、解除（`dissociate`）、查询归属（`get_owner`）、按用户过滤会话列表（`filter_sessions`：无映射 legacy 可见、映射本人可见、映射他人隐藏）与清理陈旧键（`gc(valid_keys)`）；首次加载时若新文件不存在且旧 `~/.nanobot/workspace/user_session_map.json`（`get_home_path()/workspace/`）存在，则一次性导入其中有效的字符串键值对并写入新文件，旧文件保留不动，新文件已存在后不再重复导入；损坏的新文件按空映射加载并告警（不崩溃、不主动覆盖），旧文件损坏时跳过导入并告警；写入用进程内锁 + 同目录临时文件 + `os.replace` 原子替换，写入失败只记录告警并保留内存映射；按解析后的 data_dir 路径缓存实例，不同 data_dir 互不干扰。模块不依赖 WebUI/会话管理器内部实现，可独立单测。

**Blocked by:** None (can start immediately)

**Surface:** backend

**Design:** n/a

**模块:** `nanobot/fork/user_session.py`、`tests/fork/test_user_session.py`

**测试 seam:** 新增映射模块公共 API（临时 data_dir + 真实文件黑盒断言：关联/过滤/迁移/GC/损坏/原子写/多实例隔离），`pytest tests/fork/test_user_session.py`

**Worktree:** /Users/ftl/orca/workspaces/nanobot/01-user-session-map-module

> ✅
**Status:** review-approved
**Assignee:** @me

**MR:** https://github.com/ftlgithub/nanobot/pull/17（head `7fbe63be3`，base `sync/v0.4.2`）

- [ ] `associate` / `dissociate` / `get_owner` 行为正确：非空 `user_id` 与 `session_key` 才写入；空值忽略；重复关联覆盖 owner；解除不存在的键无副作用。
- [ ] `filter_sessions(sessions, user_id)` 遵循规则：无映射（legacy）保留、映射到本人保留、映射到他人隐藏；`user_id` 为空或列表为空时原样返回。
- [ ] 存储位置为 `<data_dir>/webui/user_session_map.json`，内容为合法 JSON 对象；文件权限 0600；同一进程内相同 data_dir 返回同一实例、不同 data_dir 互不覆盖。
- [ ] 原子写：写入走同目录临时文件 + `os.replace`（无残留临时文件）；并发关联/解除后文件仍是合法 JSON 且内容与内存一致；写入失败（目录只读/磁盘错误）不抛异常、保留内存映射并告警。
- [ ] 旧数据迁移：新文件不存在且旧 `~/.nanobot/workspace/user_session_map.json` 存在时导入字符串键值对并创建新文件，旧文件内容与位置不变；新文件已存在时不再读取旧文件（已删除的映射不会复活）；旧文件损坏/非对象时跳过并告警；无旧文件时按空映射启动。
- [ ] 损坏的新文件按空映射加载并告警，不崩溃、不主动覆盖；后续 `associate` 能重新写出合法文件。
- [ ] `gc(valid_keys)` 移除不在有效键集合中的陈旧映射、保留现存映射；无陈旧项时不重写文件；GC 结果持久化。
- [ ] `pytest tests/fork/test_user_session.py` 全绿；模块仅用标准库、不新增第三方依赖。

**Part of:** `.scratch/user-session-isolation/spec.md`

## Out of Scope

- 网关挂点接入（`new_chat` / 列表过滤 / 删除清理，02）与 `fork_chat` 继承、启动 GC 调用（03）。
- 文档更新与跨仓 e2e（04）；服务端认证身份（见 spec Out of Scope）。

## 风险

- 迁移是一次性的：新文件一旦存在就不再读旧文件，避免把用户已删除的归属复活；旧文件保留便于回滚。
- 映射只有列表级语义，`user_id` 可伪造（非安全边界）；模块不得把它当鉴权依据。
- 旧文件路径来自 v0.3.5 硬编码的 `~/.nanobot/workspace/`，与 v0.4.2 data_dir 不同；测试需覆盖两者路径独立与合并场景。

## 交接

- 阶段：review → qa（review-butler 首评 APPROVE（建议）→ review-approved）
- 结论：PR #17 首评 APPROVE（建议）；验收 8/8，无 Blocker / 无 Should-fix，0 未解决线程，无 CI（head 由 merge-butler 复测），diff 无票面文件
- head：`7fbe63be3`（PR #17，base `sync/v0.4.2`）；review `6452170808` COMMENTED
- 给 qa-butler：映射模块持久化/迁移/并发面；隔离 worktree focused 20/20、fork 54/54（Py3.13.17），反证 ×5 承重（去 os.replace→8 failed、旧路径改不存在→5 failed、去 legacy 可见→1 failed、GC 去不重写守卫→1 failed、0600→0644→5 failed），均恢复复绿
- 风险：写入失败仅 catch OSError，孤立代理字符 user_id 可抛 UnicodeEncodeError（非阻塞 Nit）；全量失败项为既有环境基线
- QA: full
- 链接：https://github.com/ftlgithub/nanobot/pull/17 / spec `.scratch/user-session-isolation/spec.md`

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
