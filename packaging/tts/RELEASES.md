# TTS offline bundle releases

## v0.4.2 Linux x64 (Metax/MACA, 2026-12-15)

Build config commit: `6fee32eb1`. Build script: `packaging/build-tts.sh metax`,
run on the Metax host (needs docker + `mx-smi`; Python tarball and wheelhouse are
cached under `packaging/build/tts/linux-x64-metax/`). Dependency lock:
`requirements-linux-x64-metax.txt` (generated from `.in`/`.excludes` by `uv pip
compile --python-version 3.12 --python-platform x86_64-unknown-linux-gnu`).
Runtime shim: `sitecustomize.metax.py` (installed as `service/sitecustomize.py`,
loaded via `PYTHONPATH`).

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-tts-linux-x64-metax-v0.4.2.tar.gz` | 7.9 GB | `3bb7771214885397b9841af2b33e90e0b4410822ae95524c1b127f063800a17b` |

Recut on 2026-12-18 so the shipped PM2 config carries the optional TTS port
(`TTS_PORT`, default 8081) as well as the 2026-12-16 LAN bind:
`TTS_HOST=0.0.0.0` makes the service listen on all interfaces (default stays
`127.0.0.1`). The earlier artifact `6c4e84b8…` is superseded.

Tarball lives under `packaging/build/tts/linux-x64-metax/` (git-ignored);
`SHA256SUMS` next to it. Contains:

- Standalone Python 3.12.14 (python-build-standalone `20260901`, linux x86_64).
- torch 2.10.0+metax3.8.2.2, torchaudio 2.4.1+metax3.8.2.2, torchgen and torio
  extracted from `vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64`.
- Locked wheelhouse (83 pins): transformers 5.15.1, faster-qwen3-tts 0.4.0,
  qwen-tts-hf 0.1.1.post1, speech-to-speech 0.2.12, accelerate 1.12.0,
  onnxruntime 1.32.0, numpy 2.2.6, sox 1.4.1; gradio and the CUDA/torch stack
  excluded (torch runtime deps sympy/networkx/jinja2/setuptools pinned in the
  lock).
- MACA 3.8.2.6 user space (`maca/lib`, `maca/lib64`, `maca/etc`, plus
  `maca/mxgpu_lib/*.so*` for `libmxomp.so`); `*.a`/`cmake`/compiler removed.
  Host only needs KMD 3.8.1.
- Service source (same files as the CUDA bundle) + `sitecustomize.py`.
- Model `Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice` (bf16, ~4.2 GB).
- PM2 config pinned to GPU1 (`MACA_VISIBLE_DEVICES=1`, `CUDA_VISIBLE_DEVICES=1`),
  `MACA_MPS_MODE=1`, bundled `MACA_PATH`/`LD_LIBRARY_PATH`, `PYTHONPATH`.
- `安装说明.md`, `BUILD-INFO.txt`.

### Verification (2026-12-15, `.58` Kylin V11 + 2 × MXN260)

- PM2 start → both CUDA graphs captured → `/health` 200 in under 50 s (restart 38 s).
- Short text: RTF 0.763; long text 217 chars → 43.17 s audio, RTF 0.692.
- 10-run median RTF 0.726, first chunk 0.553 s, max RTF 0.760.
- 3 concurrent requests serialized without errors; mid-stream disconnect recovers.
- GPU1 only, ~5.9 GB VRAM; GPU0 unchanged at 92.7%.
- Coexists with `whisper-server` (STT, port 9090); STT transcribed the synthesized clip.
- Evidence in `packaging/build/tts/linux-x64-metax/verify-20261215/`.

### Known caveats

- `MACA_MPS_MODE=1` is mandatory: without it `torch.cuda.Stream()` hangs silently
  before CUDA graph capture. With it, the MACA runtime busy-waits on one thread
  (about 1.2 cores, shown as 100 % in pm2 because that is per core). This is a
  platform behaviour, not a TTS leak: the vLLM engines inside the ASR and LLM
  containers busy-wait at 139–146 % as well, so running TTS in a container would
  not remove it.
- transformers must stay at 5.15.1 with the dynamic-cache shim; 5.16.1 hits a
  cache index error during generation, 5.17.0/5.18.0 fail loading (`MimiConfig`
  has no `rope_theta`), 4.57.3 lacks `standardize_rope_params`.
- `language: "zh"` is rejected by the service; use `auto`/`chinese`.
- Log shows harmless `SoX could not be found!` and `Maca compiler path not found!`
  messages on startup.
- 24-hour `mx-smi dmon` observation completed on 2026-12-16: no sample at or
  above 85 °C (GPU0 max 82 °C, GPU1 max 73 °C), power peaks 216 W / 90 W against
  the 248 W cap, GPU1 VRAM peak 59 %. Desktop browser-extension TTS playback and
  STT transcription were confirmed working by the user on 2026-12-16.

## v0.3.5 macOS arm64 (rebuilt 2026-09-18)

Source commit: `46c9b3b9dbab13551fbb1c88d81b7bba2ea1debe`.
Build script: `packaging/build-tts.sh macos` (runs natively on macOS; needs the
uv-managed Python 3.11 and the MLX 6bit model in the local HF cache). Built with
`ALLOW_DIRTY=1` because the builder itself carried the fixes below; the payload
is unaffected.

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-tts-macos-arm64-v0.3.5.tar.gz` | 2.8 GB | `51cab408fe4d6513d3b077ec1d3c97c04a83d383f7aea26901e6d62f06b5cb64` |

Tarball lives under `packaging/build/tts/macos-arm64/` (git-ignored);
`SHA256SUMS` next to it (`shasum -c` passes); no `.DS_Store`. Contains
uv-managed standalone Python 3.11, the macOS wheelhouse
(`requirements-macos-arm64.txt`), the extension service source, the MLX 6bit
weights in the HF hub cache layout (`models/hub/models--mlx-community--…`),
PM2 config, `安装说明.md`, `BUILD-INFO.txt`.

Service source predates the Linux `backend="torch"` change; macOS forces the MLX
branch regardless of that key, so behavior matches production.

### Verification (offline, on this machine)

Installed the running services' ports: stopped PM2 `whisper-server`/`tts-server`,
extracted this tarball to a temp dir, started it with only
`HF_HOME=<bundle>/models HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1` and the bundled
Python — no patching of any kind.

- `/health` → `{"status":"ok"}` in ~50 s; startup log shows the model loaded from
  the bundle path (`…/models/hub/models--mlx-community--…/snapshots/…`), i.e. no
  network access.
- `POST /v1/audio/speech` ("你好，这是离线包合成测试") → HTTP 200, 76 base64 WAV
  chunks totalling 2.43 s at 16 kHz (MLX output varies slightly run to run).
- Installed for real: extracted to `~/nanobot-voice` and started through the
  bundle's `ecosystem.tts.config.js` under PM2 (the documented install path).
  Besides the curl above, it served the browser extension's playback requests
  (three further `POST /v1/audio/speech`, all HTTP 200), so the
  extension → `:8081` path is verified with this artifact.

### Fixed in this rebuild — all three were silent

1. **Cache layout**: `HF_HOME` resolves caches from `<HF_HOME>/hub/`, so the
   previous flat `models/models--*` layout made the service try to download and
   die offline with `LocalEntryNotFoundError`. Now `models/hub/models--*`.
2. **Symlinks**: macOS `cp -r` dereferences the cache's relative symlinks,
   duplicating every blob — 5.0 GB for a 2.5 GB model. `cp -R` preserves them,
   dropping the tarball from 5.0 GB to 2.8 GB.
3. **`.DS_Store`** leaked from the source cache into the tarball; packing now
   deletes them (Linux branch already did).

The earlier 5.0 GB artifact (`c762575d…`) is obsolete — it could not start on an
offline machine at all.

## v0.3.5 Linux x64 (2026-09-18)

Source commit: `86b2257882332164b5b171a720793c7f843eea4e`.
Build script: `packaging/build-tts.sh linux` (one-click; run inside a Linux
container when the build host is macOS, since the staged Linux Python cannot
execute on macOS).

> **Hashes are per-artifact, not per-commit** (same rule as the main
> `packaging/RELEASES.md`): rebuilds must be re-verified and re-recorded.

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-tts-linux-x64-v0.3.5.tar.gz` | 6.7 GB | `f7d1560ba9f683ef1de3badb09ddb6175b3a5c29b13002b7b49af7e4dcf82e91` |

Tarball lives under `packaging/build/tts/linux-x64/` (git-ignored build
output); `SHA256SUMS` next to it.

### Contents

- Standalone Python 3.11 (`python-build-standalone 20260901`, linux x86_64)
- Locked wheelhouse, 120 pins (`packaging/tts/requirements-linux-x64.txt`):
  torch 2.14.0 (CUDA 13.0), faster-qwen3-tts 0.4.0, transformers 5.17.0,
  fastapi 0.139.2, uvicorn 0.51.0. `sox` pinned to 1.4.1 (1.5.0 is sdist-only,
  no wheel). `qwentts-cpp-python` (ggml extra) deliberately excluded at compile
  time — PyPI carries no wheel; upstream ships CUDA wheels via HuggingFace
  dataset only.
- Service source from the extension `tts-server` (main.py + helpers) with two
  Linux fixes: `backend="torch"` in both `setup_kwargs`, plus `model_name` /
  `device` via `NANOBOT_TTS_MODEL_DIR` / `NANOBOT_TTS_DEVICE` env (defaults keep
  macOS behavior byte-identical). PM2 config sets both env vars to the bundle.
  `INSTALL.linux.md`, `BUILD-INFO.txt`.
- Model: `Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice` (bf16, ~3.9 GB incl. tokenizer),
  fetched via ModelScope.

### Verification (2026-09-18, `python:3.11-slim` amd64 container)

- Tarball SHA-256 matches `SHA256SUMS`; 59287 entries; no `.DS_Store`/`__MACOSX`.
- Service files `py_compile` clean: COMPILE_OK.
- Import sweep against staged env: fastapi / uvicorn / soundfile / numpy /
  sox / torch 2.14.0+cu130 / faster_qwen3_tts — all OK.
- `import main` now selects the torch backend (previously died demanding the
  excluded ggml package): in a GPU-less container it stops at
  `ValueError: CUDA graphs require CUDA device`, which proves ggml is gone and
  the torch path is wired. Staged service files hash-match the edited sources.
- Local model dir proven loadable: `qwen_tts` type registration +
  `AutoConfig.from_pretrained(<bundle>/models/...)` → `LOCAL_DIR_CONFIG_OK`.

### Residual (needs target GPU box)

Full `/v1/audio/speech` smoke per `INSTALL.linux.md`: PM2 start → model load →
warmup → one synthesis → `/health`. Requires NVIDIA GPU (torch CUDA-graph
path; CPU-only targets are out of scope for this bundle).
