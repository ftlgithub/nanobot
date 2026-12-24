#!/bin/bash
# Black-box tests for packaging/build-delivery.sh.
#
# Builds into a temp directory with dummy package artifacts, asserts the flat
# delivery file set, permissions, docs sync and SHA256SUMS verification.
#
# The test note's three main-package SHA-256 values are pinned to the released
# main/SHA256SUMS through tests/fixtures/delivery-main-SHA256SUMS. Package bytes
# are not in the repo, so the delivered manifest is committed as a fixture and
# refreshed from the delivery directory whenever a main package is rebuilt.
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

BASH_BIN="$(command -v bash)"
REAL_SHA256SUM="$(command -v sha256sum || true)"
REAL_SHASUM="$(command -v shasum || true)"
STUB="$T/stub"
mkdir -p "$STUB"
cat > "$STUB/hash-stub" <<'EOF'
#!/bin/bash
# Minimal sha256sum/shasum stand-in. Emits localized success text whenever the
# calling locale is not C, so count assertions do not depend on host catalogs.
set -u
manifest=""
for arg in "$@"; do manifest="$arg"; done
[ -n "$manifest" ] || exit 2

case "${0##*/}" in
  sha256sum)
    if [ -n "${REAL_SHA256SUM:-}" ]; then hash_cmd=("$REAL_SHA256SUM")
    elif [ -n "${REAL_SHASUM:-}" ]; then hash_cmd=("$REAL_SHASUM" -a 256)
    else exit 127; fi
    ;;
  shasum)
    if [ -n "${REAL_SHASUM:-}" ]; then hash_cmd=("$REAL_SHASUM" -a 256)
    elif [ -n "${REAL_SHA256SUM:-}" ]; then hash_cmd=("$REAL_SHA256SUM")
    else exit 127; fi
    ;;
  *) exit 127 ;;
esac

loc="${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}"
case "$loc" in
  C|POSIX) ok="OK"; bad="FAILED" ;;
  *) ok="成功"; bad="失败" ;;
esac

status=0
while IFS= read -r line || [ -n "$line" ]; do
  [ -n "$line" ] || continue
  expected="${line%% *}"
  file="${line#*  }"
  digest=""
  if [ -f "$file" ]; then
    out="$("${hash_cmd[@]}" "$file" 2>/dev/null)" && digest="${out%% *}"
  fi
  if [ "$digest" = "$expected" ]; then
    printf '%s: %s\n' "$file" "$ok"
  else
    printf '%s: %s\n' "$file" "$bad"
    status=1
  fi
done < "$manifest"
exit "$status"
EOF
chmod +x "$STUB/hash-stub"

for tool in sha256sum shasum; do
  dir="$T/path-$tool"
  mkdir -p "$dir"
  for cmd in dirname grep head cut; do ln -s "$(command -v "$cmd")" "$dir/$cmd"; done
  ln -s "$STUB/hash-stub" "$dir/$tool"
done

run_stub_check() {
  env -u LC_ALL -u LC_MESSAGES -u LANG "$2" \
    PATH="$T/path-$1" \
    REAL_SHA256SUM="$REAL_SHA256SUM" REAL_SHASUM="$REAL_SHASUM" \
    "$BASH_BIN" "$BUILDER" --check --out "$3" >"$4" 2>&1
}

assert_counts() {
  grep -Fq "${ROOT_COUNT} 个文件按顶层 SHA256SUMS 校验；main/ ${MAIN_COUNT} 个，voice/ ${VOICE_COUNT} 个按各自 SHA256SUMS 校验" "$1"
}

MAIN_PKGS=(
  "nanobot-offline-linux-x64-v${VERSION}.tar.gz"
  "nanobot-offline-macos-arm64-v${VERSION}.tar.gz"
  "nanobot-extras-v${VERSION}.tar.gz"
)
MAIN_SUMS_FIXTURE="$REPO/packaging/tests/fixtures/delivery-main-SHA256SUMS"

