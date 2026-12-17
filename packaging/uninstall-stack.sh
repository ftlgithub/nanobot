#!/bin/bash
# Thin entry for uninstalling the nanobot voice stack.
# All logic (TUI, ownership guards, systemd/PM2 cleanup) lives in install-stack.sh.
#
# Usage: uninstall-stack.sh [--keep gateway,tts,stt,asr] [--purge] [--purge-data] [--yes]
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/install-stack.sh" --uninstall "$@"
