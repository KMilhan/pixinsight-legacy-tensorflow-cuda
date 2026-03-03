#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

ARTIFACT_DIR=${ARTIFACT_DIR:-"$ROOT_DIR/artifacts/v2.15.0"}
TARGET_DIR=${TARGET_DIR:-"$HOME/.PixInsight/tensorlib/lib12"}
PI_BIN_DIR=${PI_BIN_DIR:-/opt/PixInsight/bin}
LAUNCHER_PATH=${LAUNCHER_PATH:-"$ROOT_DIR/pixinsight-legacy-cuda12.sh"}
COMPAT_LAUNCHER_PATH=${COMPAT_LAUNCHER_PATH:-"$ROOT_DIR/pixinsight-bxt-cuda12.sh"}
BACKUP_EXISTING=${BACKUP_EXISTING:-1}

require_cmd() {
  local name=$1
  if ! command -v "$name" >/dev/null 2>&1; then
    echo "missing required command: $name" >&2
    exit 1
  fi
}

require_cmd tar
require_cmd gzip

shopt -s nullglob

if [[ -n "${LIBTF_TARBALL:-}" ]]; then
  LIBTF="$LIBTF_TARBALL"
else
  libtf_candidates=("$ARTIFACT_DIR"/libtensorflow-gpu-*.tar.gz)
  if [[ ${#libtf_candidates[@]} -gt 0 ]]; then
    LIBTF="${libtf_candidates[$((${#libtf_candidates[@]} - 1))]}"
  else
    LIBTF=""
  fi
fi

if [[ -n "${RUNTIME_TARBALL:-}" ]]; then
  RUNTIME="$RUNTIME_TARBALL"
else
  runtime_candidates=("$ARTIFACT_DIR"/runtime-cuda*-cudnn*-v*.tar.gz)
  if [[ ${#runtime_candidates[@]} -gt 0 ]]; then
    RUNTIME="${runtime_candidates[$((${#runtime_candidates[@]} - 1))]}"
  else
    RUNTIME=""
  fi
fi

shopt -u nullglob

if [[ -z "${LIBTF:-}" ]] || [[ ! -f "$LIBTF" ]]; then
  echo "libtensorflow tarball not found. Set LIBTF_TARBALL or ARTIFACT_DIR." >&2
  exit 1
fi

gzip -t "$LIBTF"
if [[ -n "${RUNTIME:-}" ]] && [[ -f "$RUNTIME" ]]; then
  gzip -t "$RUNTIME"
fi

if [[ ! -d "$PI_BIN_DIR" ]]; then
  echo "PixInsight bin directory not found: $PI_BIN_DIR" >&2
  exit 1
fi

tmp_dir=$(mktemp -d)
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

if [[ "$BACKUP_EXISTING" == "1" ]] && [[ -d "$TARGET_DIR" ]] && [[ -n "$(ls -A "$TARGET_DIR" 2>/dev/null)" ]]; then
  backup_dir="${TARGET_DIR}.bak.$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$(dirname "$backup_dir")"
  mv "$TARGET_DIR" "$backup_dir"
  echo "[info] backed up existing tensorlib to: $backup_dir"
fi

mkdir -p "$TARGET_DIR"
mkdir -p "$tmp_dir/libtf" "$tmp_dir/runtime"
tar -xzf "$LIBTF" -C "$tmp_dir/libtf"

cp -a "$tmp_dir/libtf/lib/libtensorflow.so"* "$TARGET_DIR/"
cp -a "$tmp_dir/libtf/lib/libtensorflow_framework.so"* "$TARGET_DIR/"

if [[ -n "${RUNTIME:-}" ]] && [[ -f "$RUNTIME" ]]; then
  tar -xzf "$RUNTIME" -C "$tmp_dir/runtime"
  if compgen -G "$tmp_dir/runtime/lib/*.so*" >/dev/null; then
    cp -a "$tmp_dir/runtime/lib/"*.so* "$TARGET_DIR/"
  fi
fi

mkdir -p "$TARGET_DIR/nvvm/libdevice"

if [[ -f "$tmp_dir/runtime/nvvm/libdevice/libdevice.10.bc" ]]; then
  cp -a "$tmp_dir/runtime/nvvm/libdevice/libdevice.10.bc" "$TARGET_DIR/nvvm/libdevice/"
elif [[ -f /usr/local/cuda/nvvm/libdevice/libdevice.10.bc ]]; then
  cp -a /usr/local/cuda/nvvm/libdevice/libdevice.10.bc "$TARGET_DIR/nvvm/libdevice/"
elif [[ -f /opt/cuda/nvvm/libdevice/libdevice.10.bc ]]; then
  cp -a /opt/cuda/nvvm/libdevice/libdevice.10.bc "$TARGET_DIR/nvvm/libdevice/"
else
  echo "[warn] libdevice.10.bc not found; XLA JIT may fail on GPU"
fi

clear_execstack_mode=none
if command -v patchelf >/dev/null 2>&1; then
  if patchelf --help 2>&1 | grep -q -- '--clear-execstack'; then
    clear_execstack_mode=patchelf
  fi
fi
if [[ "$clear_execstack_mode" == "none" ]] && command -v execstack >/dev/null 2>&1; then
  clear_execstack_mode=execstack
fi

if [[ "$clear_execstack_mode" != "none" ]]; then
  shopt -s nullglob
  for so in "$TARGET_DIR"/libtensorflow.so* "$TARGET_DIR"/libtensorflow_framework.so*; do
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
    esac
  done
  shopt -u nullglob
  echo "[info] cleared executable-stack flag on TensorFlow shared libraries via $clear_execstack_mode"
else
  echo "[warn] no supported executable-stack tool found; flags were not modified"
fi

cat > "$LAUNCHER_PATH" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail

appname=PixInsight
dirname=${PI_BIN_DIR:-/opt/PixInsight/bin}
if [[ "${dirname:0:1}" != "/" ]]; then
  dirname="$PWD/$dirname"
fi

tf_lib_dir=${PI_TENSORLIB_DIR:-$HOME/.PixInsight/tensorlib/lib12}

LD_LIBRARY_PATH="$tf_lib_dir:$dirname/lib:$dirname"
if [[ -d /opt/cuda/bin ]]; then
  PATH="/opt/cuda/bin:$PATH"
fi
if [[ -d /usr/local/cuda/bin ]]; then
  PATH="/usr/local/cuda/bin:$PATH"
fi
CUDA_DIR=${CUDA_DIR:-$tf_lib_dir}
if [[ -n "${XLA_FLAGS:-}" ]]; then
  XLA_FLAGS="${XLA_FLAGS} --xla_gpu_cuda_data_dir=$tf_lib_dir"
else
  XLA_FLAGS="--xla_gpu_cuda_data_dir=$tf_lib_dir"
fi
LC_ALL=en_US.utf8
QT_PLUGIN_PATH=$dirname/lib/qt-plugins
QT_QPA_PLATFORM_PLUGIN_PATH=$dirname/lib/qt-plugins/platforms
QT_QPA_PLATFORM=xcb
QT_QPA_PLATFORMTHEME=
QT_QPA_GENERIC_PLUGINS=
QT_AUTO_SCREEN_SCALE_FACTOR=0
QT_ENABLE_HIGHDPI_SCALING=0
QT_SCALE_FACTOR=1
QT_SCREEN_SCALE_FACTORS=1
QT_LOGGING_RULES='*=false'
QSG_RHI_BACKEND=opengl
QTWEBENGINEPROCESS_PATH=$dirname/libexec/QtWebEngineProcess
AVAHI_COMPAT_NOWARN=1
TF_CPP_MIN_LOG_LEVEL=${TF_CPP_MIN_LOG_LEVEL:-0}

export LD_LIBRARY_PATH
export PATH
export CUDA_DIR
export XLA_FLAGS
export LC_ALL
export QT_PLUGIN_PATH
export QT_QPA_PLATFORM_PLUGIN_PATH
export QT_QPA_PLATFORM
export QT_QPA_PLATFORMTHEME
export QT_QPA_GENERIC_PLUGINS
export QT_AUTO_SCREEN_SCALE_FACTOR
export QT_ENABLE_HIGHDPI_SCALING
export QT_SCALE_FACTOR
export QT_SCREEN_SCALE_FACTORS
export QT_LOGGING_RULES
export QSG_RHI_BACKEND
export QTWEBENGINEPROCESS_PATH
export AVAHI_COMPAT_NOWARN
export TF_CPP_MIN_LOG_LEVEL
export MKL_ENABLE_INSTRUCTIONS=AVX2

exec "$dirname/$appname" "$@"
LAUNCHER

chmod +x "$LAUNCHER_PATH"

if [[ "$COMPAT_LAUNCHER_PATH" != "$LAUNCHER_PATH" ]]; then
  cat > "$COMPAT_LAUNCHER_PATH" <<EOF
#!/usr/bin/env bash
set -euo pipefail
exec "$LAUNCHER_PATH" "\$@"
EOF
  chmod +x "$COMPAT_LAUNCHER_PATH"
fi

echo "[done] deployed libs to: $TARGET_DIR"
echo "[done] launcher created: $LAUNCHER_PATH"
if [[ "$COMPAT_LAUNCHER_PATH" != "$LAUNCHER_PATH" ]]; then
  echo "[done] compatibility launcher created: $COMPAT_LAUNCHER_PATH"
fi
echo "[hint] start with: $LAUNCHER_PATH"
echo "[hint] to override paths:"
echo "       PI_BIN_DIR=/opt/PixInsight/bin PI_TENSORLIB_DIR=$TARGET_DIR $LAUNCHER_PATH"
