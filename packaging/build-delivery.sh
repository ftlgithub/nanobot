#!/bin/bash
# Assemble the flat voice delivery directory from repo sources plus existing package artifacts.
# Keeps main/ and voice/ packages, refreshes scripts/WebUI/docs and recomputes SHA256SUMS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INVOKE_DIR="$PWD"
VERSION="$(grep -E '^version' "$ROOT/pyproject.toml" | head -1 | cut -d'"' -f2)"
DELIVERY_NAME="nanobot-delivery-v${VERSION}"
OUT="$ROOT/packaging/build/$DELIVERY_NAME"
ARTIFACTS=""
ARTIFACTS_EXPLICIT=0
CHECK=0

usage() {
  cat <<'EOF'
用法: packaging/build-delivery.sh [--out DIR] [--artifacts DIR] [--check]

把当前仓库的安装脚本、WebUI 安装向导与文档重新装进扁平语音交付目录，
保留 main/ 与 voice/ 下的安装包产物并重算各级 SHA256SUMS。

选项:
  --out DIR        交付目录（默认 packaging/build/nanobot-delivery-v0.4.2）
  --artifacts DIR  取 main/ 与 voice/ 包文件的既有交付目录（默认读取 --out 自身）
  --check          只校验交付目录完整性、必需文件与 SHA256SUMS，不写文件
  --help           打印本帮助
EOF
}

die() { printf 'build-delivery: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --out)
      [ $# -ge 2 ] || die "--out 缺少目录"
      OUT="$2"
      shift 2
      ;;
    --out=*) OUT="${1#--out=}"; shift ;;
    --artifacts)
      [ $# -ge 2 ] || die "--artifacts 缺少目录"
      ARTIFACTS="$2"
      ARTIFACTS_EXPLICIT=1
      shift 2
      ;;
    --artifacts=*) ARTIFACTS="${1#--artifacts=}"; ARTIFACTS_EXPLICIT=1; shift ;;
    --check) CHECK=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; die "未知参数：$1" ;;
  esac
done

