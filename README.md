# Bake PixInsight Legacy CUDA TensorFlow Layer

Reproducible build and deployment toolkit for preparing a legacy CUDA/TensorFlow runtime layer for PixInsight AI modules.

Representative modules include:

- RC-Astro BlurXTerminator (BXT)
- RC-Astro NoiseXTerminator (NXT)

Pinned stack:

- TensorFlow `v2.15.0`
- CUDA `12.2`
- cuDNN `8`
- Bazel `6.1.0`

The toolkit isolates all TensorFlow/CUDA runtime dependencies under `~/.PixInsight/tensorlib/lib12` to avoid host-level dependency drift.

## Scope

This repository automates four things:

1. Build TensorFlow GPU C API in a pinned Docker environment.
2. Package CUDA/cuDNN runtime libraries and `libdevice.10.bc` for XLA JIT.
3. Deploy artifacts into PixInsight `lib12` tensorlib path.
4. Verify linkage, execstack flags, and cuDNN runtime health.

## Repository Layout

- `Dockerfile`: build image pinned to `nvidia/cuda:12.2.2-cudnn8-devel-ubuntu22.04`
- `scripts/build_tf215_gpu.sh`: builds TensorFlow artifact and runtime bundle
- `scripts/deploy_pixinsight_lib12.sh`: deploys libs and generates launcher
- `scripts/check_module_linking.sh`: validates module linkage and runtime files
- `scripts/repro_legacy_layer.sh`: end-to-end reproducible pipeline
- `scripts/doctor.sh`: host prerequisite checks
- `Makefile`: convenience entry points

## Prerequisites

- Linux host with NVIDIA GPU driver properly installed
- Docker + NVIDIA Container Toolkit (`docker run --gpus all ...` must work)
- PixInsight installed at `/opt/PixInsight/bin` (or set `PI_BIN_DIR`)
- Host tools: `bash`, `docker`, `python3`, `tar`, `gzip`, `rg`, `sha256sum`

NVIDIA runtime references (installation and runtime wiring can be tricky):

- NVIDIA Container Toolkit install guide: <https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html>
- Docker runtime integration guide: <https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/runtime/docker.html>
- NVIDIA Container Toolkit repository: <https://github.com/NVIDIA/nvidia-container-toolkit>

Preflight:

```bash
cd /home/mill/pix_workspace/bxt_build
./scripts/doctor.sh
```

## Quick Start

```bash
cd /home/mill/pix_workspace/bxt_build
chmod +x scripts/*.sh
./scripts/repro_legacy_layer.sh
```

On success:

- artifacts: `artifacts/v2.15.0/`
- report: `artifacts/v2.15.0/repro-report.txt`
- launcher: `/home/mill/pix_workspace/bxt_build/pixinsight-legacy-cuda12.sh`
- compatibility launcher: `/home/mill/pix_workspace/bxt_build/pixinsight-bxt-cuda12.sh`

Run PixInsight with isolated runtime:

```bash
/home/mill/pix_workspace/bxt_build/pixinsight-legacy-cuda12.sh
```

## Standard Workflow

### 1) Build artifacts in Docker

```bash
./scripts/build_tf215_gpu.sh
```

### 2) Deploy into PixInsight tensorlib

```bash
./scripts/deploy_pixinsight_lib12.sh
```

### 3) Verify linkage and runtime integrity

```bash
./scripts/check_module_linking.sh
```

## Repro Modes

Fast verification without rebuilding TensorFlow:

```bash
RUN_BUILD=0 ./scripts/repro_legacy_layer.sh
```

Only build artifacts (skip deploy and verify):

```bash
RUN_DEPLOY=0 RUN_VERIFY=0 ./scripts/repro_legacy_layer.sh
```

## Output Artifacts

Expected files under `artifacts/v2.15.0`:

- `libtensorflow-gpu-v2.15.0.tar.gz`
- `runtime-cuda12.2-cudnn8-v2.15.0.tar.gz`
- `build-metadata.txt`
- `repro-report.txt`
- `logs/build.log`
- `logs/deploy.log`
- `logs/verify-linking.log`
- `logs/verify-cudnn.log`

## Environment Overrides

General:

- `OUTPUT_DIR`
- `CACHE_DIR`
- `PI_BIN_DIR`
- `TARGET_DIR`
- `LAUNCHER_PATH`
- `RUN_BUILD`
- `RUN_DEPLOY`
- `RUN_VERIFY`

Build-specific:

- `TF_TAG`
- `TF_REPO`
- `TF_CUDA_COMPUTE_CAPABILITIES`
- `BUILD_JOBS`
- `FORCE_IMAGE_BUILD`
- `SKIP_BAZEL_BUILD`

## Make Targets

```bash
make doctor
make build
make build-smoke
make deploy
make verify
make repro
make repro-fast
```

## Troubleshooting

### `libdevice not found` / XLA JIT failures

- Ensure `~/.PixInsight/tensorlib/lib12/nvvm/libdevice/libdevice.10.bc` exists.
- Ensure launcher exports:
  - `CUDA_DIR=<tensorlib/lib12>`
  - `XLA_FLAGS=--xla_gpu_cuda_data_dir=<tensorlib/lib12>`

### `cudnnCreate` failures

- Re-run `./scripts/repro_legacy_layer.sh`.
- Verify `lib12` includes split cuDNN libs:
  - `libcudnn_ops_infer.so.8`
  - `libcudnn_cnn_infer.so.8`
  - `libcudnn_adv_infer.so.8`

### `cannot enable executable stack`

- Run `./scripts/check_module_linking.sh` and confirm:
  - `libtensorflow.so.2 => execstack: -`
  - `libtensorflow_framework.so.2 => execstack: -`

## Reproducibility Notes

The scripts enforce:

- pinned Docker base image
- atomic writes for generated tarballs
- gzip integrity checks before deploy
- required CUDA/cuDNN runtime content checks
- `libdevice.10.bc` packaging and deployment
- loader/linkage verification against PixInsight modules

## Security and Contributions

- Security policy: see `SECURITY.md`
- Contribution process: see `CONTRIBUTING.md`

## Backward Compatibility

- `scripts/repro_bxt_cuda12.sh` remains available as a wrapper to `scripts/repro_legacy_layer.sh`.
- `scripts/check_bxt_linking.sh` remains available as a wrapper to `scripts/check_module_linking.sh`.
- `pixinsight-bxt-cuda12.sh` remains available as a wrapper to `pixinsight-legacy-cuda12.sh`.

## Disclaimer

This project is not affiliated with RC-Astro or Pleiades Astrophoto.
Use at your own risk and validate outputs on your own data.

## License

GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`).
See `LICENSE` for the full text.
