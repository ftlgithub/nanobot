# Offline installer releases

## v0.4.2 (2026-12-08, fork main + offline packaging; Kylin V11 x86_64 target)

Source commit: `8802fc230` (`fix(fork): suppress NAV when the answer denies the route`).
App wheel and WebUI were built from that commit. The only working-tree changes were
packaging-side (regenerated Linux lock + packaging docs + factory workspace seed), so the
build hook was run with `ALLOW_DIRTY=1`; no application source was modified.

> **Hashes are per-artifact, not per-commit.** Rebuilds of the same commit
> produce different SHA-256 (and slightly different sizes) because the app
> wheel embeds a build timestamp. Treat the table below as identifying one
> specific built artifact; rebuilds must be re-verified and re-recorded.

| Platform | Tarball | Size | SHA-256 |
|---|---|---|---|
| Linux x64 (glibc 2.17+) | `nanobot-offline-linux-x64-v0.4.2.tar.gz` | 213 MB | `98e8d4e13033f5d547e71ee8ffd60a59fe025573d53bc0f60b12e2855a9bec5a` |
| macOS arm64 | `nanobot-offline-macos-arm64-v0.4.2.tar.gz` | 124 MB | `f8f5d41e13eb0d2f27a1cea80cb10e83232af01af16cb99e2fcd43ec25d818de` |

Linux x64 and macOS arm64 were both rebuilt this round. The macOS arm64 v0.4.2 package was rebuilt on 2026-12-20 with `./packaging/build.sh macos` (same source `8802fc230`; `build.sh` now resolves the `uv python find 3.12` bin symlink and builds the app wheel with the bundled 3.12 interpreter; `requirements-macos-arm64.txt` was regenerated from `pyproject.toml` (89 → 108 pins, adding `aiohttp`/`yarl`/`sigstore` and current `ddgs`/`dulwich`/`pypdf` floors; lock sha256 `01f85c04ec672142956e964cd11cd6be9b5306c5942b293e0a1d2c44343312ba`)).

The Linux tarball was repacked on 2026-12-08 to correct `安装说明.md` (v0.3.5 version references, the stale 89-dependency count, and the missing extras `--data-dir`) and to make `nbctl.sh` auto-detect `<prefix>`/`<data-dir>` and show the WebUI on the configured WebSocket endpoint; the application wheel and WebUI remain from `8802fc230`, the guide fix is `5ce3e9357`, and the `nbctl.sh` fixes are `feb01900d` and `6cd580ff8`.

### Packaging fix: drop macOS xattr PAX headers

Both `tar` calls in `build.sh` now pass `--no-xattrs`. macOS bsdtar otherwise writes
`com.apple.provenance` as `LIBARCHIVE.xattr.*` PAX headers, and GNU tar warns per file on
extraction; the final artifact's `tar -xzf` on Kylin produced zero stderr lines. GNU tar 1.35
accepts the same flag, so no platform branch is needed.

### Factory workspace seed (added in this rebuild)

The main package now ships `packaging/workspace/`: `install.sh` overlays `SOUL.md` and
`TOOL_RULES.md` into `nanobot/templates/`, and `sync_workspace_templates()` seeds them into
the workspace on first gateway start. It only fills missing files, so an existing workspace
(including user customizations) is never overwritten; upgrades keep the current `SOUL.md`.

- Seed `SOUL.md` sha256 `3de8dfc6d076549e4123bbac6dd38b73672169ed5b46e0d4efbb8f65db2e7089`
- Seed `TOOL_RULES.md` sha256 `56f2e1cf09efe1a070dfe66354071531c55dd7280c1a3890766236316f01954e`

### Lock fix (the important change this round)

