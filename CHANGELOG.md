# Changelog

## 2026-03-03

- Added end-to-end reproducible pipeline script: `scripts/repro_legacy_layer.sh`
- Added host prerequisite diagnostics: `scripts/doctor.sh`
- Hardened build script with:
  - persistent bazel caches
  - atomic artifact writes
  - full cuDNN split library packaging
  - libdevice packaging
- Hardened deploy script with:
  - gzip integrity checks
  - configurable backup behavior
  - launcher generation improvements
- Expanded verification script coverage for BXT/NXT + runtime checks (`scripts/check_module_linking.sh`)
- Added OSS metadata/docs:
  - `LICENSE` (AGPL-3.0-or-later)
  - `CONTRIBUTING.md`
  - `SECURITY.md`
  - `Makefile`
  - refreshed `README.md`
- Added backward-compatible wrappers:
  - `scripts/repro_bxt_cuda12.sh` -> `scripts/repro_legacy_layer.sh`
  - `scripts/check_bxt_linking.sh` -> `scripts/check_module_linking.sh`
