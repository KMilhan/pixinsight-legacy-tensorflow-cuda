#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

echo "[warn] scripts/check_bxt_linking.sh is deprecated. Use scripts/check_module_linking.sh."
exec "$SCRIPT_DIR/check_module_linking.sh" "$@"