`packaging/locks/requirements-linux-x64.txt` was still the 0.3.x lock (89 pins): it was
missing `aiohttp`/`yarl`/`sigstore` and pinned `ddgs`/`dulwich`/`pypdf` below the 0.4.2
`pyproject` floors, so `pip check` failed on every install. Regenerated from the current
`pyproject.toml` with `uv pip compile pyproject.toml --python-version 3.12
--python-platform x86_64-unknown-linux-gnu` (107 pins, sha256
`da9e1da31c43fda7fbc023d8d698669c6aee4f0f398f49c8f2070cb4feecc9f6`), then re-applied the
three manylinux2014 caps: `pillow==12.2.0`, `rapidfuzz==3.13.0`, `tiktoken==0.11.0`.
The lock change was not committed when this was recorded.

### Contents (Linux x64)

- Standalone Python 3.12 (python-build-standalone `20260901`, x86_64-unknown-linux-gnu)
- 108 locked wheels (wheelhouse, manylinux2014 platform)
- Prebuilt WebUI (rebuilt with `bun run build` this round)
- TUI v0.4.2 Linux x64 native binary (sha256 `1aa2870c295ef0e9cd77ad53ab088e62c694e59d555a3b288e0d114054955a47`)
- `install.sh`, `install-interactive.sh`, `nbctl.sh`, `requirements.txt`, install notes

### Verification (2026-12-08, Kylin Linux Advanced Server V11 (Swan25), 192.168.12.58)

Target: x86_64, glibc 2.38, kernel 6.6.0, no pre-existing nanobot install.

- Offline install (`bash install.sh <prefix>`) exit 0; `nanobot v0.4.2`; imports of
  `nanobot`, `nanobot.agent.loop`, `nanobot.webui.ws_http`, `nanobot.channels.manager` OK.
- `pip check` reports only the three manylinux2014 caps (pillow/rapidfuzz/tiktoken);
  no missing packages and no other version conflicts.
- TUI binary is x86-64 ELF; `ldd` shows no missing libraries.
- Extras bundle installed twice, both exit 0 (idempotent): 3 CLI entries
  (`dct-north-cli`, `cli-anything-asset-historical-data`, `chart`), 6 skills, and the
  `fastgpt-knowledge` MCP merged into config with its command pointing at the bundled
  Python. Gateway logged `MCP server 'fastgpt-knowledge': connected, 3 capabilities registered`.
- Gateway smoke: `/health` (18799) returned 200 (version 0.4.2, websocket running);
  `/webui/bootstrap` (8765) returned 200 and issued a token; no listeners left behind.
- Re-verified on this artifact (new SHA): extraction produced zero warnings; install exit 0;
  gateway on 18801/8776 served `/health` and `/webui/bootstrap` with 200; the fresh
  workspace's `SOUL.md`/`TOOL_RULES.md` matched the shipped seed hashes; a pre-existing
  custom `SOUL.md` was left untouched.

### macOS arm64 v0.4.2 verification (2026-12-20, macOS 27.0 / Apple M4 / 24 GB)

- `install-stack.sh --check`: `操作系统：macOS 27.0`, `架构：arm64`, `C 库：Apple libc（macOS，不适用 glibc）`, `显卡：Apple M4`, `内存：24 GB`, `main/extras ✔ 可安装`, `tts/asr ✘` (macOS unsupported; Linux x86_64 + MetaX `mx-smi` required).
- Real install from the delivery directory with `install-stack.sh --yes --components main,extras --resident manual` into a temp prefix: all four steps (main/config/gateway/extras) done; `nanobot v0.4.2`, `/health` 200 (websocket running), `pip check` clean; extras wrote `cli-apps/installed.json`, workspace skills and the fastgpt-knowledge MCP. Re-running skips main/config/extras and also skips the gateway once detection sees it ready.
- The delivery directory `packaging/build/nanobot-delivery-v0.4.2/main/` and `SHA256SUMS` now include the macOS arm64 package and pass `build-delivery.sh --check`.

### Extras bundle (internal CLI / skills / MCP)