docs_main_rows() {
  local rows=() line pkg sha
  while IFS= read -r line; do
    case "$line" in '|'*) ;; *) continue ;; esac
    for pkg in "${MAIN_PKGS[@]}"; do
      case "$line" in *"$pkg"*) ;; *) continue ;; esac
      sha="$(printf '%s' "$line" | grep -oE '[0-9a-f]{64}' | head -1)"
      [ "${#sha}" = 64 ] || return 1
      rows+=("$pkg $sha")
      break
    done
  done < "$1"
  [ "${#rows[@]}" = 3 ] || return 1
  printf '%s\n' "${rows[@]}" | sort
}

manifest_rows() {
  local rows=() sha pkg extra
  [ "$(grep -c . "$1")" = 3 ] || return 1
  while read -r sha pkg extra; do
    { [ "${#sha}" = 64 ] && [ -n "$pkg" ] && [ -z "$extra" ]; } || return 1
    rows+=("$pkg $sha")
  done < "$1"
  printf '%s\n' "${rows[@]}" | sort
}

docs_pin_main_manifest() {
  local docs_rows expected
  docs_rows="$(docs_main_rows "$1")" || return 1
  expected="$(manifest_rows "$2")" || return 1
  [ "$docs_rows" = "$expected" ]
}

note_with_stale_linux_sha() {
  local line sha
  while IFS= read -r line; do
    case "$line" in
      '|'*"${MAIN_PKGS[0]}"*)
        sha="$(printf '%s' "$line" | grep -oE '[0-9a-f]{64}' | head -1)"
        printf '%s\n' "${line/$sha/98e8d4e13033f5d547e71ee8ffd60a59fe025573d53bc0f60b12e2855a9bec5a}"
        ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$1"
}

ART="$T/artifacts"
OUT="$T/out"
mkdir -p "$ART/main" "$ART/voice"
for rel in \
  "main/nanobot-offline-linux-x64-v${VERSION}.tar.gz" \
  "main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz" \
  "main/nanobot-extras-v${VERSION}.tar.gz" \
  "voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz" \
  "voice/nanobot-asr-linux-x64-metax-v${VERSION}.tar.gz" \
  "voice/dct-nanobot.zip"; do
  printf 'dummy package: %s\n' "$rel" > "$ART/$rel"
done

bash "$BUILDER" --out "$OUT" --artifacts "$ART" > "$T/build.out" 2>&1
build_rc=$?
check "build-delivery exits 0" '[ "$build_rc" = 0 ]'

check "root launcher, driver and uninstaller present" \
  'for f in start-installer-webui.sh install-stack-driver.sh install-stack.sh install-stack-config.sh uninstall-stack.sh; do [ -f "$OUT/$f" ] || exit 1; done'
check "webui runtime assets and server present" \
  'for f in webui/start-installer-webui.sh webui/app/index.html webui/app/app.js webui/app/state.js webui/app/styles.css webui/server/__main__.py webui/server/http.py webui/server/auth.py webui/server/state.py webui/server/task.py; do [ -f "$OUT/$f" ] || exit 1; done'
check "runtime files are executable where expected" \
  '[ -x "$OUT/start-installer-webui.sh" ] && [ -x "$OUT/webui/start-installer-webui.sh" ] && [ -x "$OUT/install-stack.sh" ] && [ -x "$OUT/uninstall-stack.sh" ] && [ -x "$OUT/voice/install-voice.sh" ]'
check "webui runtime has no caches or test files" \
  '[ -z "$(find "$OUT/webui" -name __pycache__ -print)" ] && [ ! -e "$OUT/webui/tests" ] && [ ! -e "$OUT/webui/prototype" ]'
check "shared model config module and TUI model screen are packaged" \
  '[ -f "$OUT/webui/model_config.py" ] && [ -f "$OUT/install-stack-model-ui.sh" ]'
check "model config module and model screen are covered by the top manifest" \
  'grep -Fq "  ./webui/model_config.py" "$OUT/SHA256SUMS" && grep -Fq "  ./install-stack-model-ui.sh" "$OUT/SHA256SUMS"'
check "delivery docs document model configuration and the shared module" \
  'grep -Fq "模型配置" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "webui/model_config.py" "$OUT/交付说明.md" && grep -Fq "install-stack-model-ui.sh" "$OUT/交付说明.md" && grep -Fq "NANOBOT_MODEL_API_KEY" "$OUT/docs/INSTALL-WIZARD.zh-CN.md" && grep -Fq "NANOBOT_MODEL_API_KEY" "$OUT/docs/INSTALL-STACK.zh-CN.md" && grep -Fq "未配置模型" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "custom-<host>" "$OUT/docs/CONFIG-STACK.zh-CN.md"'
