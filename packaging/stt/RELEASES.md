# STT offline bundle releases

> 2026-12-16: the CPU whisper bundles (v0.3.5 and earlier) are retired and no longer delivered. Speech-to-text ships as the Metax GPU ASR bundle (v0.4.2) above.

## v0.4.2 Linux x64 (Metax GPU ASR, 2026-12-15)

Build script: `packaging/build-asr.sh` (any host with docker + the vendor image;
the Metax host is the usual choice). Inputs: `packaging/stt/metax/start-asr.sh`,
`packaging/stt/metax/INSTALL.asr.md`.

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-asr-linux-x64-metax-v0.4.2.tar.gz` | 45 MB | `a7f4b417f6905dc944aaa382ae8df2d95d114f90983b7beabb934fdb0971f230` |

Delivered in `packaging/build/voice-delivery-v0.4.2/`. Contains the manager
script, the `soundfile`/`av` wheelhouse (installed offline into the container at
startup), `INSTALL.md` and `BUILD-INFO.txt`. No model weights and no container
image: the host needs the vendor image
`cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64`
and `/data/models/Qwen3-ASR-0.6B`.

### Verification (2026-12-15, `.58` Kylin V11 + 2 × MXN260)

- Bundle extracted to `/opt/`, `./start-asr.sh start` → container `qwen3-asr`
  ready on `127.0.0.1:9100` (GPU1, `MACA_MPS_MODE=1`, `--gpu-memory-utilization
  0.14 --max-model-len 8192`).
- 2.59 s clip → 0.42 s, text correct; 28.2 s clip → 0.81 s, full text correct.
- GPU1 59.4% (TTS ~6 GB + ASR ~9 GB); GPU0 unchanged.
- `start-asr.sh status` shows container, health code and GPU process table;
  `stop` removes the container.

### Known caveats

- The container installs `soundfile`/`av` at startup from the bundled
  wheelhouse; the vendor image lacks them (vLLM audio decode fails without).
- vLLM must bind `0.0.0.0` inside the container while the host publishes only
  `127.0.0.1` (otherwise docker-proxy cannot reach it).
- `MACA_MPS_MODE=1` is required, same as the TTS bundle.
- Startup: about 4–5 min first time (torch.compile ~46 s + graph capture),
  ~140 s with the compile cache.


## v0.3.5 (2026-09-18, one-click rebuild)

Source commit: `d92d679a28df9e6d657bdd3b4ac2e72b367df097` (plus uncommitted
`packaging/build-stt.sh`).
Build script: `packaging/build-stt.sh [macos|linux|all]` — both branches compile
whisper.cpp v1.9.1 from source: macOS natively (needs `cmake` + Xcode CLT),
Linux in a `centos:7` container (needs Docker, so it runs from any Mac).

> **Hashes are per-artifact, not per-commit** (same rule as the main
> `packaging/RELEASES.md`): rebuilds must be re-verified and re-recorded.

| Platform | Tarball | Size | SHA-256 |
|---|---|---|---|
| macOS arm64 | `nanobot-stt-macos-arm64-v0.3.5.tar.gz` | 1.3 GB | `d05a9f389693b079b4fd487c5bdeb8c7241264d0276304237f40189459c9fe8b` |
| Linux x64 (needs glibc ≥ 2.17) | `nanobot-stt-linux-x64-v0.3.5.tar.gz` | 1.4 GB | `c51fd3e472a4f1851e8459bd57c8bce0a8b7bbaee1df68304143ba64311b5681` |

Re-cut from `e642a719` after `packaging/stt/INSTALL.md` was corrected (the
directory tree claimed a `lib/` dir that macOS no longer has) and the Linux
build's yum cache was moved out of the wiped build dir so rebuilds reuse the
toolchain. Both platforms were re-verified below against these new artifacts.

Tarballs live under `packaging/build/stt/` (git-ignored build output);
`SHA256SUMS` next to them (`shasum -c` passes).

### Contents (per tarball)

- `whisper-server` (whisper.cpp v1.9.1) + `start-whisper.sh` (executable bit set
  by the script)
- macOS: **single self-contained binary** (static libs, Metal compiled in, no
  `lib/` dir); Linux: binary + versioned `.so` files in `lib/`
- `ggml-medium.bin` (1.5 GB, sha256
  `6c14d5ad...9c156208`, byte-identical to production `~/.whisper/models/`)
- Static ffmpeg (for `--convert`): macOS evermeet 7.1.1-tessus (intel,
  Rosetta on arm64); Linux johnvansickle static (rolling release)
- `ecosystem.stt.config.js`, `INSTALL.md`, per-platform `BUILD-INFO-*.txt`

### Verification (2026-09-18)

- macOS: `otool -L` lists **only system frameworks** (Accelerate, Metal,
  MetalKit, CoreFoundation, `libSystem`, `libc++`, `libobjc`) — no
  `/opt/homebrew` or `/usr/local` refs, asserted by the build. Running the
  server under `DYLD_PRINT_LIBRARIES=1` loads **zero** `/opt/homebrew` images.
  Metal is active (`ggml_metal_device_init: GPU name: MTL0 (Apple M4)`); ready
  after ~10 s; test clip ("你好，这是一个语音转写测试") →
  `{"text":"你好,这是一个语音转写测试。\n"}`.
- Linux (`centos:7` amd64 container, re-run on the re-cut artifact): `ldd` reports
  **0** unresolved libs (all resolve from bundled `lib/`); server ready after one
  10 s poll; same clip → identical Chinese text. Measured symbol floors across
  every shipped file: `GLIBC_2.17` (from `libggml-base`/`libgomp`; the rest are
  2.14), `GLIBCXX_3.4.19`, `CXXABI_1.3.7`, and ffmpeg carries no GLIBC symbols at
  all (fully static) — so any glibc ≥ 2.17 distro runs it; musl/Alpine does not.
  No instruction-set floor: the main binary uses no AVX, and `libggml-cpu` ships
  AVX kernels behind runtime dispatch (`ggml_cpu_has_avx2/avx512/fma` exists,
  and no AVX-512 code is present).
- Installed for real (macOS): tarball extracted to `~/nanobot-voice`, started through
  the bundle's own PM2 config (`BUNDLE_DIR=… pm2 start ecosystem.stt.config.js`) —
  the install path the tarball documents, previously untested. With a nanobot
  instance pointed at it (`siliconflow.apiBase=http://localhost:9090`) and the
  browser extension, three voice clips (webm → wav via the bundled ffmpeg) were
  transcribed with `auto-detected language: zh (p≈0.99)` and the agent acted on
  the transcript. Server log confirms Metal is compiled in
  (`MTL : EMBED_LIBRARY = 1`) with SME/DOTPROD/ARM_FMA/FP16_VA/MATMUL_INT8 = 1.
