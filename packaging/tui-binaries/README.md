# Pre-bundled TUI binaries for the offline installer (ticket 04)

Fetched from upstream GitHub releases; re-downloadable, NOT versioned in git
(see root `.gitignore`: `nanobot/tui/bin/nanobot-tui-*`).

| Asset | Release | SHA-256 |
|---|---|---|
| `nanobot-tui-darwin-arm64.zip` (27,994,049 B) | v0.4.2 | `de1145d7c5e795d193009c76d1a2422039e6492804282244b87cef94b842050f` |
| `nanobot-tui-linux-x64.zip` (47,851,562 B) | v0.4.2 | `1aa2870c295ef0e9cd77ad53ab088e62c694e59d555a3b288e0d114054955a47` |

Re-fetch:

```bash
cd nanobot/tui/bin
gh release download v0.4.2 --repo HKUDS/nanobot \
  --pattern "nanobot-tui-darwin-arm64.zip*" \
  --pattern "nanobot-tui-linux-x64.zip*"
sha256sum -c *.sha256
```

Layout expected by `nanobot/cli/tui_launcher.py`: the extracted binary must
exist at `nanobot/tui/bin/nanobot-tui-<system>-<machine>` (no `.zip` suffix),
executable bit set. Unpack the platform zip during tarball assembly:

```bash
unzip -o -q nanobot-tui-darwin-arm64.zip nanobot-tui-darwin-arm64
chmod +x nanobot-tui-darwin-arm64
```

Verified 2026-09-16: darwin-arm64 binary executes on this machine.
