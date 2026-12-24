# 10: 交付包重出 R5（把 09 的「装完即用」默认值带进交付包，更新 Kylin 与送测单 964）

**What to build:** 现在 Kylin 与送测单 964 上的是 R4（外层 `140f9cd8…`、8,858,756,181 B、45 条目；扩展 zip `b2690dad…`），R4 **不含** `install-wizard/09` 的安装默认值改动，所以拿 R4 全新安装后，扩展从另一台机器连网关仍然 `/webui/bootstrap` 403。本票在 09 `done` 后重出第五版：以 09 合并后的 `sync/v0.4.2` head 刷新 `.qa-nanobot-imc06-build` 交付目录的根脚本与文档、重算三级 `SHA256SUMS`、重打外层 `nanobot-delivery-v0.4.2.tar.gz` 并回填新 sha/大小；随后由 qa 用它更新送测单 964、替换 Kylin 上的交付目录，并在真机上验收「全新安装 → 扩展开箱即连（外部机器 `GET /webui/bootstrap` 200 + WS 可用）」与「`--lan off` 之后回到 403」。`main/` 三个离线包、TTS/ASR 两个包、扩展 zip 本轮都不重建（09 只改安装器与文档，源码与扩展都没动），但要先证明再沿用。

**Blocked by:** 09

**Surface:** backend

**Design:** n/a

**模块:** `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（交付目录）、`/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（外层包）、`packaging/build-delivery.sh`（装配）、送测单 964（Orca item）、Kylin `192.168.12.26:/root/nanobot-delivery-v0.4.2`

**测试 seam:** `packaging/build-delivery.sh --check`（三级 `SHA256SUMS`，预期顶层 35、main 3、voice 3）、`bash packaging/tests/delivery.test.sh`（当前 head 40 条）、Kylin 真机「全新安装临时实例 → 外部机器 bootstrap 200 → `--lan off` 后 403」

**Worktree:** /Users/ftl/orca/workspaces/nanobot/10-delivery-recut-r5

> 🟡
**Status:** in-progress
**Assignee:** @me

**MR:**

## 第一阶段：重出交付包（本仓构建，交付执行人）

- [ ] **基线记录**：写清 09 合并后的 `sync/v0.4.2` head（`git rev-parse --short`）、09 的 MR/PR 与合并点；记下重出前的 R4：外层 `140f9cd8457b7345aeebfd1cf5307c0444f0b1f1d008fc0a7b9b5be9416e5f57`（8,858,756,181 B，45 条目）、`--check` 顶层 35 / main 3 / voice 3、`main/` = `ac6af7ca…`/`11caa234…`/`1c46ce14…`、TTS `3bb77712…`、ASR `a7f4b417…`、扩展 zip `b2690dad6670bc2942c131df4c0c65351f5116f84ce97a203e96f0887061a68e`（102,639,334 B、121 条目）。
- [ ] **先证明都不需重建**（不是假设）：09 的改动面必须只有安装器脚本/测试/文档——核对 `git diff --stat <R4 head>..HEAD -- nanobot/` 为空、`git diff --stat <R4 head>..HEAD -- packaging/extras/ packaging/build.sh packaging/build-bundle.sh` 为空；再确认扩展 zip 未变：`shasum -a 256 /Users/ftl/.nanobot/workspace/chrome-extension/dct-nanobot/dist/dct-nanobot.zip` 仍等于 `b2690dad…`。任一不符就**停票置 `hold`**并写清要重建什么，不要带旧产物出包。
- [ ] **刷新交付目录**：`packaging/build-delivery.sh --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2`（默认从 `--out` 自身取包，`main/`、`voice/` 原样保留）；不要用 `packaging/build/` 那份旧混合态目录。
- [ ] **确认 09 的内容真的进了交付目录**（`grep` 留证）：`install-stack.sh` 里 `websocketRequiresToken` 默认 `false`、`--lan` 默认开放（help/plan/summary 文案同步）、`--lan off` 收回分支完整（移除放行 + 键改回 `true`）；`packaging/docs/*` 对应四份文档与 head 一致，且都含「无鉴权、仅限可信内网」提示与「`--lan off` 收回」说明；07 的 `install-stack-gateway-stop.sh` 与停止链、08 的验收指南 4.2 节仍在。
- [ ] **校验**：`packaging/build-delivery.sh --check --out /Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2` 全通（顶层 35 / main 3 / voice 3）；`main/` 三包、TTS、ASR、扩展 zip 的 sha 与 R4 逐字一致（未重建的证明）；`bash packaging/tests/delivery.test.sh` 全绿（head 40 条 + 09 可能新增的文档断言，以实测为准）。
- [ ] **重打外层包**：打成 `/Users/ftl/.qa-nanobot-imc06-build/nanobot-delivery-v0.4.2.tar.gz`（沿用 R4 的口径：条目自 `nanobot-delivery-v0.4.2/` 起、无 `._*`/`.DS_Store`/`__pycache__`），旧包改名保留为 `.prev-20261224-r4`（连同同名 `.sha256`），R3/R2/R1 的 `.prev-*` 全部不动；新 `sha256` 与字节数写进同名 `.sha256` 并回填票面交接，记录打包前后 `df -h`。
- [ ] **交回发布**：交接写明新 sha/字节数/条目数、三级清单计数、`main/`+TTS/ASR+扩展 zip 未变的对照、09 关键 `grep` 结果，并注明「第二阶段（964 + Kylin）由 qa 执行」。**dev 不要 ssh 真机、不要动 964**。

## 第二阶段：发布与真机复验（qa 执行）

