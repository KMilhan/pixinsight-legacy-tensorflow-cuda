#!/usr/bin/env bash
set -euo pipefail

PI_BIN_DIR=${PI_BIN_DIR:-/opt/PixInsight/bin}

ok() { echo "[ok] $*"; }
warn() { echo "[warn] $*"; }
err() { echo "[error] $*"; }

check_cmd() {
  local name=$1
  if command -v "$name" >/dev/null 2>&1; then
    ok "command found: $name"
  else
    err "missing command: $name"
    return 1
  fi
}

failed=0
for cmd in docker nvidia-smi rg tar gzip python3; do
  if ! check_cmd "$cmd"; then
    failed=1
  fi
done

if docker info >/dev/null 2>&1; then
  ok "docker daemon reachable"
else
  err "docker daemon is not reachable"
  failed=1
fi

if nvidia-smi -L >/dev/null 2>&1; then
  ok "nvidia-smi reports GPU(s)"
else
  warn "nvidia-smi failed; GPU runtime may be unavailable"
fi

if [[ -d "$PI_BIN_DIR" ]]; then
  ok "PixInsight bin directory exists: $PI_BIN_DIR"
else
  warn "PixInsight bin directory missing: $PI_BIN_DIR"
fi

if [[ $failed -ne 0 ]]; then
  err "doctor check failed"
  exit 1
fi

ok "doctor check passed"