check "model configuration docs stay source-synced" \
  'cmp -s "$REPO/packaging/docs/CONFIG-STACK.zh-CN.md" "$OUT/docs/CONFIG-STACK.zh-CN.md" && cmp -s "$REPO/packaging/docs/INSTALL-STACK.zh-CN.md" "$OUT/docs/INSTALL-STACK.zh-CN.md" && cmp -s "$REPO/packaging/docs/INSTALL-WIZARD.zh-CN.md" "$OUT/docs/INSTALL-WIZARD.zh-CN.md"'
check "docs tree carries updated WebUI docs" \
  'cmp -s "$REPO/packaging/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && cmp -s "$REPO/packaging/docs/INSTALL-WIZARD.zh-CN.md" "$OUT/docs/INSTALL-WIZARD.zh-CN.md"'
check "delivery note lives at root and is source-synced" \
  'cmp -s "$REPO/packaging/docs/交付说明.md" "$OUT/交付说明.md" && [ ! -e "$OUT/docs/交付说明.md" ]'
check "delivery acceptance guide lives at root and is source-synced" \
  'cmp -s "$REPO/packaging/docs/测试验收指南.zh-CN.md" "$OUT/测试验收指南.zh-CN.md" && [ ! -e "$OUT/docs/测试验收指南.zh-CN.md" ]'
check "main test note is refreshed from source and not left in docs" \
  'cmp -s "$REPO/packaging/docs/测试交付说明.md" "$OUT/main/测试交付说明.md" && [ ! -e "$OUT/docs/测试交付说明.md" ] && grep -Fq "测试验收指南.zh-CN.md" "$OUT/main/测试交付说明.md" && ! grep -q "macOS arm64 产物不在本次交付范围" "$OUT/main/测试交付说明.md"'
check "main test note lists one sha256 row per main package" \
  'docs_main_rows "$OUT/main/测试交付说明.md"'
check "main test note sha256 values pin to main/SHA256SUMS" \
  'docs_pin_main_manifest "$OUT/main/测试交付说明.md" "$MAIN_SUMS_FIXTURE"'
check "stale linux main package sha256 in the test note is rejected" \
  'note_with_stale_linux_sha "$OUT/main/测试交付说明.md" > "$T/stale-note.md" && ! docs_pin_main_manifest "$T/stale-note.md" "$MAIN_SUMS_FIXTURE"'
check "voice delivery note is refreshed from source and not left in docs" \
  'cmp -s "$REPO/packaging/docs/语音交付说明.md" "$OUT/voice/语音交付说明.md" && [ ! -e "$OUT/docs/语音交付说明.md" ] && ! grep -q "192.168.12.58\|packaging/" "$OUT/voice/语音交付说明.md"'
check "acceptance guide covers required sections" \
  'for kw in "交付物在哪" "测试前环境" "怎么开始" "验收步骤与通过标准" "已知边界" "常见问题" "7.8 GB" "main+extras"; do grep -Fq "$kw" "$OUT/测试验收指南.zh-CN.md" || exit 1; done'
check "acceptance guide documents user session isolation acceptance" \
  'grep -Fq "/api/sessions?user_id=" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "两个不同 user_id" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "互不可见" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "删除后映射清理" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "不带 user_id" "$OUT/测试验收指南.zh-CN.md"'
check "acceptance guide documents legacy map migration on first start" \
  'grep -Fq "user_session_map.json" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "旧映射" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "只导入一次" "$OUT/测试验收指南.zh-CN.md"'
check "delivery note summarizes user session isolation" \
  'grep -Fq "会话隔离" "$OUT/交付说明.md" && grep -Fq "/api/sessions?user_id=" "$OUT/交付说明.md"'