- Model sha gate passes in the script before packing.

### Why macOS is source-built (not assembled from brew)

An earlier assembly-from-brew attempt was **unshippable**: ggml loads its
backend plugins only from a **compile-time path**
(`/opt/homebrew/Cellar/ggml/<ver>/libexec`), with no environment override and
no fallback to the app directory — verified by hiding that directory, after
which the process aborted in `make_buft_list`. Copying the plugins into the
bundle therefore does nothing, so a brew-derived bundle dies on a clean Mac.
Compiling with `BUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_OPENMP=OFF` yields
one self-contained signed binary and removes the plugin, `libomp`, rpath and
re-signing problems entirely.

Two other assembly-era defects are worth remembering, because they were silent:
`otool -L` indents install names with a tab, so an anchored `grep '^/opt/homebrew'`
matches nothing and any "no absolute refs" check built on it is worthless; and
`install_name_tool` invalidates brew's code signature, after which macOS
SIGKILLs the process on load (exit 137) until it is ad-hoc re-signed.

### Deltas vs the 2026-09-17 manual build

- macOS switched from brew-assembly to a source build: the old bundle carried
  absolute `/opt/homebrew` refs, no `libomp`, and no way to reach its backend
  plugins — it would have failed on any machine without brew. The new artifact
  is self-contained **and** Metal-accelerated (the brew path was CPU-only).
- Linux is a fresh source rebuild (same v1.9.1 tag, same flags); ffmpeg and
  model bytes unchanged.
- `BUILD-INFO.txt` is per-platform (`BUILD-INFO-<platform>.txt` at build root,
  copied to `BUILD-INFO.txt` inside each tarball).