Same version as the main package; **cross-platform** (pure Python/markdown, no binaries).

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-extras-v0.4.2.tar.gz` | 6.0 MB | `25df576b3277881532dcd632c308d31b3149e3d8d1c5b6639d18712b5afd4a8d` |

Built from `7f299c6b5`; `BUILD-INFO.txt` inside records the source commit. Assets were restaged by `packaging/extras/stage-assets.sh` (6 skills, 3 CLI apps, 1 MCP) and are not committed.

Rebuilt at 2026-12-08 06:47 UTC after the exec-PATH Node.js failure: `cli-anything-asset-historical-data` 0.1.2 resolves Node from `NODE_BIN`/`NANOBOT_NODE_BIN`, PATH, common system/Homebrew locations, `/usr/local/node-*`, nvm, and Volta, so a gateway PATH that the agent exec sandbox does not inherit no longer breaks query-history; the extras installer now runs the JS bridge echo check with the agent's minimal PATH and aborts with `NODE_BIN` guidance when Node is unavailable. Verified on 192.168.12.58: install exit 0, installed version 0.1.2, minimal-PATH `js-test echo` returned ok, and mock query-history returned 60 records. The CLI fix is `asset-historical-data@f2db885`; the installer fix is `7f299c6b5`; the bundle also contains the earlier org-code and query-history stderr fixes.

### Known limitations

- The macOS arm64 v0.4.2 main package is provided; the install wizard supports main + extras on macOS (TTS/ASR remain Linux x64 + MetaX only). No macOS x64 build.
- The TTS offline bundle requires CUDA and does not apply to this box's MetaX N260
  (`mx-smi`); STT (whisper.cpp, CPU) can be built separately if voice is needed. Voice is
  outside this acceptance scope.
- The three manylinux2014 caps keep `pip check` reporting version mismatches; runtime APIs
  were verified compatible, and this is a deliberate trade-off.

## v0.3.5 (2026-09-16, fork main + offline packaging)

Source commit: `690bd530` (`build: reject dirty worktree in build.sh; record source commit in releases`).
Built from a clean tree at this commit.

> **Hashes are per-artifact, not per-commit.** Rebuilds of the same commit
> produce different SHA-256 (and slightly different sizes) because the app
> wheel embeds a build timestamp. Treat the table below as identifying one
> specific built artifact; rebuilds must be re-verified and re-recorded.

| Platform | Tarball | Size | SHA-256 |
|---|---|---|---|
| macOS arm64 | `nanobot-offline-macos-arm64-v0.3.5.tar.gz` | 86 MB | `0327675f47a94d0af6cdd59df9a7d97fdb3865a45ed4b69c84df79355e11049a` |
| Linux x64 (glibc 2.17+) | `nanobot-offline-linux-x64-v0.3.5.tar.gz` | 194 MB | `51bc62c0ff84bb8bac8c3c9a04db3b0e7ead526ae3cfd0561fd3e8fc894f1127` |

Tarballs live under `packaging/build/<platform>/` (git-ignored build output).

Rebuilt macOS 2026-09-23 (previous 86 MB / `05949ba9…` superseded): adds
`install-interactive.sh` + `nbctl.sh` into the tarball (2506 entries, +2 scripts,
otherwise same inputs). Built with `ALLOW_DIRTY=1` (test build). Verified: both
scripts present and `bash -n` clean; full clean-HOME install smoke not re-run on
this rebuild (delta is the two added scripts only).

### Extras bundle (internal CLI / skills / MCP)

Same version as the main package; **cross-platform** (all assets are pure
Python/markdown, no platform binaries).

| Tarball | Size | SHA-256 |
|---|---|---|
| `nanobot-extras-v0.3.5.tar.gz` | 6.0 MB | `8a829aca23f52a38b60cdbd7477080e03191e0fe9f9423186deb43503430a2ba` |

Rebuilt 2026-09-23 (previous 7.0 MB / `b2d5cd80…` superseded): `cli-anything-asset-historical-data`
0.1.1 with `__version__` synced to 0.1.1 (fixes `--version` reporting 0.1.0) and the Node
`bridge/` + vendored `node_modules` packed into the wheel, and all 6 skills re-copied
fresh from source. Built with `ALLOW_DIRTY=1` (test build). Verified: mock venv
install via `installer.py` exit 0 (all 6 steps); `import cli_anything.asset_historical_data`
OK with `__version__ == "0.1.1"` and `bridge/` present (2392 files, no pyc);
bridge `echo` + `soul-service` mock probes return ok through node (v22.23.2).
CLI entry needs `click`/`rich` from the host nanobot Python (installer is `--no-deps`
by design). Live query through the packaged wheel's bridge verified 2026-09-23 against
`192.168.12.42:19092`: `query-history` (temperature, 2026-07-02, original) returns real
records (`150.00 °C` samples). Same call against `192.168.12.156` connects cleanly
(~17 ms open, clean close) but returns empty `actualData/maxData/minData` — no data for
that device on that host, not a packaging issue.

Built from source commit `690bd530`; carries its own `BUILD-INFO.txt`.
Lives under `packaging/build/extras/` (git-ignored). Assets are **not**
versioned (internal IPs/GUIDs + MCP credentials, and this repo has a GitHub
remote) — reproduce them with `packaging/extras/stage-assets.sh`, then
`packaging/build-extras.sh`.

Install: `bash install-extras.sh <nanobot-prefix> <workspace>` (offline).
Contents: 3 CLI Apps (`dct-north-cli`, `cli-anything-asset-historical-data`,
`chart`), 6 skills, the `fastgpt-knowledge` MCP server.

### Contents (per tarball)

- Standalone Python 3.12 (uv-managed build for macOS; python-build-standalone
  `20260901` for Linux) + `install.sh` (two-step `--no-index` install)
- Locked wheelhouse (89 pins; Linux: pillow 12.2.0 / rapidfuzz 3.13.0 /
  tiktoken 0.11.0 capped for manylinux2014, see `packaging/locks/`)
- Prebuilt WebUI (`nanobot/web/dist`, from this checkout)
- Prebundled TUI native binary for the matching platform
- `requirements.txt` (platform lock copy used by `install.sh`)

### Verification (2026-09-17)

- macOS: fresh-extract + clean-HOME install → `nanobot v0.3.5`, modules OK;
  gateway smoke (bootstrap → new_chat → message → session.delete →
  health) PASS.
- Linux: `ubuntu:22.04` amd64 container, `--network none` → install OK;
  same smoke chain PASS (`deleted:true`, `health ok/running`).
- Import sweep on installed package: 324 modules OK; 7 failures are all
  known optional extras (aiohttp/api, matrix, slack, telegram, Windows-only).
- **Extras bundle** (same commit): macOS clean HOME + Linux `--network none`
  container — install exit 0 and idempotent on re-run; `run_cli_app` invoked
  all three CLI apps (`dct-north-cli`, `cli-anything-asset-historical-data`,
  `chart`); the 6 skills load with no duplicates and no residual
  `dct-north-cli`; the MCP server starts and lists 3 tools (gateway logs
  "connected, 3 capabilities registered"); `installed.json` carries no
  dev-machine paths and the MCP `command` points at the bundled Python.
  Both runs also re-passed the main-package smoke chain.
- Found and fixed while verifying extras: on a host with no registry cache and
  no network, `run_cli_app` crashed before reaching the local app fallback
  (upstream re-raises for required catalog sources). Fixed in
  `get_app()` — `# FORK-HOOK: fork-cli-apps-offline-catalog`.

### Known limits

- Third-party CLI Apps are not preinstalled; internal CLI/skill/MCP live in
  the separate `nanobot-extras-*` bundle (see offline-extras spec).
- No macOS x64 / Windows / Linux arm64 builds.
- Linux pins diverge from macOS for 3 compiled packages (see above);
  runtime API usage verified compatible.
- Tarball `tar` on macOS emits `LIBARCHIVE.xattr` warnings on Linux
  extraction — harmless, ignored.
