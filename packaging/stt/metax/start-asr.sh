#!/bin/bash
# One-click manager for the Metax GPU ASR service (Qwen3-ASR on vLLM).
#
# The vendor image ships vLLM + the Metax torch stack but not the audio decode
# deps; they are installed from a local wheelhouse at container start so the
# service stays offline. Only the KMD is required on the host.
#
# Usage: start-asr.sh [start|stop|restart|status|logs]
#
# Environment overrides:
#   ASR_NAME       container name              (default qwen3-asr)
#   ASR_IMAGE      vendor vLLM image           (default below)
#   ASR_MODEL_DIR  local model directory       (default /data/models/Qwen3-ASR-0.6B)
#   ASR_GPU        visible GPU index           (default 1)
#   ASR_PORT       host port (loopback only)   (default 9100)
#   ASR_GPU_MEM    vLLM gpu-memory-utilization (default 0.14)
#   ASR_MAX_LEN    vLLM max-model-len          (default 8192)
#   ASR_WHEELHOUSE wheelhouse directory        (default <script dir>/wheelhouse)
#   ASR_WAIT       seconds to wait for health  (default 600)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NAME="${ASR_NAME:-qwen3-asr}"
IMAGE="${ASR_IMAGE:-cr.metax-tech.com/public-ai-release/maca/vllm-metax:0.25.0-maca.ai3.8.2.108-torch2.10-py312-kylinv11-amd64}"
MODEL_DIR="${ASR_MODEL_DIR:-/data/models/Qwen3-ASR-0.6B}"
GPU="${ASR_GPU:-1}"
PORT="${ASR_PORT:-9100}"
GPU_MEM="${ASR_GPU_MEM:-0.14}"
MAX_LEN="${ASR_MAX_LEN:-8192}"
WHEELHOUSE="${ASR_WHEELHOUSE:-$HERE/wheelhouse}"
WAIT_S="${ASR_WAIT:-600}"
SERVED_NAME="Qwen3-ASR-0.6B"
INNER_PORT=9100

info() { echo "==> $*"; }
die() { echo "start-asr: $*" >&2; exit 1; }

check_prereqs() {
  command -v docker >/dev/null 2>&1 || die "docker not found"
  command -v mx-smi >/dev/null 2>&1 || die "mx-smi not found: this must run on a Metax host"
  docker image inspect "$IMAGE" >/dev/null 2>&1 || die "image not found: $IMAGE (pull it first)"
  [ -f "$MODEL_DIR/config.json" ] || die "model incomplete: missing $MODEL_DIR/config.json"
  shopt -s nullglob
  local weights=("$MODEL_DIR"/*.safetensors)
  shopt -u nullglob
  [ "${#weights[@]}" -gt 0 ] || die "model incomplete: no top-level *.safetensors in $MODEL_DIR"
}

ensure_wheelhouse() {
  mkdir -p "$WHEELHOUSE"
  local missing=0 p
  for p in soundfile av; do
    shopt -s nullglob
    local found=("$WHEELHOUSE"/${p}-*.whl)
    shopt -u nullglob
    [ "${#found[@]}" -gt 0 ] || missing=1
  done
  if [ "$missing" = "1" ]; then
    info "wheelhouse missing soundfile/av, downloading via the vendor image (needs network once)"
    # Override the image's pip index (aliyun mirror is trusted only for
    # [install] and has been timing out on large wheels).
    docker run --rm -v "$WHEELHOUSE:/wheelhouse" "$IMAGE" bash -lc \
      "pip download -q -d /wheelhouse --only-binary=:all: --timeout 120 --retries 5 -i https://pypi.org/simple soundfile av"
  fi
}

wait_health() {
  info "waiting for /health (up to ${WAIT_S}s; first start compiles, about 5 min)"
  local i
  for ((i = 0; i < WAIT_S / 5; i++)); do
    if [ "$(curl -s -m 2 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/health")" = "200" ]; then
      info "ASR ready: http://127.0.0.1:${PORT}/v1/audio/transcriptions (model ${SERVED_NAME})"
      return 0
    fi
    if ! docker ps --filter "name=^${NAME}$" --format '{{.Status}}' | grep -q Up; then
      docker logs --tail 40 "$NAME" 2>&1 | tail -40
      die "container exited during startup"
    fi
    sleep 5
  done
  docker logs --tail 40 "$NAME" 2>&1 | tail -40
  die "timed out waiting for /health after ${WAIT_S}s"
}

cmd_start() {
  check_prereqs
  ensure_wheelhouse
  if docker ps --filter "name=^${NAME}$" --format '{{.Names}}' | grep -q "$NAME"; then
    info "$NAME already running (use restart to recreate)"
    return 0
  fi
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  info "starting $NAME on GPU${GPU}, port ${PORT} (loopback only)"
  docker run -d --name "$NAME" \
    --restart unless-stopped \
    --device /dev/mxcd --device /dev/dri \
    --shm-size 4g \
    -e MACA_VISIBLE_DEVICES="$GPU" -e CUDA_VISIBLE_DEVICES="$GPU" \
    -e MACA_MPS_MODE=1 \
    -e HF_HUB_OFFLINE=1 -e TRANSFORMERS_OFFLINE=1 -e TZ=Asia/Shanghai \
    -v "$MODEL_DIR:/models/model:ro" \
    -v "$WHEELHOUSE:/wheelhouse:ro" \
    -p "127.0.0.1:${PORT}:${INNER_PORT}" \
    "$IMAGE" \
    bash -lc "pip install -q --no-index --find-links /wheelhouse soundfile av \
      && exec /opt/conda/bin/vllm serve /models/model \
           --served-model-name ${SERVED_NAME} \
           --gpu-memory-utilization ${GPU_MEM} \
           --max-model-len ${MAX_LEN} \
           --host 0.0.0.0 --port ${INNER_PORT}" >/dev/null
  wait_health
}

cmd_stop() {
  docker rm -f "$NAME" >/dev/null 2>&1 && info "$NAME removed" || info "$NAME not present"
}

cmd_status() {
  docker ps -a --filter "name=^${NAME}$" --format 'container: {{.Names}}  {{.Status}}  image {{.Image}}' || true
  local code
  code="$(curl -s -m 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/health" || true)"
  echo "health: HTTP ${code:-000}  (http://127.0.0.1:${PORT}/health)"
  if command -v mx-smi >/dev/null 2>&1; then
    mx-smi --show-memory | grep -E "GPU#|vis_vram usage" | sed 's/^ */  /'
    mx-smi --show-process | tail -8 | sed 's/^ */  /'
  fi
}

case "${1:-start}" in
  start) cmd_start ;;
  stop) cmd_stop ;;
  restart) cmd_stop; cmd_start ;;
  status) cmd_status ;;
  logs) docker logs -f --tail 100 "$NAME" ;;
  *) die "usage: $0 [start|stop|restart|status|logs]" ;;
esac
