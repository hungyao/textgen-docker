#!/bin/bash

set -euo pipefail

WHEEL_DIR="${WHEEL_DIR:-/wheels}"
WHEEL_URL="${LLAMA_CPP_WHEEL_URL:-}"
BINARIES_REF="${LLAMA_CPP_BINARIES_REF:-main}"
CMAKE_ARGS_VAL="${LLAMA_CPP_CMAKE_ARGS:--DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DLLAMA_CURL=OFF}"

mkdir -p "$WHEEL_DIR"

if [ -n "$WHEEL_URL" ]; then
    echo "Downloading prebuilt llama_cpp_binaries wheel: $WHEEL_URL"
    pip3 download --no-deps --dest "$WHEEL_DIR" "$WHEEL_URL"
else
    echo "Compiling llama_cpp_binaries ($BINARIES_REF) with CMAKE_ARGS='$CMAKE_ARGS_VAL'"
    apt-get update
    apt-get install --no-install-recommends -y cmake ninja-build pkg-config
    rm -rf /var/lib/apt/lists/*

    if ! git clone --depth 1 --branch "$BINARIES_REF" --recurse-submodules --shallow-submodules \
        https://github.com/oobabooga/llama-cpp-binaries /tmp/llama-cpp-binaries; then
        rm -rf /tmp/llama-cpp-binaries
        git clone --recurse-submodules https://github.com/oobabooga/llama-cpp-binaries /tmp/llama-cpp-binaries
        git -C /tmp/llama-cpp-binaries checkout "$BINARIES_REF"
        git -C /tmp/llama-cpp-binaries submodule update --init --recursive
    fi

    CMAKE_ARGS="$CMAKE_ARGS_VAL" pip3 wheel --no-deps --wheel-dir "$WHEEL_DIR" /tmp/llama-cpp-binaries
    rm -rf /tmp/llama-cpp-binaries
fi