case "$OUT" in /*) ;; *) OUT="$INVOKE_DIR/$OUT" ;; esac
if [ -n "$ARTIFACTS" ]; then
  case "$ARTIFACTS" in /*) ;; *) ARTIFACTS="$INVOKE_DIR/$ARTIFACTS" ;; esac
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

verify_manifest() {
  local dir="$1" output
  if command -v sha256sum >/dev/null 2>&1; then
    output="$(cd "$dir" && LC_ALL=C sha256sum -c SHA256SUMS 2>&1)" || {
      printf '%s\n' "$output" >&2
      die "SHA256SUMS 校验失败：$dir"
    }
  else
    output="$(cd "$dir" && LC_ALL=C shasum -a 256 -c SHA256SUMS 2>&1)" || {
      printf '%s\n' "$output" >&2
      die "SHA256SUMS 校验失败：$dir"
    }
  fi
  printf '%s\n' "$output" | grep -c ': OK$' || true
}

copy_file() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if cp -c "$src" "$dst" 2>/dev/null; then return 0; fi
  if cp --reflink=auto "$src" "$dst" 2>/dev/null; then return 0; fi
  cp "$src" "$dst"
}

main_files=(
  "main/nanobot-offline-linux-x64-v${VERSION}.tar.gz"
  "main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz"
  "main/nanobot-extras-v${VERSION}.tar.gz"
  "voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz"
  "voice/nanobot-asr-linux-x64-metax-v${VERSION}.tar.gz"
  "voice/dct-nanobot.zip"
)

required_files=(
  "install-stack.sh"
  "uninstall-stack.sh"
  "install-stack-driver.sh"
  "install-stack-model-ui.sh"
  "install-stack-gateway-stop.sh"
  "install-stack-config.sh"
  "start-installer-webui.sh"
  "voice/install-voice.sh"
  "webui/start-installer-webui.sh"
  "webui/app/index.html"
  "webui/app/app.js"
  "webui/app/state.js"
  "webui/app/styles.css"
  "webui/server/__init__.py"
  "webui/server/__main__.py"
  "webui/server/auth.py"
  "webui/server/http.py"
  "webui/server/state.py"
  "webui/server/task.py"
  "webui/model_config.py"
  "main/测试交付说明.md"
  "voice/语音交付说明.md"
  "docs/INSTALL-WEBUI-WIZARD.zh-CN.md"
  "docs/INSTALL-WIZARD.zh-CN.md"
  "交付说明.md"
  "测试验收指南.zh-CN.md"
)

check_delivery() {
  local rel missing=0 count main_count voice_count
  [ -d "$OUT" ] || die "交付目录不存在：$OUT"
  for rel in "${required_files[@]}"; do
    [ -f "$OUT/$rel" ] || {
      printf 'build-delivery: 缺少必需文件：%s\n' "$rel" >&2
      missing=1
    }
  done
  for rel in "${main_files[@]}"; do
    [ -f "$OUT/$rel" ] || {
      printf 'build-delivery: 缺少包文件或说明：%s\n' "$rel" >&2
      missing=1
    }
  done
  [ "$missing" = 0 ] || exit 1
  for rel in "${required_files[@]}" "${main_files[@]}"; do
    grep -Fq "  ./$rel" "$OUT/SHA256SUMS" || die "SHA256SUMS 未覆盖 $rel"
  done
  count="$(verify_manifest "$OUT")"
  main_count="$(verify_manifest "$OUT/main")"
  voice_count="$(verify_manifest "$OUT/voice")"
  printf 'OK: %s 校验通过（%s 个文件按顶层 SHA256SUMS 校验；main/ %s 个，voice/ %s 个按各自 SHA256SUMS 校验）\n' "$OUT" "$count" "$main_count" "$voice_count"
}

if [ "$CHECK" = 1 ]; then
  check_delivery
  exit 0
fi

for src in \
  packaging/install-stack.sh \
  packaging/uninstall-stack.sh \
  packaging/install-stack-driver.sh \
  packaging/install-stack-model-ui.sh \
  packaging/install-stack-gateway-stop.sh \
  packaging/install-stack-config.sh \
  packaging/install-voice.sh \
  packaging/webui/start-installer-webui.sh \
  packaging/docs/交付说明.md \
  packaging/docs/测试验收指南.zh-CN.md \
  packaging/docs/测试交付说明.md \
  packaging/docs/语音交付说明.md; do
  [ -f "$ROOT/$src" ] || die "缺少源文件：$src"
done
[ -f "$ROOT/packaging/webui/server/__main__.py" ] || die "缺少 WebUI 服务端"
[ -f "$ROOT/packaging/webui/model_config.py" ] || die "缺少共享模型配置模块"
[ -f "$ROOT/packaging/webui/app/index.html" ] || die "缺少 WebUI 静态资源"

if [ -z "$ARTIFACTS" ]; then
  if [ -f "$OUT/main/nanobot-offline-linux-x64-v${VERSION}.tar.gz" ] \
    && [ -f "$OUT/voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz" ]; then
    ARTIFACTS="$OUT"
  elif [ -f "$ROOT/packaging/build/$DELIVERY_NAME/main/nanobot-offline-linux-x64-v${VERSION}.tar.gz" ]; then
    ARTIFACTS="$ROOT/packaging/build/$DELIVERY_NAME"
  fi
fi
if [ -z "$ARTIFACTS" ]; then
  cat >&2 <<EOF
build-delivery: 缺少安装包产物来源。
请把既有语音交付目录里的 main/ 与 voice/ 包文件作为 --artifacts DIR 传入，例如：
  $0 --artifacts /path/to/$DELIVERY_NAME
EOF
  exit 1
fi
[ -d "$ARTIFACTS" ] || die "产物来源目录不存在：$ARTIFACTS"

mkdir -p "$OUT/main" "$OUT/voice"
seed_real="$(cd "$ARTIFACTS" && pwd -P)"
out_real="$(cd "$OUT" && pwd -P)"
for rel in "${main_files[@]}"; do
  src="$ARTIFACTS/$rel"
  # The macOS arm64 main package is built separately by build.sh macos; prefer
  # its build output for default runs (or when the seed doesn't carry it yet).
  if [ "$rel" = "main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz" ]; then
    alt="$ROOT/packaging/build/macos-arm64/nanobot-offline-macos-arm64-v${VERSION}.tar.gz"
    if [ -f "$alt" ] && { [ "$ARTIFACTS_EXPLICIT" = 0 ] || [ ! -f "$src" ]; }; then
      src="$alt"
    fi
  fi
  dst="$OUT/$rel"
  [ -f "$src" ] || die "缺少包产物：$src"
  if [ "$(cd "$(dirname "$src")" && pwd -P)/$(basename "$src")" != "$out_real/$rel" ]; then
    copy_file "$src" "$dst"
  fi
done

rm -rf "$OUT/webui" "$OUT/docs"
mkdir -p "$OUT/webui/app" "$OUT/webui/server" "$OUT/docs"
cp "$ROOT/packaging/install-stack.sh" "$OUT/install-stack.sh"
cp "$ROOT/packaging/uninstall-stack.sh" "$OUT/uninstall-stack.sh"
cp "$ROOT/packaging/install-stack-driver.sh" "$OUT/install-stack-driver.sh"
cp "$ROOT/packaging/install-stack-model-ui.sh" "$OUT/install-stack-model-ui.sh"
cp "$ROOT/packaging/install-stack-gateway-stop.sh" "$OUT/install-stack-gateway-stop.sh"
cp "$ROOT/packaging/install-stack-config.sh" "$OUT/install-stack-config.sh"
cp "$ROOT/packaging/install-voice.sh" "$OUT/voice/install-voice.sh"
cp "$ROOT/packaging/webui/start-installer-webui.sh" "$OUT/start-installer-webui.sh"
cp "$ROOT/packaging/webui/start-installer-webui.sh" "$OUT/webui/start-installer-webui.sh"
cp -R "$ROOT/packaging/webui/app/." "$OUT/webui/app/"
cp "$ROOT/packaging/webui/model_config.py" "$OUT/webui/model_config.py"
for f in "$ROOT"/packaging/webui/server/*.py; do
  [ -f "$f" ] || continue
  cp "$f" "$OUT/webui/server/$(basename "$f")"
done
# Docs that stay in the repo as internal verification/rehearsal/vendor evidence
# are not packaged into the customer delivery.
internal_docs=" INSTALL-WEBUI-KYLIN-VERIFY.zh-CN.md REHEARSAL-FULL-REINSTALL.zh-CN.md VENDOR-METAX-HOST-HANG.md VENDOR-METAX-TTS-DEPLOY.md VLLM-OMNI-VERIFY.zh-CN.md "
for f in "$ROOT"/packaging/docs/*.md; do
  [ -f "$f" ] || continue
  base="$(basename "$f")"
  case "$internal_docs" in *" $base "*) continue ;; esac
  case "$base" in
    交付说明.md|测试验收指南.zh-CN.md) cp "$f" "$OUT/$base" ;;
    测试交付说明.md) cp "$f" "$OUT/main/测试交付说明.md" ;;
    语音交付说明.md) cp "$f" "$OUT/voice/语音交付说明.md" ;;
    *) cp "$f" "$OUT/docs/$base" ;;
  esac
done
chmod 755 "$OUT/install-stack.sh" "$OUT/uninstall-stack.sh" "$OUT/start-installer-webui.sh"
chmod 755 "$OUT/voice/install-voice.sh" "$OUT/webui/start-installer-webui.sh"
chmod 644 "$OUT/install-stack-driver.sh" "$OUT/install-stack-model-ui.sh" "$OUT/install-stack-gateway-stop.sh" "$OUT/install-stack-config.sh" "$OUT/webui/model_config.py"
find "$OUT" -name '.DS_Store' -delete 2>/dev/null || true
find "$OUT" -type d -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null || true

TMPD="$(mktemp -d "${TMPDIR:-/tmp}/build-delivery.XXXXXX")"
trap 'rm -rf "$TMPD"' EXIT

{
  printf '%s  %s\n' "$(sha256_file "$OUT/main/nanobot-offline-linux-x64-v${VERSION}.tar.gz")" "nanobot-offline-linux-x64-v${VERSION}.tar.gz"
  printf '%s  %s\n' "$(sha256_file "$OUT/main/nanobot-offline-macos-arm64-v${VERSION}.tar.gz")" "nanobot-offline-macos-arm64-v${VERSION}.tar.gz"
  printf '%s  %s\n' "$(sha256_file "$OUT/main/nanobot-extras-v${VERSION}.tar.gz")" "nanobot-extras-v${VERSION}.tar.gz"
} > "$TMPD/main.SHA256SUMS"
mv "$TMPD/main.SHA256SUMS" "$OUT/main/SHA256SUMS"

{
  printf '%s  %s\n' "$(sha256_file "$OUT/voice/nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz")" "nanobot-tts-linux-x64-metax-v${VERSION}.tar.gz"
  printf '%s  %s\n' "$(sha256_file "$OUT/voice/nanobot-asr-linux-x64-metax-v${VERSION}.tar.gz")" "nanobot-asr-linux-x64-metax-v${VERSION}.tar.gz"
  printf '%s  %s\n' "$(sha256_file "$OUT/voice/dct-nanobot.zip")" "dct-nanobot.zip"
} > "$TMPD/voice.SHA256SUMS"
mv "$TMPD/voice.SHA256SUMS" "$OUT/voice/SHA256SUMS"

(
  cd "$OUT"
  find . -type f ! -name SHA256SUMS ! -name '.DS_Store' -print | LC_ALL=C sort | while IFS= read -r rel; do
    printf '%s  %s\n' "$(sha256_file "$rel")" "$rel"
  done
) > "$TMPD/SHA256SUMS"
mv "$TMPD/SHA256SUMS" "$OUT/SHA256SUMS"

echo "已组装：$OUT"
echo "顶层文件：$(grep -c . "$OUT/SHA256SUMS") 个（见 $OUT/SHA256SUMS）"