check "docs pin default auth-off, open LAN and the --lan off withdrawal" \
  'grep -Fq "websocketRequiresToken" "$OUT/docs/INSTALL-STACK.zh-CN.md" && grep -Fq "默认开放局域网访问（接口无鉴权，仅限可信内网" "$OUT/docs/INSTALL-STACK.zh-CN.md" && grep -Fq -- "--lan off" "$OUT/docs/INSTALL-STACK.zh-CN.md" && grep -Fq "websocketRequiresToken" "$OUT/docs/INSTALL-STACK.ai.md" && grep -Fq "默认开放局域网 bootstrap（接口无鉴权，仅限可信内网" "$OUT/docs/INSTALL-STACK.ai.md" && grep -Fq "websocketRequiresToken" "$OUT/交付说明.md" && grep -Fq "仅限可信内网" "$OUT/交付说明.md" && grep -Fq "websocketRequiresToken" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "bootstrap is localhost-only" "$OUT/测试验收指南.zh-CN.md" && grep -Fq -- "--lan off" "$OUT/测试验收指南.zh-CN.md"'
check "acceptance guide documents voice unpack prerequisite before TTS/ASR" \
  'grep -Fq "测 TTS/ASR 前需先在目标机解压 voice 包到" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "仅测 main+extras 时不要勾选 TTS/ASR" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "TTS 语音包" "$OUT/测试验收指南.zh-CN.md"'
check "acceptance guide documents installed-vs-delivery reconcile before reinstall" \
  'grep -Fq "4.2 已装组件与交付包是否同版本：先对账再重装" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "sha256sum -c SHA256SUMS" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "shasum -a 256 -c SHA256SUMS" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "tar -xOzf" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "运行时产物" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "同版本" "$OUT/测试验收指南.zh-CN.md" && grep -Fq "无需重装" "$OUT/测试验收指南.zh-CN.md"'
check "webui wizard docs document voice unpack and validation/detect hints" \
  'grep -Fq "测 TTS/ASR 前需先在目标机解压 voice 包到" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "tar -xzf nanobot-tts-linux-x64-metax-v0.4.2.tar.gz -C /opt/" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "tar -xzf nanobot-asr-linux-x64-metax-v0.4.2.tar.gz -C /opt/" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "请先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "请先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md" && grep -Fq "TTS 语音包" "$OUT/docs/INSTALL-WEBUI-WIZARD.zh-CN.md"'
check "internal-only docs stay out of delivery docs" \
  'for f in INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md REHEARSAL-FULL-REINSTALL.zh-CN.md VENDOR-METAX-HOST-HANG.md VENDOR-METAX-TTS-DEPLOY.md VLLM-OMNI-VERIFY.zh-CN.md; do [ ! -e "$OUT/docs/$f" ] || exit 1; done'
check "public docs remain in delivery docs" \
  'for f in CONFIG-STACK.zh-CN.md INSTALL-STACK.zh-CN.md INSTALL-STACK.ai.md INSTALL-WEBUI-WIZARD.zh-CN.md INSTALL-WIZARD.zh-CN.md OVERVIEW-STACK.zh-CN.md; do [ -f "$OUT/docs/$f" ] || exit 1; done'
check "delivery docs and guide contain no internal traces" \
  '! grep -rnE "/Users/|/Users/[^/]+|\.orca/bots|qa-butler|dev-butler|\.scratch/|item [0-9]+|票 ?[0-9]+|feat/|sync/v0\.4\.2|192\.168\.|/root/dct-ai|对照票|KYLIN-VERIFY|证据册|packaging/" "$OUT/测试验收指南.zh-CN.md" "$OUT/交付说明.md" "$OUT/main/测试交付说明.md" "$OUT/voice/语音交付说明.md" "$OUT/docs"'
check "delivery note points testers to acceptance guide first" \
  'grep -Fq "测试人员先读" "$OUT/交付说明.md" && grep -Fq "[测试验收指南.zh-CN.md](测试验收指南.zh-CN.md)" "$OUT/交付说明.md"'
check "top manifest covers new delivery files and excludes nested manifests" \
  'for f in ./start-installer-webui.sh ./install-stack-driver.sh ./install-stack-config.sh ./webui/app/index.html ./webui/app/state.js ./webui/server/__main__.py ./install-stack.sh ./uninstall-stack.sh ./交付说明.md ./测试验收指南.zh-CN.md ./main/测试交付说明.md; do grep -Fq "  $f" "$OUT/SHA256SUMS" || exit 1; done; ! grep -q "SHA256SUMS" "$OUT/SHA256SUMS"'
