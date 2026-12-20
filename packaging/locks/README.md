# Offline packaging — dependency locks

Locked dependency sets for the offline installer tarballs, generated from
`pyproject.toml` via `uv pip compile` (Python 3.12).

| File | Target |
|---|---|
| `requirements-macos-arm64.txt` | macOS arm64 |
| `requirements-linux-x64.txt` | Linux x64, glibc 2.17+ (`x86_64-unknown-linux-gnu`) |

Regenerate after any `pyproject.toml` dependency change:

```bash
uv pip compile pyproject.toml --python-version 3.12 \
  -o packaging/locks/requirements-macos-arm64.txt
uv pip compile pyproject.toml --python-version 3.12 \
  --python-platform x86_64-unknown-linux-gnu \
  -o packaging/locks/requirements-linux-x64.txt
```

## Slim production environment

The offline package uses a **slim** env: only `pyproject` `dependencies`
(no `dev`/test extras, no channel extras — websocket needs none).
Verified for v0.4.2: Linux x64 lock has 107 pins (2026-12-08); macOS arm64 lock
has 108 pins (regenerated 2026-12-20 from the same `pyproject.toml`, adding
`aiohttp`/`yarl`/`sigstore` and current `ddgs`/`dulwich`/`pypdf` floors).
`import nanobot` + all key modules + both console scripts (`nanobot`,
`nanobot-desktop-tui`) work.
Do NOT freeze from a dev conda env (pulls in unrelated packages).

### manylinux2014 caps (Linux lock only)

Three pins are pinned below what `pyproject.toml` allows because the newer
wheels raise the glibc floor above 2.17 (manylinux2014). They are load-bearing
for the "glibc 2.17+" target and carry inline `# manylinux2014 cap` comments:
`pillow`, `rapidfuzz`, `tiktoken`. `pip check` reports them as version
mismatches by design; runtime APIs were verified against the app. Regenerating
the lock restores the newer pins — re-apply these three caps afterwards.
