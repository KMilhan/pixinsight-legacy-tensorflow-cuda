SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

TF_TAG ?= v2.15.0
OUTPUT_DIR ?= $(PWD)/artifacts/$(TF_TAG)
CACHE_DIR ?= $(PWD)/.cache

.PHONY: help doctor build build-smoke deploy verify repro repro-fast lint

help:
	@echo "Targets:"
	@echo "  doctor      - host prerequisite checks"
	@echo "  build       - full Docker build (TensorFlow + runtime)"
	@echo "  build-smoke - runtime/config smoke build (skip bazel compile)"
	@echo "  deploy      - deploy tensorlib into PixInsight lib12"
	@echo "  verify      - linkage and runtime checks"
	@echo "  repro       - full reproducible pipeline"
	@echo "  repro-fast  - reproducible checks without full rebuild"
	@echo "  lint        - bash syntax checks"

doctor:
	./scripts/doctor.sh

build:
	OUTPUT_DIR="$(OUTPUT_DIR)" CACHE_DIR="$(CACHE_DIR)" ./scripts/build_tf215_gpu.sh

build-smoke:
	SKIP_BAZEL_BUILD=1 OUTPUT_DIR="$(OUTPUT_DIR)" CACHE_DIR="$(CACHE_DIR)" ./scripts/build_tf215_gpu.sh

deploy:
	ARTIFACT_DIR="$(OUTPUT_DIR)" ./scripts/deploy_pixinsight_lib12.sh

verify:
	./scripts/check_module_linking.sh

repro:
	OUTPUT_DIR="$(OUTPUT_DIR)" CACHE_DIR="$(CACHE_DIR)" ./scripts/repro_legacy_layer.sh

repro-fast:
	RUN_BUILD=0 OUTPUT_DIR="$(OUTPUT_DIR)" CACHE_DIR="$(CACHE_DIR)" ./scripts/repro_legacy_layer.sh

lint:
	bash -n scripts/*.sh
