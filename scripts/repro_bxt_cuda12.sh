#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

echo "[warn] scripts/repro_bxt_cuda12.sh is deprecated. Use scripts/repro_legacy_layer.sh."
exec "$SCRIPT_DIR/repro_legacy_layer.sh" "$@"
