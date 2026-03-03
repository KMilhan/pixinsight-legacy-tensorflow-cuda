# Contributing

## Scope
This project provides reproducible build/deploy tooling for PixInsight modules that depend on a legacy TensorFlow + CUDA + cuDNN runtime layer (for example, RC-Astro BXT/NXT).

## Development Workflow
1. Run environment checks.
   - `./scripts/doctor.sh`
2. Run lint/syntax checks.
   - `bash -n scripts/*.sh`
3. Run reproducibility pipeline without full rebuild when possible.
   - `RUN_BUILD=0 ./scripts/repro_legacy_layer.sh`
4. Run full pipeline before major release changes.
   - `./scripts/repro_legacy_layer.sh`

## Code Style
- Shell scripts must be POSIX/Bash compatible with `set -euo pipefail`.
- Prefer explicit checks and actionable error messages.
- Keep scripts idempotent and deterministic.

## Pull Request Checklist
- [ ] `scripts/doctor.sh` passes.
- [ ] `RUN_BUILD=0 ./scripts/repro_legacy_layer.sh` passes.
- [ ] README/docs updated if behavior changed.
- [ ] No secrets or machine-specific paths committed, except documented defaults.

## Bug Reports
Please include:
- Host OS and kernel
- NVIDIA driver version (`nvidia-smi`)
- PixInsight build number
- `artifacts/<tag>/repro-report.txt`
- Relevant logs from `artifacts/<tag>/logs/`
