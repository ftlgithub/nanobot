#!/bin/bash
# Assemble the Metax GPU ASR delivery bundle (script + wheelhouse + docs).
#
# The bundle carries no model weights and no container image: the target host
# needs the vendor vLLM image and the Qwen3-ASR model directory. Requiring the
# image here lets the wheelhouse be downloaded with the image's own Python.
#
# Usage: packaging/build-asr.sh
# Runs on any host with docker and the vendor image (the Metax host itself is
# the usual choice). Output: packaging/build/stt/metax/nanobot-asr-linux-x64-metax-<ver>.tar.gz
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(grep -E '^version' pyproject.toml | head -1 | cut -d'"' -f2)"
IMAGE="${NANOBOT_METAX_IMAGE:-cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64}"
OUT="packaging/build/stt/metax"
NAME="nanobot-asr-linux-x64-metax-v${VERSION}"
STAGE="$OUT/$NAME"
SRC="packaging/stt/metax"

die() { echo "build-asr: $*" >&2; exit 1; }
command -v docker >/dev/null 2>&1 || die "missing: docker"
docker image inspect "$IMAGE" >/dev/null 2>&1 || die "docker image not found: $IMAGE"

[ -f "$SRC/start-asr.sh" ] || die "missing $SRC/start-asr.sh"
[ -f "$SRC/INSTALL.asr.md" ] || die "missing $SRC/INSTALL.asr.md"

echo "==> staging $NAME"
rm -rf "$STAGE"
mkdir -p "$STAGE/wheelhouse"

echo "==> downloading audio decode wheels via the vendor image"
# Override the image's pip index: its aliyun mirror is trusted only for
# [install] and has been timing out on large wheels.
docker run --rm -v "$ROOT/$STAGE/wheelhouse:/w" "$IMAGE" bash -lc \
  "pip download -q -d /w --only-binary=:all: --timeout 120 --retries 5 -i https://pypi.org/simple soundfile av"
ls "$STAGE/wheelhouse" >/dev/null

echo "==> copying script and docs"
cp "$SRC/start-asr.sh" "$STAGE/"
cp "$SRC/INSTALL.asr.md" "$STAGE/INSTALL.md"
chmod +x "$STAGE/start-asr.sh"
{
  echo "package: $NAME"
  echo "version: $VERSION"
  echo "source_commit: ${NANOBOT_SOURCE_COMMIT:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}"
  echo "platform: linux-x64-metax"
  echo "image: $IMAGE"
  echo "model: Qwen/Qwen3-ASR-0.6B (not bundled)"
  echo "wheelhouse: soundfile, av (pip download, cp312 manylinux)"
  echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$STAGE/BUILD-INFO.txt"

echo "==> packing"
find "$STAGE" -name '.DS_Store' -delete
(cd "$OUT" && tar -czf "$NAME.tar.gz" "$NAME" && shasum -a 256 "$NAME.tar.gz" | tee SHA256SUMS)
du -sh "$OUT/$NAME.tar.gz"
echo "done."