- [ ] **送测单 964**：用 R5 的新 sha/大小更新描述字段（只改描述、不改基本信息），更新后回读把关键行贴进交接。
- [ ] **Kylin 上传替换**：旧目录改名 `/root/nanobot-delivery-v0.4.2.prev-20261224-r4`、旧外层包改名 `.prev-20261224-r4`（含 `.sha256`）保留作回滚点；上传 R5 并解出同名目录，`sha256sum -c` 与三级清单校验全通过；上传包与目录测完不删。
- [ ] **真机复验·装完即用（本轮核心）**：在 Kylin 上用**临时实例**全新安装（独立 `--prefix`/`--data-dir`/端口，不影响既有 19 个 PM2 应用与 8765/18790），断言：`config.json` 里 `channels.websocket.websocketRequiresToken` 为 `false`、`http_utils.py` 带 LAN 放行标记、网关在放行后重启；从**另一台机器**（不是本机 loopback）`curl -sS -o /dev/null -w '%{http_code}' http://<kylin-ip>:<临时 WS 端口>/webui/bootstrap` 得 `200` 且响应含 `ws_url`；用解压后的未打包扩展或等价探针连一次 WS（`token` 取 bootstrap 返回值），确认能建立连接并收到会话列表/`new_chat` 回包。
- [ ] **真机复验·`--lan off` 收回**：对同一临时实例跑 `--lan off`，断言放行标记消失、`websocketRequiresToken` 回到 `true`、网关重启；外部机器再取 bootstrap 得 `403`（或按 token 语义 `401`，以实际为准并写明），WS 不再免鉴权可用。
- [ ] **不回归**：用同一临时实例跑一次卸载（不带 `--keep`，07 的停止链），断言进程消失、端口释放、目录删净、rc=0；宿主机 `nanobot-tts` 与 19 个既有 PM2 应用名字/路径/状态不变、`dump.pm2` sha 前后一致（基线 `47668735…`）、不执行 `pm2 save`/`pm2 kill`/`pm2 resurrect`/`pm2 startup`；18790/8765/8081/9100 正常。
- [ ] **证据与结论**：Kylin `/root/qa-evidence-<ts>-r5/` + 本地 `~/.orca/bots/qa-butler/evidence/kylin-r5-<sha前缀>/`，含上传与清单校验、全新安装日志、bootstrap 200 原始输出与 WS 探针日志、`--lan off` 前后对照、卸载与红线对照；结论与回滚方法写进交接。

**Part of:** `.scratch/install-wizard/spec.md`（09 的发布跟进）

## Out of Scope

- 重建 `main/` 三个离线包、TTS/ASR 两个包、扩展 zip（除非第一阶段的证明为假，此时停票上报）。
- 安装器默认值与文档本身的修改（属 `install-wizard/09`，本票只装配与发布）。
- 改网关产品默认或用 `tokenIssueSecret` 做局域网鉴权（属产品票，不在本票）。
- 删除任何旧包/旧目录（R4、R3、R2、R1 与各自 `.prev-*` 全部保留，清理等 owner 拍板）。
- 送测单 964 的其他字段、Kylin 上 19 个既有 PM2 应用与在跑网关的任何改动。

## 风险

- 09 若在文档里改了「`--lan` 默认开放」的措辞但漏改某一处，`--check` 不会红（它只比文件哈希），必须按上面的 `grep` 清单逐条看，尤其是《交付说明》与《测试验收指南》里的安全提示。
- `install-stack.sh` 行数守卫是 2000（09 要在里面加配置默认值步骤）：如果 09 收口时接近上限，本票不要顺手改安装器去「腾地方」，那是 09 的事；本票只装配。
- 扩展 zip 本轮**不应**变（`b2690dad…`）；如果 dev/qa 发现它变了，先查是不是误拿了新的 chrome-extension 构建——那会连带需要更新两份文档的 sha。
- 真机复验必须用临时实例：拿现场在跑的实例做 `--lan off` 会把正在用的访问方式打断（那台机器上 8765 有在用）。
- `--lan off` 后 bootstrap 到底是 403 还是 401 取决于是否配置了 secret：验收按实际结果记录，但必须证明「不再免鉴权可用」，不能只看状态码。
- 外层包 8.8G：先 `df -h`，别在 Kylin 上打包。

## 交接

- 阶段：spec → dev（第一阶段）→ qa（第二阶段）
- 由来：owner 2026-12-24 在 chief item 147 选 A——09 `done` 后立即重出（R5）并更新 Kylin 与送测单 964。
- 轮次：12-24 第 5 版（R1 `ddef62b6…`、R2 `02b904d3…`、R3 `f90b7e67…`、R4 `140f9cd8…`、R5 本票）；所有历史包与 `.prev-*` 都在 `/Users/ftl/.qa-nanobot-imc06-build/` 与 Kylin 上保留。
- 上游：`install-wizard/09`（安装默认关闭认证）；默认值口径与验收项以 09 票面为准，本票不重新定义。
- 与上一版差别：R4 只带 07 的卸载修复 + 08 文档 + 扩展 zip 换新；R5 唯一的内容增量是 09 的安装器默认值（配置 `websocketRequiresToken:false` + 局域网 bootstrap 默认放行 + `--lan off` 完整收回），因此三包与 zip 的 sha 应保持不变。
- 需要对方：dev 只做第一阶段并在交接写明新 sha；qa 做第二阶段（含「外部机器 bootstrap 200」「`--lan off` 收回」「卸载不回归」三组）；不要把两段混在一次执行里。
