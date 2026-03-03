#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

TF_TAG=${TF_TAG:-v2.15.0}
TF_CUDA_VERSION=${TF_CUDA_VERSION:-12.2}
TF_CUDNN_VERSION=${TF_CUDNN_VERSION:-8}
OUTPUT_DIR=${OUTPUT_DIR:-"$ROOT_DIR/artifacts/$TF_TAG"}
CACHE_DIR=${CACHE_DIR:-"$ROOT_DIR/.cache"}
PI_BIN_DIR=${PI_BIN_DIR:-/opt/PixInsight/bin}
TARGET_DIR=${TARGET_DIR:-"$HOME/.PixInsight/tensorlib/lib12"}
LAUNCHER_PATH=${LAUNCHER_PATH:-"$ROOT_DIR/pixinsight-legacy-cuda12.sh"}

RUN_BUILD=${RUN_BUILD:-1}
RUN_DEPLOY=${RUN_DEPLOY:-1}
RUN_VERIFY=${RUN_VERIFY:-1}

LIBTF_TARBALL=${LIBTF_TARBALL:-"$OUTPUT_DIR/libtensorflow-gpu-$TF_TAG.tar.gz"}
RUNTIME_TARBALL=${RUNTIME_TARBALL:-"$OUTPUT_DIR/runtime-cuda${TF_CUDA_VERSION}-cudnn${TF_CUDNN_VERSION}-$TF_TAG.tar.gz"}
BUILD_METADATA=${BUILD_METADATA:-"$OUTPUT_DIR/build-metadata.txt"}
REPORT_PATH=${REPORT_PATH:-"$OUTPUT_DIR/repro-report.txt"}
LOG_DIR=${LOG_DIR:-"$OUTPUT_DIR/logs"}

usage() {
  cat <<USAGE
Usage: $(basename "$0") [--help]

Environment toggles:
  RUN_BUILD=1|0      Build artifacts in Docker (default: 1)
  RUN_DEPLOY=1|0     Deploy to PixInsight tensorlib path (default: 1)
  RUN_VERIFY=1|0     Run linkage + cuDNN smoke tests (default: 1)

Common overrides:
  OUTPUT_DIR=<path>
  CACHE_DIR=<path>
  PI_BIN_DIR=<path>
  TARGET_DIR=<path>
  LAUNCHER_PATH=<path>

Examples:
  $(basename "$0")
  RUN_BUILD=0 $(basename "$0")
  RUN_DEPLOY=0 RUN_VERIFY=0 $(basename "$0")
USAGE
}

if [[ "${1:-}" == "--help" ]] || [[ "${1:-}" == "-h" ]]; then
  usage
  exit 0
fi

require_cmd() {
  local name=$1
  if ! command -v "$name" >/dev/null 2>&1; then
    echo "missing required command: $name" >&2
    exit 1
  fi
}

require_cmd bash
require_cmd tar
require_cmd gzip
require_cmd rg
require_cmd sha256sum
require_cmd python3

mkdir -p "$OUTPUT_DIR" "$LOG_DIR"

step() {
  local name=$1
  echo "[step] $name"
}

run_logged() {
  local log_name=$1
  shift
  local log_file="$LOG_DIR/$log_name"
  echo "[info] log: $log_file"
  "$@" 2>&1 | tee "$log_file"
}

if [[ "$RUN_BUILD" == "1" ]]; then
  require_cmd docker
  step "build artifacts"
  run_logged build.log env \
    OUTPUT_DIR="$OUTPUT_DIR" \
    CACHE_DIR="$CACHE_DIR" \
    "$SCRIPT_DIR/build_tf215_gpu.sh"
fi

step "verify artifact files exist"
test -f "$LIBTF_TARBALL"
test -f "$RUNTIME_TARBALL"
test -f "$BUILD_METADATA"

step "verify artifact gzip integrity"
gzip -t "$LIBTF_TARBALL"
gzip -t "$RUNTIME_TARBALL"

