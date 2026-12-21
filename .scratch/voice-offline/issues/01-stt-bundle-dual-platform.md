# 01 — STT bundle 双平台

**What to build:** 离线可用的语音转文字包：whisper.cpp 预编译二进制（macOS arm64 + Linux x64）＋ `ggml-medium.bin`（1.5GB，在用档）＋指向本地 `:9090` 的转写配置＋PM2 启停；双平台各转写一段中文 clip 通过。

**Blocked by:** None — can start immediately

**Surface:** backend

**Design:** `.scratch/voice-offline/design-contract.md @ 4112f98dc`

**模块:** `packaging/build-stt.sh`、`packaging/stt/`

**测试 seam:** 运行中的 `POST http://127.0.0.1:9090/audio/transcriptions` 上传中文测试音频返回非空中文文本（macOS 实机 + Linux `docker --platform linux/amd64`）；`packaging/build-stt.sh` 产出的 tarball 与 `SHA256SUMS` 校验通过。

> 🔵
**Status:** ready-for-agent

- [ ] macOS：whisper.cpp 二进制（与现运行 1.9.1 同款或兼容版）+ `ggml-medium.bin` + 以 `--port 9090 --inference-path /audio/transcriptions` 启动
- [ ] Linux：对应平台预编译二进制 + 同一模型文件（跨平台通用）
- [ ] `siliconflow.apiBase → http://localhost:9090` 配置落盘（沿用生产现行重定向，零代码改动）
- [ ] PM2 配置（与现有 `tts-server` 管理方式一致）
- [ ] macOS 实机 + Linux（docker `--platform linux/amd64`）各转写一段中文测试音频，返回中文文字
- [ ] 组包脚本 + sha256（`packaging/build-stt.sh` 或并入现有构建入口，产物 git-ignored）

## Owner 裁定

- 2026-12-21，owner（经 chief 聊天转达）：本票 **Surface=backend**、无 UI 设计（后端无 UI 设计，故无 UI 原型）。
- Design 门禁要求 `**Design:** <path> @ <sha>` 且拒绝 `n/a`：按 backend 补最小后端设计契约 `.scratch/voice-offline/design-contract.md @ 4112f98dc`，票面 `**Design:**` 指向该产物；不新增 UI 设计、不改需求/验收/Blocked by。

## 交接

- 阶段：spec → human
- 结论：转 `needs-decision`。退回原因：Design 门禁——票面与 `.scratch/voice-offline/spec.md` 均无 `**Surface:**` / `**Design:**`（提交 c9f49278b）。
- 分诊：验收条目可观测（whisper 服务 `/audio/transcriptions` 起在 `:9090`、`siliconflow.apiBase` 配置落盘、PM2 管理、macOS 实机 + Linux 容器各转写一段中文 clip、`build-stt.sh` 产 sha256）、`Blocked by: None` 正确、范围为单一 STT 包交付（双平台同一模型与配置），不属可自动补的三类；票面无 `## Owner 裁定` 段，不适用「已裁定待 Spec 补产物」例外。
- 需要谁定：请 owner 在票面写 `## Owner 裁定`，裁定本票 Surface（建议 `backend`）与 Design（`backend` → `n/a`；`ui` → 指定已冻结设计产物 `<path> @ <sha>` 并批准）。
- 后续：裁定后由 Spec 补票面与 `.scratch/voice-offline/spec.md` 的 Surface/Design 章节，过 Design 门禁后回 `ready-for-agent`。
