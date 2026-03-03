FROM nvidia/cuda:12.2.2-cudnn8-devel-ubuntu22.04

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    curl \
    file \
    git \
    openjdk-11-jdk \
    patchelf \
    pkg-config \
    python3 \
    python3-dev \
    python-is-python3 \
    python3-pip \
    python3-venv \
    rsync \
    unzip \
    zip \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL -o /usr/local/bin/bazel \
    https://github.com/bazelbuild/bazelisk/releases/download/v1.20.0/bazelisk-linux-amd64 \
    && chmod +x /usr/local/bin/bazel

ENV USE_BAZEL_VERSION=6.1.0
ENV PYTHON_BIN_PATH=/usr/bin/python3
ENV TF_DOWNLOAD_CLANG=0
ENV TF_NEED_ROCM=0
ENV TF_NEED_TENSORRT=0
ENV TF_SET_ANDROID_WORKSPACE=0

WORKDIR /workspace
