#!/usr/bin/env bash
set -euo pipefail

PI_BIN_DIR=${PI_BIN_DIR:-/opt/PixInsight/bin}
PI_TENSORLIB_DIR=${PI_TENSORLIB_DIR:-"$HOME/.PixInsight/tensorlib/lib12"}
MODULES=${MODULES:-"BlurXTerminator-pxm.so NoiseXTerminator-pxm.so"}

if [[ ! -d "$PI_TENSORLIB_DIR" ]]; then
  echo "missing tensorlib dir: $PI_TENSORLIB_DIR" >&2
  exit 1
fi

if [[ ! -d "$PI_BIN_DIR" ]]; then
  echo "missing PixInsight bin dir: $PI_BIN_DIR" >&2
  exit 1
fi

show_linking() {
  local module=$1
  local module_path="$PI_BIN_DIR/$module"
  if [[ ! -f "$module_path" ]]; then
    echo "[warn] missing module: $module_path"
    return
  fi

  echo "[info] checking $module linkage with custom tensorlib"
  LD_LIBRARY_PATH="$PI_TENSORLIB_DIR:$PI_BIN_DIR/lib:$PI_BIN_DIR" \
    ldd "$module_path" | rg -i 'libtensorflow|libcud|libcublas|libcufft|libcusolver|libcusparse|libcurand|libnvrtc|not found' || true
}

read -r -a modules <<< "$MODULES"
for module in "${modules[@]}"; do
  show_linking "$module"
  echo
done

echo "[info] checking TensorFlow GNU_STACK flags"
if command -v patchelf >/dev/null 2>&1 && patchelf --help 2>&1 | grep -q -- '--print-execstack'; then
  for so in "$PI_TENSORLIB_DIR"/libtensorflow.so.2 "$PI_TENSORLIB_DIR"/libtensorflow_framework.so.2; do
    [[ -e "$so" ]] || continue
    echo "$so => $(patchelf --print-execstack "$so")"
  done
elif command -v execstack >/dev/null 2>&1; then
  for so in "$PI_TENSORLIB_DIR"/libtensorflow.so.2 "$PI_TENSORLIB_DIR"/libtensorflow_framework.so.2; do
    [[ -e "$so" ]] || continue
    echo "$so => $(execstack -q "$so" | awk '{print $1}')"
  done
else
  echo "no supported tool found; skipping execstack check"
fi

echo
echo "[info] checking libdevice for XLA JIT"
if [[ -f "$PI_TENSORLIB_DIR/nvvm/libdevice/libdevice.10.bc" ]]; then
  ls -lh "$PI_TENSORLIB_DIR/nvvm/libdevice/libdevice.10.bc"
else
  echo "missing: $PI_TENSORLIB_DIR/nvvm/libdevice/libdevice.10.bc"
fi

echo
echo "[info] tensorlib directory snapshot"
find "$PI_TENSORLIB_DIR" -maxdepth 1 -type f -printf '%f\n' \
  | rg -i 'libtensorflow|libcudnn|libcudart|libcublas|libcufft|libcusolver|libcusparse|libcurand|libnvrtc' \
  | sort || true
