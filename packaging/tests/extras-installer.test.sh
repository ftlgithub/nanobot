#!/bin/bash
# Black-box tests for packaging/extras/installer.py installed.json seeding.
#
# The only seam is the seeding function: a temp data dir, a temp prefix and a
# fake wheels dir whose filenames carry a version that no installer value used
# to hardcode. No pip, no network, no real ~/.nanobot.
#
# Runs on any Linux or macOS host with bash and python3.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
INSTALLER="$REPO/packaging/extras/installer.py"
[ -f "$INSTALLER" ] || { echo "missing $INSTALLER"; exit 1; }
PY="${PYTHON:-python3}"

T="$(mktemp -d "${TMPDIR:-/tmp}/extras-installer-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "ok   $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
check() { if eval "$2"; then ok "$1"; else bad "$1 :: $2"; fi; }

WHEELS="$T/wheels"
DATA="$T/data"
PREFIX="$T/prefix"
mkdir -p "$WHEELS" "$DATA" "$PREFIX"
: > "$WHEELS/dct_north_cli-9.9.9-py3-none-any.whl"
: > "$WHEELS/cli_anything_asset_historical_data-9.9.9-py3-none-any.whl"

seed() {
  "$PY" - "$INSTALLER" "$DATA" "$PREFIX" "$1" <<'EOF'
import importlib.util, sys
from pathlib import Path

installer_path, data_dir, prefix, wheels = sys.argv[1:5]
spec = importlib.util.spec_from_file_location("extras_installer", installer_path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
module.seed_installed_json(Path(data_dir), Path(prefix), Path(wheels), False)
EOF
}

field() {
  "$PY" -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
print(data["apps"][sys.argv[2]][sys.argv[3]])
' "$DATA/cli-apps/installed.json" "$1" "$2"
}

check "seeding exits 0 with staged wheels" 'seed "$WHEELS"'
check "installed.json is written" '[ -s "$DATA/cli-apps/installed.json" ]'
check "dct-north-cli version comes from its wheel filename" \
  '[ "$(field dct-north-cli version)" = 9.9.9 ]'
check "asset-historical-data version comes from its wheel filename" \
  '[ "$(field cli-anything-asset-historical-data version)" = 9.9.9 ]'
check "chart keeps its local 0.2.0 version" '[ "$(field chart version)" = 0.2.0 ]'
check "no stale hardcoded CLI version survives" \
  '! grep -Fq 0.1.2 "$DATA/cli-apps/installed.json" && ! grep -Fq 0.1.0 "$DATA/cli-apps/installed.json"'

MISSING="$T/wheels-missing"
mkdir -p "$MISSING"
: > "$MISSING/dct_north_cli-9.9.9-py3-none-any.whl"
check "seeding fails when a pip CLI wheel is missing" \
  '! seed "$MISSING" >"$T/missing.out" 2>&1 && grep -Fq "missing wheel for cli-anything-asset-historical-data" "$T/missing.out"'

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
