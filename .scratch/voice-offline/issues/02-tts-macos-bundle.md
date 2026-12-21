# 02 — TTS macOS bundle

**What to build:** macOS 可用的离线语音合成包：现有 FastAPI 服务源码 + 重建的 standalone 运行环境 + Qwen3-TTS MLX 模型（2.5GB）+ PM2；POST `/v1/audio/speech` 返回可播放音频。

**Blocked by:** None — 与 01 可并行

**Surface:** backend

**Design:** `.scratch/voice-offline/design-contract.md @ 4112f98dc`

**模块:** `packaging/build-tts.sh`、`packaging/tts/`

**测试 seam:** 运行中的 `POST http://127.0.0.1:8081/v1/audio/speech` 返回可播放音频（非空、时长/采样率正常）；`packaging/build-tts.sh` 产出的 tarball 含 `BUILD-INFO.txt` 且 `SHA256SUMS` 校验通过。

> 🔵
**Status:** ready-for-agent

- [ ] 服务源码取自 `chrome-extension/tts-server/` 现状（含 `main.py` + helper 模块）
- [ ] 运行环境重建为 standalone Python + wheels（conda 1.7GB 不可直接搬；与主包同款做法）
- [ ] 模型：`mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit`（2.5GB，已在 HF 缓存）
- [ ] PM2 配置（沿用现有 `tts-server` 管理方式）
- [ ] 本机验证：POST `/v1/audio/speech` 返回可播放音频（时长/采样率正常，非空文件）
- [ ] 组包脚本 + sha256；包内附 `BUILD-INFO.txt`（来源 commit/日期）

## Owner 裁定

- 2026-12-21，owner（经 chief 聊天转达）：本票 **Surface=backend**、无 UI 设计（后端无 UI 设计，故无 UI 原型）。
- Design 门禁要求 `**Design:** <path> @ <sha>` 且拒绝 `n/a`：按 backend 补最小后端设计契约 `.scratch/voice-offline/design-contract.md @ 4112f98dc`，票面 `**Design:**` 指向该产物；不新增 UI 设计、不改需求/验收/Blocked by。

## 交接

- 阶段：spec → human
- 结论：转 `needs-decision`。退回原因：票面无 `## 交接` 段（提交 `db19ac5bc` 仅改状态，提交说明为「Design 门禁：票与 spec 无 Surface/Design」）；票面与 `.scratch/voice-offline/spec.md` 均无 `**Surface:**` / `**Design:**`。
- 分诊：验收条目可观测（服务源码落在包内、standalone 运行环境、指定 MLX 模型、PM2 配置、本机 POST `/v1/audio/speech` 返回可播放音频、组包脚本产 sha256 + `BUILD-INFO.txt`）、`Blocked by: None` 正确（与 01 可并行）、范围为单一 TTS macOS 包交付，不属可自动补的三类；票面无 `## Owner 裁定` 段，不适用「已裁定待 Spec 补产物」例外。
- 需要谁定：请 owner 在票面写 `## Owner 裁定`，裁定本票 Surface（建议 `backend`）与 Design（`backend` → `n/a`；`ui` → 指定已冻结设计产物 `<path> @ <sha>` 并批准）。
- 后续：裁定后由 Spec 补票面与 `.scratch/voice-offline/spec.md` 的 Surface/Design 章节，过 Design 门禁后回 `ready-for-agent`。
