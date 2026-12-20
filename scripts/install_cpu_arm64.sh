#!/bin/bash

set -euo pipefail

MODE="${ARM64_MODE:-portable}"
WHEELS_DIR="${LLAMA_CPP_WHEELS_DIR:-/tmp/llama_cpp_wheels}"

if [ "$MODE" = "full" ]; then
    echo "Installing ARM64 CPU dependencies in FULL mode (with PyTorch)..."
    pip3 install --no-cache-dir torch==2.9.1 --index-url https://download.pytorch.org/whl/cpu
    REQ_FILE="/app/requirements/full/requirements_cpu_only.txt"
else
    echo "Installing ARM64 CPU dependencies in PORTABLE mode (GGUF/llama.cpp only, no PyTorch)..."
    if [ -f "/app/requirements/portable/requirements_cpu_only.txt" ]; then
        REQ_FILE="/app/requirements/portable/requirements_cpu_only.txt"
    elif [ -f "/app/requirements/portable/requirements.txt" ]; then
        REQ_FILE="/app/requirements/portable/requirements.txt"
    else
        echo "WARNING: Portable requirements file not found; falling back to full CPU requirements without torch."
        REQ_FILE="/app/requirements/full/requirements_cpu_only.txt"
    fi
fi

TMP_REQ="$(dirname "$REQ_FILE")/.requirements_arm64.txt"
grep -viE 'llama[_-]cpp[_-]binaries' "$REQ_FILE" > "$TMP_REQ"
pip3 install --no-cache-dir -r "$TMP_REQ"
rm -f "$TMP_REQ"

pip3 install --no-cache-dir --force-reinstall --no-deps "$WHEELS_DIR"/*.whl
rm -rf "$WHEELS_DIR"
