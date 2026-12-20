#!/bin/bash

set -euo pipefail

WHEEL_DIR="${WHEEL_DIR:-/wheels}"
WHEEL_URL="${LLAMA_CPP_WHEEL_URL:-}"
BINARIES_REF="${LLAMA_CPP_BINARIES_REF:-}"
CMAKE_ARGS_VAL="${LLAMA_CPP_CMAKE_ARGS:--DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DLLAMA_CURL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON}"

# oobabooga/llama-cpp-binaries setup.py runs `cmake --build . -j${LLAMA_CPP_BUILD_JOBS}`.
# When LLAMA_CPP_BUILD_JOBS is empty, `-j` has no limit and spawns unlimited compilers, causing OOM.
BUILD_JOBS="${LLAMA_CPP_BUILD_JOBS:-}"
if [ -z "$BUILD_JOBS" ]; then
    CPUS="$(nproc)"
    MEM_GB="$(awk '/MemTotal/ { printf "%d", $2/1024/1024 }' /proc/meminfo 2>/dev/null || echo 4)"
    MAX_BY_MEM="$(( MEM_GB / 3 ))"
    [ "$MAX_BY_MEM" -lt 1 ] && MAX_BY_MEM=1
    BUILD_JOBS="$CPUS"
    [ "$BUILD_JOBS" -gt "$MAX_BY_MEM" ] && BUILD_JOBS="$MAX_BY_MEM"
fi

mkdir -p "$WHEEL_DIR"

if [ -n "$WHEEL_URL" ]; then
    echo "Downloading prebuilt llama_cpp_binaries wheel: $WHEEL_URL"
    pip3 download --no-deps --dest "$WHEEL_DIR" "$WHEEL_URL"
else
    echo "Compiling llama_cpp_binaries (${BINARIES_REF:-default branch}) with LLAMA_CPP_BUILD_JOBS=$BUILD_JOBS and CMAKE_ARGS='$CMAKE_ARGS_VAL'"
    apt-get update
    apt-get install -y cmake ninja-build pkg-config
    rm -rf /var/lib/apt/lists/*

    # Rewrite SSH submodule URLs (git@github.com:...) to HTTPS so clones work without SSH keys
    git config --global url."https://github.com/".insteadOf "git@github.com:"

    if [ -z "$BINARIES_REF" ]; then
        git clone --depth 1 https://github.com/oobabooga/llama-cpp-binaries /tmp/llama-cpp-binaries
    elif ! git clone --depth 1 --branch "$BINARIES_REF" https://github.com/oobabooga/llama-cpp-binaries /tmp/llama-cpp-binaries; then
        rm -rf /tmp/llama-cpp-binaries
        git clone https://github.com/oobabooga/llama-cpp-binaries /tmp/llama-cpp-binaries
        git -C /tmp/llama-cpp-binaries checkout "$BINARIES_REF"
    fi

    # Only fetch the llama.cpp submodule used by setup.py (skip ik_llama.cpp)
    git -C /tmp/llama-cpp-binaries submodule update --init --recursive --depth 1 llama.cpp || \
        git -C /tmp/llama-cpp-binaries submodule update --init --recursive llama.cpp

    LLAMA_CPP_BUILD_JOBS="$BUILD_JOBS" CMAKE_ARGS="$CMAKE_ARGS_VAL" \
        pip3 wheel -v --no-deps --wheel-dir "$WHEEL_DIR" /tmp/llama-cpp-binaries
    rm -rf /tmp/llama-cpp-binaries
fi
