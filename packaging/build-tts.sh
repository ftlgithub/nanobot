#!/bin/bash
# One-click TTS offline bundle builder.
# Usage: packaging/build-tts.sh [macos|linux|metax]
# Network IS required here (model + wheels already cached locally preferred).
# The produced tarballs install with zero network.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PLATFORM="${1:-macos}"
VERSION="$(grep -E '^version' pyproject.toml | head -1 | cut -d'"' -f2)"
PYTHON_BUILD_RELEASE="20260901"
PYTHON_BUILD_BASE_LINUX="cpython-3.11.16+${PYTHON_BUILD_RELEASE}-x86_64-unknown-linux-gnu-install_only"
PYTHON_BUILD_BASE_METAX="cpython-3.12.14+${PYTHON_BUILD_RELEASE}-x86_64-unknown-linux-gnu-install_only"
METAX_IMAGE="${NANOBOT_METAX_IMAGE:-cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64}"
SOURCE_COMMIT="${NANOBOT_SOURCE_COMMIT:-$(git rev-parse HEAD 2>/dev/null || echo unknown)}"

# macOS tarballs must not carry AppleDouble files.
export COPYFILE_DISABLE=1

die() { echo "build-tts: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing: $1"; }

check_model_dir() {
  local model_src="$1"
  [ -f "$model_src/config.json" ] || die "model incomplete: missing $model_src/config.json"
  shopt -s nullglob
  local weights=("$model_src"/*.safetensors)
  shopt -u nullglob
  [ "${#weights[@]}" -gt 0 ] || die "model incomplete: no top-level *.safetensors in $model_src"
}

copy_service_files() {
  local dest="$1"
  mkdir -p "$dest"
  for f in main.py llm_bridge.py mlx_guard.py text_chunk.py tts_budget.py warmup.py requirements.txt; do
    [ -f "$TTS_SRC/$f" ] || die "missing service file: $TTS_SRC/$f"
    cp "$TTS_SRC/$f" "$dest/"
  done
}

pack_stage() {
  local dir="$1" name="$2"
  find "$dir/$name" -name '.DS_Store' -delete
  (cd "$dir" && tar -czf "$name.tar.gz" "$name" && shasum -a 256 "$name.tar.gz" | tee SHA256SUMS)
  du -sh "$dir/$name.tar.gz"
}

TTS_SRC="${NANOBOT_TTS_SRC:-$HOME/.nanobot/workspace/chrome-extension/tts-server}"
MODEL_SRC="${NANOBOT_TTS_MODEL:-$HOME/.cache/huggingface/hub/models--mlx-community--Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit}"

build_linux() {
  local dir="packaging/build/tts/linux-x64"
  local name="nanobot-tts-linux-x64-v${VERSION}"
  local stage="$dir/$name"
  local lock="packaging/tts/requirements-linux-x64.txt"
  local model_src="${NANOBOT_TTS_MODEL_LINUX:-/tmp/tts-ms-model/Qwen3-TTS-12Hz-1.7B-CustomVoice}"
  # pip evaluates env markers (e.g. gradio's audioop-lts, py>=3.13 only) against
  # the *running* interpreter, ignoring --python-version, so wheel downloads must
  # run under Python <3.13. Override with NANOBOT_DL_PYTHON when needed.
  local dl_python="${NANOBOT_DL_PYTHON:-}"
  if [ -z "$dl_python" ]; then
    for c in python3.11 python3.12 python3; do
      if command -v "$c" >/dev/null 2>&1; then dl_python="$c"; break; fi
    done
  fi
  [ -n "$dl_python" ] || die "no python available for wheel download"

  [ -f "$TTS_SRC/main.py" ] || die "TTS service not found: $TTS_SRC/main.py"
  [ -f "$lock" ] || die "missing lock: $lock"
  check_model_dir "$model_src"

  echo "==> staging $name"
  rm -rf "$stage"
  mkdir -p "$stage"

  echo "==> standalone Python 3.11 (linux x86_64)"
  if [ ! -f "$dir/${PYTHON_BUILD_BASE_LINUX}.tar.gz" ]; then
    need gh
    (cd "$dir" && gh release download "$PYTHON_BUILD_RELEASE" \
      --repo astral-sh/python-build-standalone \
      --pattern "${PYTHON_BUILD_BASE_LINUX}.tar.gz")
  fi
  mkdir -p "$stage/python"
  tar -xzf "$dir/${PYTHON_BUILD_BASE_LINUX}.tar.gz" -C "$stage/python"
  if [ -d "$stage/python/python" ]; then
    mv "$stage/python/python/"* "$stage/python/"
    rmdir "$stage/python/python"
  fi

  echo "==> installing locked wheels (torch CUDA needs glibc>=2.28)"
  mkdir -p "$dir/wheelhouse"
  # lock is the full linux closure (optional extras like ggml excluded at compile
  # time); --no-deps stops pip re-resolving metadata that would demand them back.
  "$stage/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
    --break-system-packages --no-deps \
    --find-links "$dir/wheelhouse" \
    -r "$lock" \
    || {
      echo "==> wheelhouse missing, downloading (needs network once)"
      # lock is the full linux closure; --no-deps skips re-resolution so host
      # markers (e.g. Darwin-only deps) can't poison the download.
      "$dl_python" -m pip download -r "$lock" \
        -d "$dir/wheelhouse" \
        --python-version 3.11 --abi cp311 --only-binary=:all: --no-deps \
        --platform manylinux_2_28_x86_64 \
        --platform manylinux_2_27_x86_64 \
        --platform manylinux_2_26_x86_64 \
        --platform manylinux_2_25_x86_64 \
        --platform manylinux_2_24_x86_64 \
        --platform manylinux_2_23_x86_64 \
        --platform manylinux_2_22_x86_64 \
        --platform manylinux_2_21_x86_64 \
        --platform manylinux_2_20_x86_64 \
        --platform manylinux_2_19_x86_64 \
        --platform manylinux_2_18_x86_64 \
        --platform manylinux_2_17_x86_64 \
        --platform manylinux2014_x86_64 \
        --platform manylinux1_x86_64 \
        --platform any -q
      "$stage/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
        --break-system-packages --no-deps \
        --find-links "$dir/wheelhouse" \
        -r "$lock"
    }

  echo "==> copying service source (no __pycache__)"
  copy_service_files "$stage/service"

  echo "==> copying original Linux model weights"
  mkdir -p "$stage/models"
  cp -r "$model_src" "$stage/models/Qwen3-TTS-12Hz-1.7B-CustomVoice"

  echo "==> PM2 config + install doc + provenance"
  cp packaging/tts/ecosystem.tts.config.js "$stage/"
  cp packaging/tts/INSTALL.linux.md "$stage/安装说明.md"
  {
    echo "package: $name"
    echo "version: $VERSION"
    echo "source_commit: ${SOURCE_COMMIT}"
    echo "service_src: $TTS_SRC"
    echo "model: Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice (about 3.5GB bf16)"
    echo "backend: faster-qwen3-tts (torch/CUDA-capable; CPU fallback depends on target)"
    echo "glibc_floor: 2.28 (torch 2.14 manylinux wheels)"
    echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "platform: linux-x64"
  } > "$stage/BUILD-INFO.txt"

  echo "==> packing"
  pack_stage "$dir" "$name"
  echo "done."
}

# Metax/MACA build: run on a Metax host (needs docker + mx-smi). torch and
# torchaudio come from the vendor image; MACA user space is bundled (the target
# host ships only the KMD), static libs are dropped to save ~2 GB.
build_metax() {
  need docker
  local dir="packaging/build/tts/linux-x64-metax"
  local name="nanobot-tts-linux-x64-metax-v${VERSION}"
  local stage="$dir/$name"
  local lock="packaging/tts/requirements-linux-x64-metax.txt"
  local model_src="${NANOBOT_TTS_MODEL_METAX:-/data/models/Qwen3-TTS-12Hz-1.7B-CustomVoice}"
  local image="$METAX_IMAGE"
  local dl_python="${NANOBOT_DL_PYTHON:-}"
  local pkg_src="$stage/python/lib/python3.12/site-packages"

  if [ -z "$dl_python" ]; then
    for c in python3.13 python3.12 python3.11 python3; do
      if command -v "$c" >/dev/null 2>&1; then dl_python="$c"; break; fi
    done
  fi
  [ -n "$dl_python" ] || die "no python available for wheel download"
  command -v mx-smi >/dev/null 2>&1 || die "mx-smi not found: run this on a Metax host"
  docker image inspect "$image" >/dev/null 2>&1 || die "docker image not found: $image (pull it first)"
  [ -f "$TTS_SRC/main.py" ] || die "TTS service not found: $TTS_SRC/main.py"
  [ -f "$lock" ] || die "missing lock: $lock"
  check_model_dir "$model_src"
  if [ "${ALLOW_DIRTY:-}" != "1" ] && [ -n "$(git status --porcelain 2>/dev/null | grep -vE 'docx|\.omo' || true)" ]; then
    die "working tree is dirty: commit first (or set ALLOW_DIRTY=1 for test builds)"
  fi

  echo "==> staging $name"
  rm -rf "$stage"
  mkdir -p "$stage"

  echo "==> standalone Python 3.12 (linux x86_64)"
  if [ ! -f "$dir/${PYTHON_BUILD_BASE_METAX}.tar.gz" ]; then
    need gh
    (cd "$dir" && gh release download "$PYTHON_BUILD_RELEASE" \
      --repo astral-sh/python-build-standalone \
      --pattern "${PYTHON_BUILD_BASE_METAX}.tar.gz")
  fi
  mkdir -p "$stage/python"
  tar -xzf "$dir/${PYTHON_BUILD_BASE_METAX}.tar.gz" -C "$stage/python"
  if [ -d "$stage/python/python" ]; then
    mv "$stage/python/python/"* "$stage/python/"
    rmdir "$stage/python/python"
  fi

  echo "==> extracting torch stack from image"
  mkdir -p "$pkg_src"
  docker run --rm "$image" bash -lc \
    "cd /opt/conda/lib/python3.12/site-packages && shopt -s nullglob && \
     tar -cf - torch torchaudio torchgen torio torch-*.dist-info torchaudio-*.dist-info torchgen-*.dist-info torio-*.dist-info" \
    | tar -C "$pkg_src" -xf -

  echo "==> extracting MACA user space (static libs excluded)"
  local maca_name
  maca_name="$(docker run --rm "$image" bash -lc 'basename "$(readlink -f /opt/maca)"')"
  [ -n "$maca_name" ] || die "cannot resolve /opt/maca inside image"
  docker run --rm "$image" bash -lc \
    "cd /opt && set -- '$maca_name/lib' '$maca_name/etc'; [ -d '$maca_name/lib64' ] && set -- \"\$@\" '$maca_name/lib64'; \
     tar --exclude='*.a' --exclude='*.cmake' -cf - \"\$@\"" > "$dir/maca.tar"
  mkdir -p "$dir/maca-unpack"
  rm -rf "$dir/maca-unpack"/*
  tar -xf "$dir/maca.tar" -C "$dir/maca-unpack"
  mkdir -p "$stage/maca/mxgpu_lib"
  for sub in lib etc lib64; do
    [ -d "$dir/maca-unpack/$maca_name/$sub" ] && mv "$dir/maca-unpack/$maca_name/$sub" "$stage/maca/$sub"
  done
  rm -rf "$dir/maca-unpack" "$dir/maca.tar"
  # libmxomp.so (needed by torchaudio) and friends live in mxgpu_llvm/lib;
  # skip the compiler binaries/headers there.
  docker run --rm "$image" bash -lc \
    "cd /opt/$maca_name/mxgpu_llvm/lib && tar -cf - *.so*" \
    | tar -C "$stage/maca/mxgpu_lib" -xf -

  echo "==> installing locked wheels (transformers 5.15.1; torch from image)"
  mkdir -p "$dir/wheelhouse"
  "$stage/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
    --break-system-packages --no-deps \
    --find-links "$dir/wheelhouse" \
    -r "$lock" \
    || {
      echo "==> wheelhouse missing, downloading (needs network once)"
      "$dl_python" -m pip download -r "$lock" \
        -d "$dir/wheelhouse" \
        --python-version 3.12 --abi cp312 --only-binary=:all: --no-deps \
        --platform manylinux_2_28_x86_64 \
        --platform manylinux_2_27_x86_64 \
        --platform manylinux_2_26_x86_64 \
        --platform manylinux_2_25_x86_64 \
        --platform manylinux_2_24_x86_64 \
        --platform manylinux_2_23_x86_64 \
        --platform manylinux_2_22_x86_64 \
        --platform manylinux_2_21_x86_64 \
        --platform manylinux_2_20_x86_64 \
        --platform manylinux_2_19_x86_64 \
        --platform manylinux_2_18_x86_64 \
        --platform manylinux_2_17_x86_64 \
        --platform manylinux2014_x86_64 \
        --platform manylinux1_x86_64 \
        --platform any -q
      "$stage/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
        --break-system-packages --no-deps \
        --find-links "$dir/wheelhouse" \
        -r "$lock"
    }

  echo "==> copying service source (no __pycache__)"
  copy_service_files "$stage/service"
  cp packaging/tts/sitecustomize.metax.py "$stage/service/sitecustomize.py"

  echo "==> copying original Linux model weights"
  mkdir -p "$stage/models"
  cp -R "$model_src" "$stage/models/Qwen3-TTS-12Hz-1.7B-CustomVoice"

  echo "==> PM2 config + install doc + provenance"
  cp packaging/tts/ecosystem.tts.metax.config.js "$stage/ecosystem.tts.config.js"
  cp packaging/tts/INSTALL.metax.md "$stage/安装说明.md"
  {
    echo "package: $name"
    echo "version: $VERSION"
    echo "source_commit: ${SOURCE_COMMIT}"
    echo "service_src: $TTS_SRC"
    echo "platform: linux-x64-metax"
    echo "python: 3.12.14 (python-build-standalone ${PYTHON_BUILD_RELEASE})"
    echo "torch: extracted from image (2.10.0+metax3.8.2.2, torchaudio 2.4.1+metax)"
    echo "maca_userspace: $maca_name (extracted from image; static libs and cmake removed)"
    echo "requires_kmd: 3.8.1"
    echo "image: $image"
    echo "transformers: 5.15.1 (+ service/sitecustomize.py dynamic cache shim)"
    echo "model: Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice (about 4.2GB bf16)"
    echo "glibc_floor: 2.28"
    echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$stage/BUILD-INFO.txt"

  echo "==> pruning pycache and torch headers"
  find "$stage" -name '__pycache__' -type d -prune -exec rm -rf {} +
  find "$stage" -name '*.pyc' -delete
  rm -rf "$pkg_src/torch/include"

  echo "==> packing"
  pack_stage "$dir" "$name"
  echo "done."
}

case "$PLATFORM" in
  linux)
    build_linux
    exit 0
    ;;
  metax)
    build_metax
    exit 0
    ;;
  macos)
    ;;
  *)
    die "usage: packaging/build-tts.sh [macos|linux|metax]"
    ;;
esac


# Reproducible provenance: refuse a dirty tree unless explicitly allowed.
if [ "${ALLOW_DIRTY:-}" != "1" ] && [ -n "$(git status --porcelain 2>/dev/null | grep -vE 'docx|\.omo' || true)" ]; then
  echo "build-tts: working tree is dirty: commit first (or set ALLOW_DIRTY=1 for test builds)" >&2
  exit 1
fi

[ -f "$TTS_SRC/main.py" ] || die "TTS service not found: $TTS_SRC/main.py"
[ -d "$MODEL_SRC/blobs" ] || die "MLX model not found: $MODEL_SRC"
[ -f "packaging/tts/requirements-macos-arm64.txt" ] || die "missing lock: packaging/tts/requirements-macos-arm64.txt"

OUT="packaging/build/tts/macos-arm64"
NAME="nanobot-tts-macos-arm64-v${VERSION}"
STAGE="$OUT/$NAME"

echo "==> staging $NAME"
rm -rf "$STAGE"
mkdir -p "$STAGE"

echo "==> standalone Python (uv-managed 3.11)"
PYBASE="$HOME/.local/share/uv/python/cpython-3.11-macos-aarch64-none"
[ -x "$PYBASE/bin/python" ] || die "uv Python 3.11 not found: $PYBASE"
cp -r "$PYBASE" "$STAGE/python"

echo "==> installing locked wheels (offline-capable set)"
"$STAGE/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
  --break-system-packages \
  --find-links packaging/build/tts/macos-arm64/wheelhouse \
  -r packaging/tts/requirements-macos-arm64.txt \
  || {
    echo "==> wheelhouse missing, downloading (needs network once)"
    mkdir -p packaging/build/tts/macos-arm64/wheelhouse
    python3 -m pip download -r packaging/tts/requirements-macos-arm64.txt \
      -d packaging/build/tts/macos-arm64/wheelhouse \
      --python-version 311 --abi cp311 --only-binary=:all: -q
    "$STAGE/python/bin/python" -m pip install --quiet --no-index --no-build-isolation \
      --break-system-packages \
      --find-links packaging/build/tts/macos-arm64/wheelhouse \
      -r packaging/tts/requirements-macos-arm64.txt
  }

echo "==> copying service source (no __pycache__)"
copy_service_files "$STAGE/service"

echo "==> copying MLX model into the HF hub cache layout"
# HF_HOME points at models/, and huggingface_hub resolves caches from <HF_HOME>/hub/
# -- a flat models/models--* layout makes the service try to download instead.
# cp -R (not -r) keeps the snapshots' relative symlinks into blobs/, which is what
# stops the 2.5GB model turning into a 5GB bundle.
mkdir -p "$STAGE/models/hub"
cp -R "$MODEL_SRC" "$STAGE/models/hub/models--mlx-community--Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit"

echo "==> PM2 config + install doc + provenance"
cp packaging/tts/ecosystem.tts.config.js "$STAGE/"
cp packaging/tts/INSTALL.md "$STAGE/安装说明.md"
{
  echo "package: $NAME"
  echo "version: $VERSION"
  echo "source_commit: ${SOURCE_COMMIT}"
  echo "service_src: $TTS_SRC"
  echo "model: mlx-community/Qwen3-TTS-12Hz-1.7B-CustomVoice-6bit (2.5GB)"
  echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "platform: macos-arm64 (MLX)"
} > "$STAGE/BUILD-INFO.txt"

echo "==> packing"
pack_stage "$OUT" "$NAME"
echo "done."