step "verify runtime tar includes required CUDA/cuDNN bits"
runtime_list=$(mktemp)
trap 'rm -f "$runtime_list"' EXIT
tar -tzf "$RUNTIME_TARBALL" > "$runtime_list"
rg -q '^./lib/libcudnn_ops_infer\.so(\.|$)' "$runtime_list"
rg -q '^./lib/libcudnn_cnn_infer\.so(\.|$)' "$runtime_list"
rg -q '^./nvvm/libdevice/libdevice\.10\.bc$' "$runtime_list"
rm -f "$runtime_list"
trap - EXIT

if [[ "$RUN_DEPLOY" == "1" ]]; then
  step "deploy tensorlib"
  run_logged deploy.log env \
    ARTIFACT_DIR="$OUTPUT_DIR" \
    PI_BIN_DIR="$PI_BIN_DIR" \
    TARGET_DIR="$TARGET_DIR" \
    LAUNCHER_PATH="$LAUNCHER_PATH" \
    "$SCRIPT_DIR/deploy_pixinsight_lib12.sh"
fi

if [[ "$RUN_VERIFY" == "1" ]]; then
  step "check PixInsight module linkage"
  run_logged verify-linking.log env \
    PI_BIN_DIR="$PI_BIN_DIR" \
    PI_TENSORLIB_DIR="$TARGET_DIR" \
    "$SCRIPT_DIR/check_module_linking.sh"

  step "smoke test cuDNN handle create/destroy"
  export LD_LIBRARY_PATH="$TARGET_DIR:$PI_BIN_DIR/lib:$PI_BIN_DIR"
  run_logged verify-cudnn.log python3 - <<'PY'
import ctypes

cudnn = ctypes.CDLL("libcudnn.so.8")
handle = ctypes.c_void_p()
cudnn.cudnnCreate.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
cudnn.cudnnCreate.restype = ctypes.c_int
status = cudnn.cudnnCreate(ctypes.byref(handle))
print(f"cudnnCreate status={status} handle={hex(handle.value) if handle.value else None}")
if status != 0:
    raise SystemExit(status)

cudnn.cudnnDestroy.argtypes = [ctypes.c_void_p]
cudnn.cudnnDestroy.restype = ctypes.c_int
destroy_status = cudnn.cudnnDestroy(handle)
print(f"cudnnDestroy status={destroy_status}")
if destroy_status != 0:
    raise SystemExit(destroy_status)
PY
fi

step "write repro report: $REPORT_PATH"
{
  echo "REPRO_DATE=$(date -Iseconds)"
  echo "ROOT_DIR=$ROOT_DIR"
  echo "TF_CUDA_VERSION=$TF_CUDA_VERSION"
  echo "TF_CUDNN_VERSION=$TF_CUDNN_VERSION"
  echo "OUTPUT_DIR=$OUTPUT_DIR"
  echo "CACHE_DIR=$CACHE_DIR"
  echo "PI_BIN_DIR=$PI_BIN_DIR"
  echo "TARGET_DIR=$TARGET_DIR"
  echo "LAUNCHER_PATH=$LAUNCHER_PATH"
  echo "RUN_BUILD=$RUN_BUILD"
  echo "RUN_DEPLOY=$RUN_DEPLOY"
  echo "RUN_VERIFY=$RUN_VERIFY"
  echo
  echo "[tool-versions]"
  bash --version | head -n 1
  python3 --version
  docker --version 2>/dev/null || true
  echo
  echo "[build-metadata]"
  cat "$BUILD_METADATA"
  echo
  echo "[artifacts-sha256]"
  sha256sum "$LIBTF_TARBALL"
  sha256sum "$RUNTIME_TARBALL"
  echo
  echo "[gpu]"
  nvidia-smi -L || true
  echo
  echo "[logs]"
  find "$LOG_DIR" -maxdepth 1 -type f -printf '%f\n' | sort
  echo
  echo "[launcher-test-command]"
  echo "$LAUNCHER_PATH"
} > "$REPORT_PATH"

echo "[done] reproducible pipeline completed"
echo "[done] report: $REPORT_PATH"
echo "[done] logs: $LOG_DIR"
echo "[next] start PixInsight with: $LAUNCHER_PATH"
