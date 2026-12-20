#!/bin/bash
# Black-box tests for packaging/build-delivery.sh.
#
# Builds into a temp directory with dummy package artifacts, asserts the flat
# delivery file set, permissions, docs sync and SHA256SUMS verification.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILDER="$REPO/packaging/build-delivery.sh"
VERSION="$(grep -E '^version' "$REPO/pyproject.toml" | head -1 | cut -d'"' -f2)"
T="$(mktemp -d "${TMPDIR:-/tmp}/delivery-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "ok   $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
check() { if eval "$2"; then ok "$1"; else bad "$1 :: $2"; fi; }

ART="$T/artifacts"
OUT="$T/out"
mkdir -p "$ART/main" "$ART/voice"
for rel in \
  "main/nanobot-offline-linux-x64-v${VERSION}.tar.gz" \
  "main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz" \
  "main/nanobot-extras-v${VERSION}.tar.gz" \
  "main/测试交付说明.md" \
  "voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz" \
  "voice/nanobot-asr-linux-x64-metax-v${VERSION}.tar.gz" \
  "voice/dct-nanobot.zip" \
  "voice/语音交付说明.md"; do
  printf 'dummy package: %s\n' "$rel" > "$ART/$rel"
done

bash "$BUILDER" --out "$OUT" --artifacts "$ART" > "$T/build.out" 2>&1
build_rc=$?
check "build-delivery exits 0" '[ "$build_rc" = 0 ]'

check "root launcher, driver and uninstaller present" \
  'for f in start-installer-webui.sh install-stack-driver.sh install-stack.sh uninstall-stack.sh; do [ -f "$OUT/$f" ] || exit 1; done'
check "webui runtime assets and server present" \
  'for f in webui/start-installer-webui.sh webui/app/index.html webui/app/app.js webui/app/state.js webui/app/styles.css webui/server/__main__.py webui/server/http.py webui/server/auth.py webui/server/state.py webui/server/task.py; do [ -f "$OUT/$f" ] || exit 1; done'
check "runtime files are executable where expected" \
  '[ -x "$OUT/start-installer-webui.sh" ] && [ -x "$OUT/webui/start-installer-webui.sh" ] && [ -x "$OUT/install-stack.sh" ] && [ -x "$OUT/uninstall-stack.sh" ] && [ -x "$OUT/voice/install-voice.sh" ]'
check "webui runtime has no caches or test files" \
  '[ -z "$(find "$OUT/webui" -name __pycache__ -print)" ] && [ ! -e "$OUT/webui/tests" ] && [ ! -e "$OUT/webui/prototype" ]'
check "docs tree carries updated WebUI docs" \
  'cmp -s "$REPO/packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && cmp -s "$REPO/packaging/docs/INSTALL-WIZARD.zh-CN.md" "$OUT/docs/INSTALL-WIZARD.zh-CN.md"'
check "delivery note lives at root and is source-synced" \
  'cmp -s "$REPO/packaging/docs/交付说明.md" "$OUT/交付说明.md" && [ ! -e "$OUT/docs/交付说明.md" ]'
check "top manifest covers new delivery files and excludes nested manifests" \
  'for f in ./start-installer-webui.sh ./install-stack-driver.sh ./webui/app/index.html ./webui/app/state.js ./webui/server/__main__.py ./install-stack.sh ./uninstall-stack.sh ./交付说明.md; do grep -Fq "  $f" "$OUT/SHA256SUMS" || exit 1; done; ! grep -q "SHA256SUMS" "$OUT/SHA256SUMS"'
check "top manifest lists all package files and docs" \
  'for f in ./main/nanobot-offline-linux-x64-v${VERSION}.tar.gz ./main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz ./main/nanobot-extras-v${VERSION}.tar.gz ./voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz ./voice/dct-nanobot.zip ./voice/install-voice.sh ./docs/INSTALL-WEBUI-WIZARD.zh-CN.md; do grep -Fq "  $f" "$OUT/SHA256SUMS" || exit 1; done'
check "nested package manifests cover packages" \
  'grep -Fq "  nanobot-offline-linux-x64-v${VERSION}.tar.gz" "$OUT/main/SHA256SUMS" && grep -Fq "  nanobot-offline-macos-arm64-v${VERSION}.tar.gz" "$OUT/main/SHA256SUMS" && grep -Fq "  nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz" "$OUT/voice/SHA256SUMS"'
check "delivery check mode verifies manifests" \
  'bash "$BUILDER" --check --out "$OUT" > "$T/check.out" 2>&1'
check "in-place refresh keeps packages and updates scripts" \
  'touch "$T/marker"; bash "$BUILDER" --out "$OUT" > "$T/refresh.out" 2>&1 && cmp -s "$ART/main/nanobot-extras-v${VERSION}.tar.gz" "$OUT/main/nanobot-extras-v${VERSION}.tar.gz" && bash "$BUILDER" --check --out "$OUT" >/dev/null 2>&1'
check "delivery note mentions protocol, already_ready and three extension values" \
  'grep -Fq "install-stack-driver.sh" "$OUT/交付说明.md" && grep -Fq "already_ready" "$OUT/交付说明.md" && grep -Fq "三项扩展配置值" "$OUT/交付说明.md" && grep -Fq "start-installer-webui.sh" "$OUT/交付说明.md"'
check "delivery note documents macOS arm64 main package" \
  'grep -Fq "macOS arm64" "$OUT/交付说明.md" && grep -Fq "nanobot-offline-macos-arm64-v${VERSION}.tar.gz" "$OUT/交付说明.md"'
check "build rejects missing artifacts source" \
  '! bash "$BUILDER" --out "$T/missing" --artifacts "$T/no-such-artifacts" > "$T/missing.out" 2>&1'
check "check mode fails after tampering" \
  'printf x >> "$OUT/install-stack.sh"; ! bash "$BUILDER" --check --out "$OUT" > "$T/tamper.out" 2>&1'

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
