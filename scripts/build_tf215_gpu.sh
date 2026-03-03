#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

IMAGE_TAG=${IMAGE_TAG:-pixinsight-legacy-tf215-cuda12:local}
TF_REPO=${TF_REPO:-https://github.com/tensorflow/tensorflow.git}
TF_TAG=${TF_TAG:-v2.15.0}
TF_CUDA_VERSION=${TF_CUDA_VERSION:-12.2}
TF_CUDNN_VERSION=${TF_CUDNN_VERSION:-8}
TF_CUDA_COMPUTE_CAPABILITIES=${TF_CUDA_COMPUTE_CAPABILITIES:-8.6}
BUILD_JOBS=${BUILD_JOBS:-$(nproc)}
FORCE_IMAGE_BUILD=${FORCE_IMAGE_BUILD:-0}
SKIP_BAZEL_BUILD=${SKIP_BAZEL_BUILD:-0}
OUTPUT_DIR=${OUTPUT_DIR:-"$ROOT_DIR/artifacts/$TF_TAG"}
CACHE_DIR=${CACHE_DIR:-"$ROOT_DIR/.cache"}

require_cmd() {
  local name=$1
  if ! command -v "$name" >/dev/null 2>&1; then
    echo "missing required command: $name" >&2
    exit 1
  fi
}

require_cmd docker
require_cmd tar
require_cmd gzip

mkdir -p "$OUTPUT_DIR"
mkdir -p "$CACHE_DIR/bazelisk" "$CACHE_DIR/xdg" "$CACHE_DIR/home" "$CACHE_DIR/bazel/output_user_root" "$CACHE_DIR/bazel/repository_cache"

if [[ "$FORCE_IMAGE_BUILD" == "1" ]] || ! docker image inspect "$IMAGE_TAG" >/dev/null 2>&1; then
  docker build -t "$IMAGE_TAG" -f "$ROOT_DIR/Dockerfile" "$ROOT_DIR"
fi

echo "[info] IMAGE_TAG=$IMAGE_TAG"
echo "[info] TF_TAG=$TF_TAG"
echo "[info] OUTPUT_DIR=$OUTPUT_DIR"
echo "[info] CACHE_DIR=$CACHE_DIR"

docker run --rm --gpus all \
  --user "$(id -u):$(id -g)" \
  -e TF_REPO="$TF_REPO" \
  -e TF_TAG="$TF_TAG" \
  -e TF_CUDA_VERSION="$TF_CUDA_VERSION" \
  -e TF_CUDNN_VERSION="$TF_CUDNN_VERSION" \
  -e TF_CUDA_COMPUTE_CAPABILITIES="$TF_CUDA_COMPUTE_CAPABILITIES" \
  -e BUILD_JOBS="$BUILD_JOBS" \
  -e SKIP_BAZEL_BUILD="$SKIP_BAZEL_BUILD" \
  -e HOME=/cache/home \
  -e USER=builder \
  -e LOGNAME=builder \
  -e XDG_CACHE_HOME=/cache/xdg \
  -e BAZELISK_HOME=/cache/bazelisk \
  -e BAZEL_OUTPUT_USER_ROOT=/cache/bazel/output_user_root \
  -e BAZEL_REPO_CACHE=/cache/bazel/repository_cache \
  -e TMPDIR=/tmp \
  -e TMP=/tmp \
  -e TEMP=/tmp \
  -v "$CACHE_DIR:/cache" \
  -v "$OUTPUT_DIR:/out" \
  "$IMAGE_TAG" \
  bash -lc '
set -euo pipefail

tmp_root=$(mktemp -d /tmp/pix-layer-build-XXXXXX)
cleanup() {
  rm -rf "$tmp_root"
}
trap cleanup EXIT

echo "[info] CUDA:"
nvcc --version | tail -n 1
echo "[info] Bazel:"
bazel --version

if [[ "$SKIP_BAZEL_BUILD" != "1" ]]; then
  rm -rf "$tmp_root/tensorflow"
  git clone --depth 1 --branch "$TF_TAG" "$TF_REPO" "$tmp_root/tensorflow"
  cd "$tmp_root/tensorflow"

  export TF_NEED_CUDA=1
  export TF_NEED_CLANG=0
  export TF_CUDA_CLANG=0
  export TF_CUDA_VERSION="$TF_CUDA_VERSION"
  export TF_CUDNN_VERSION="$TF_CUDNN_VERSION"
  export CUDA_TOOLKIT_PATH=/usr/local/cuda
  export CUDNN_INSTALL_PATH=/usr/lib/x86_64-linux-gnu
  export TF_CUDA_COMPUTE_CAPABILITIES="$TF_CUDA_COMPUTE_CAPABILITIES"
  export GCC_HOST_COMPILER_PATH=/usr/bin/gcc
  export CC_OPT_FLAGS="-Wno-sign-compare"

  clear_execstack_mode=none
  if command -v patchelf >/dev/null 2>&1; then
    if patchelf --help 2>&1 | grep -q -- '--clear-execstack'; then
      clear_execstack_mode=patchelf
    fi
  fi
  if [[ "$clear_execstack_mode" == "none" ]] && command -v execstack >/dev/null 2>&1; then
    clear_execstack_mode=execstack
  fi
  echo "[info] executable-stack clear mode: $clear_execstack_mode"

  set +o pipefail
  yes "" | python3 configure.py
  set -o pipefail

  bazel --output_user_root="$BAZEL_OUTPUT_USER_ROOT" build \
    --repository_cache="$BAZEL_REPO_CACHE" \
    --jobs="$BUILD_JOBS" \
    --config=opt \
    //tensorflow/tools/lib_package:libtensorflow.tar.gz

  tmp_pkg=$(mktemp -d)
  tar -xzf bazel-bin/tensorflow/tools/lib_package/libtensorflow.tar.gz -C "$tmp_pkg"

  shopt -s nullglob
  execstack_warned=0
  for so in "$tmp_pkg"/lib/libtensorflow.so* "$tmp_pkg"/lib/libtensorflow_framework.so*; do
    [[ -f "$so" ]] || continue
    [[ -L "$so" ]] && continue
    chmod u+w "$so" || true
    case "$clear_execstack_mode" in
      patchelf)
        patchelf --clear-execstack "$so"
        ;;
      execstack)
        execstack -c "$so"
        ;;
      *)
        if [[ "$execstack_warned" -eq 0 ]]; then
          echo "[warn] skipping executable-stack clear (no supported tool in container)"
          execstack_warned=1
        fi
        ;;
    esac
  done
  shopt -u nullglob

  libtf_tmp_out="/out/.libtensorflow-gpu-${TF_TAG}.tar.gz.tmp.$$"
  tar -czf "$libtf_tmp_out" -C "$tmp_pkg" .
  mv -f "$libtf_tmp_out" "/out/libtensorflow-gpu-${TF_TAG}.tar.gz"
  rm -rf "$tmp_pkg"