check "top manifest lists all package files and docs" \
  'for f in ./main/nanobot-offline-linux-x64-v${VERSION}.tar.gz ./main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz ./main/nanobot-extras-v${VERSION}.tar.gz ./voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz ./voice/dct-nanobot.zip ./voice/install-voice.sh ./docs/INSTALL-WEBUI-WIZARD.zh-CN.md; do grep -Fq "  $f" "$OUT/SHA256SUMS" || exit 1; done'
check "nested package manifests cover packages" \
  'grep -Fq "  nanobot-offline-linux-x64-v${VERSION}.tar.gz" "$OUT/main/SHA256SUMS" && grep -Fq "  nanobot-offline-macos-arm64-v${VERSION}.tar.gz" "$OUT/main/SHA256SUMS" && grep -Fq "  nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz" "$OUT/voice/SHA256SUMS"'
check "delivery check mode verifies manifests" \
  'LC_ALL=C bash "$BUILDER" --check --out "$OUT" > "$T/check.out" 2>&1'
ROOT_COUNT="$(grep -c . "$OUT/SHA256SUMS")"
MAIN_COUNT="$(grep -c . "$OUT/main/SHA256SUMS")"
VOICE_COUNT="$(grep -c . "$OUT/voice/SHA256SUMS")"
check "check mode reports counts for every manifest in C locale" \
  'assert_counts "$T/check.out"'
check "check mode reports counts for every manifest in non-C locales" \
  'rc=0; for tool in sha256sum shasum; do for loc in LC_ALL=zh_CN.UTF-8 LANG=zh_CN.UTF-8 LC_ALL=de_DE.UTF-8; do run_stub_check "$tool" "$loc" "$OUT" "$T/check-$tool-locale.out" || rc=1; assert_counts "$T/check-$tool-locale.out" || rc=1; done; done; [ "$rc" = 0 ]'
check "check mode stays fail-closed under a localized stub after tampering" \
  'cp -R "$OUT" "$T/tampered" && printf x >> "$T/tampered/install-stack.sh" && ! run_stub_check sha256sum LC_ALL=zh_CN.UTF-8 "$T/tampered" "$T/tamper-locale.out" && grep -Fq "./install-stack.sh" "$T/tamper-locale.out" && grep -Fq "SHA256SUMS 校验失败" "$T/tamper-locale.out"'
check "in-place refresh keeps packages and updates scripts" \
  'touch "$T/marker"; bash "$BUILDER" --out "$OUT" > "$T/refresh.out" 2>&1 && cmp -s "$ART/main/nanobot-extras-v${VERSION}.tar.gz" "$OUT/main/nanobot-extras-v${VERSION}.tar.gz" && bash "$BUILDER" --check --out "$OUT" >/dev/null 2>&1'
check "delivery note mentions protocol, already_ready and three extension values" \
  'grep -Fq "install-stack-driver.sh" "$OUT/交付说明.md" && grep -Fq "already_ready" "$OUT/交付说明.md" && grep -Fq "三项扩展配置值" "$OUT/交付说明.md" && grep -Fq "start-installer-webui.sh" "$OUT/交付说明.md"'
check "delivery note documents macOS arm64 main package" \
  'grep -Fq "macOS arm64" "$OUT/交付说明.md" && grep -Fq "nanobot-offline-macos-arm64-v${VERSION}.tar.gz" "$OUT/交付说明.md"'
check "build rejects missing artifacts source" \
  '! bash "$BUILDER" --out "$T/missing" --artifacts "$T/no-such-artifacts" > "$T/missing.out" 2>&1'
check "check mode fails after tampering and prints the failure line" \
  'printf x >> "$OUT/install-stack.sh"; ! LC_ALL=C bash "$BUILDER" --check --out "$OUT" > "$T/tamper.out" 2>&1 && grep -Fq "./install-stack.sh" "$T/tamper.out" && grep -Fq "SHA256SUMS 校验失败" "$T/tamper.out"'

echo
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