else
  echo "[info] SKIP_BAZEL_BUILD=1, skipping bazel build."
fi

mkdir -p "$tmp_root/runtime/lib"
mkdir -p "$tmp_root/runtime/nvvm/libdevice"

for so in \
  libcudart.so* \
  libcublas.so* \
  libcublasLt.so* \
  libcufft.so* \
  libcurand.so* \
  libcusolver.so* \
  libcusparse.so* \
  libnvrtc.so* \
  libnvJitLink.so*
do
  cp -P /usr/local/cuda/targets/x86_64-linux/lib/$so "$tmp_root/runtime/lib/" 2>/dev/null || true
done

for so in /usr/lib/x86_64-linux-gnu/libcudnn*.so*; do
  cp -P "$so" "$tmp_root/runtime/lib/" 2>/dev/null || true
done

cp -P /usr/local/cuda/nvvm/libdevice/libdevice.10.bc "$tmp_root/runtime/nvvm/libdevice/" 2>/dev/null || true

runtime_tmp_out="/out/.runtime-cuda${TF_CUDA_VERSION}-cudnn${TF_CUDNN_VERSION}-${TF_TAG}.tar.gz.tmp.$$"
tar -czf "$runtime_tmp_out" -C "$tmp_root/runtime" .
mv -f "$runtime_tmp_out" "/out/runtime-cuda${TF_CUDA_VERSION}-cudnn${TF_CUDNN_VERSION}-${TF_TAG}.tar.gz"

metadata_tmp_out="/out/.build-metadata.txt.tmp.$$"
cat > "$metadata_tmp_out" <<META
TF_TAG=$TF_TAG
TF_CUDA_VERSION=$TF_CUDA_VERSION
TF_CUDNN_VERSION=$TF_CUDNN_VERSION
TF_CUDA_COMPUTE_CAPABILITIES=$TF_CUDA_COMPUTE_CAPABILITIES
BAZEL_VERSION=$(bazel --version)
NVCC=$(nvcc --version | tail -n 1)
DATE_UTC=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
META
mv -f "$metadata_tmp_out" /out/build-metadata.txt

echo "[info] build outputs:"
ls -lh /out
'

echo "[done] artifacts: $OUTPUT_DIR"
