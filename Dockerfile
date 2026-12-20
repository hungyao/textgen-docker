# syntax=docker/dockerfile:1

# Global build arguments
ARG TARGETARCH
ARG VERSION_TAG=""
ARG BUILD_DATE=""

# ARM64 / Raspberry Pi 4 defaults (override via --build-arg as needed)
# ARM64_MODE: "portable" (GGUF/llama.cpp only, no PyTorch) or "full" (includes PyTorch CPU)
ARG ARM64_MODE="portable"
# Lightweight extensions to install for default-cpu on arm64 (space-separated)
ARG ARM64_EXTENSIONS="openai gallery send_pictures character_bias long_replies"
# Optional prebuilt linux_aarch64 wheel URL for llama_cpp_binaries.
# When empty (default), llama_cpp_binaries is compiled from source with Pi 4-safe flags.
ARG LLAMA_CPP_WHEEL_URL=""
ARG LLAMA_CPP_BINARIES_REF=""
ARG LLAMA_CPP_BUILD_JOBS=""
ARG LLAMA_CPP_CMAKE_ARGS="-DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a -DLLAMA_CURL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON"
# Runtime dev/audio packages (python3.13-dev, build-essential, ffmpeg):
# "auto" installs them on amd64 and omits them on arm64 for a slimmer Pi image; "true"/"false" forces behavior.
ARG INSTALL_RUNTIME_DEV="auto"

####################
### BUILD IMAGES ###
####################

# COMMON
FROM ubuntu:22.04 AS app_base
ENV DEBIAN_FRONTEND=noninteractive
# Pre-reqs
RUN apt-get update && apt-get install -y software-properties-common \
    && add-apt-repository -y ppa:deadsnakes/ppa
RUN apt-get update && apt-get install --no-install-recommends -y \
    git vim build-essential python3.13 python3.13-dev python3.13-venv \
    && rm -rf /var/lib/apt/lists/*
# Instantiate venv and pre-activate
# Credit, Itamar Turner-Trauring: https://pythonspeed.com/articles/activate-virtualenv-dockerfile/
ENV VIRTUAL_ENV=/venv
RUN python3.13 -m venv $VIRTUAL_ENV
ENV PATH="$VIRTUAL_ENV/bin:$PATH"
RUN pip3 install --no-cache-dir --upgrade pip setuptools wheel
# Copy and enable all scripts
COPY ./scripts /scripts
RUN chmod +x /scripts/*
### DEVELOPERS/ADVANCED USERS ###
# Clone oobabooga/textgen
RUN git clone https://github.com/oobabooga/textgen /src
# Use script to check out specific version
ARG VERSION_TAG
ENV VERSION_TAG=${VERSION_TAG}
RUN /scripts/checkout_src_version.sh
# To use local source: comment out the git clone command then set the build arg `LCL_SRC_DIR`
#ARG LCL_SRC_DIR="text-generation-webui"
#COPY ${LCL_SRC_DIR} /src
#################################
# Copy source to app
RUN cp -ar /src /app


# NVIDIA-CUDA [Daily driver. Well done - you are the incumbent, Nvidia! Don't exploit your position.]
# Base
FROM app_base AS app_nvidia
ARG TARGETARCH
RUN if [ "$TARGETARCH" != "amd64" ]; then \
        echo "ERROR: Nvidia CUDA targets are only supported on amd64 (got: $TARGETARCH). Use a *-cpu target on arm64." >&2; \
        exit 1; \
    fi
# Install pytorch for CUDA 12.8
RUN pip3 install torch==2.9.1 --index-url https://download.pytorch.org/whl/cu126
# Install oobabooga/textgen
RUN pip3 install -r /app/requirements/full/requirements.txt

# Extended
FROM app_nvidia AS app_nvidia_x
# Install extensions
RUN chmod +x /scripts/build_extensions.sh && \
    /scripts/build_extensions.sh

# Extended with latest Transformers
FROM app_nvidia_x AS app_nvidia_x_transformers
# Install extensions
RUN pip3 install --upgrade transformers


# ROCM [Untested. Widen your hardware support, AMD!]
# Base
FROM app_base AS app_rocm
ARG TARGETARCH
RUN if [ "$TARGETARCH" != "amd64" ]; then \
        echo "ERROR: ROCM targets are only supported on amd64 (got: $TARGETARCH). Use a *-cpu target on arm64." >&2; \
        exit 1; \
    fi
# Install pytorch for ROCM
RUN pip3 install torch==2.9.1 --index-url https://download.pytorch.org/whl/rocm6.4
# Install oobabooga/textgen
RUN pip3 install -r /app/requirements/full/requirements_amd.txt

# Extended
FROM app_rocm AS app_rocm_x
RUN chmod +x /scripts/build_extensions.sh && \
    /scripts/build_extensions.sh


# ARC [Untested, no hardware. Give AMD and Nvidia an incentive to compete, Intel!]
# Base
FROM app_base AS app_arc
ARG TARGETARCH
RUN if [ "$TARGETARCH" != "amd64" ]; then \
        echo "ERROR: Intel ARC targets are only supported on amd64 (got: $TARGETARCH). Use a *-cpu target on arm64." >&2; \
        exit 1; \
    fi
# Install oneAPI dependencies
RUN pip3 install dpcpp-cpp-rt==2024.0 mkl-dpcpp==2024.0
# Install libuv required by Intel-patched torch
# !!! Fails to build (stale repo) !!!
# RUN pip3 install pyuv
# Install pytorch for ARC
RUN pip3 install torch==2.1.0a0 intel-extension-for-pytorch==2.1.10+xpu \
    --extra-index-url https://pytorch-extension.intel.com/release-whl/stable/xpu/us/
# Install oobabooga/textgen
RUN pip3 install -r /app/requirements/full/requirements_cpu_only.txt

# Extended
FROM app_arc AS app_arc_x
RUN chmod +x /scripts/build_extensions.sh && \
    /scripts/build_extensions.sh


# CPU [Everyone can join in, as long as they have the patience.]
# Dedicated arm64 builder for llama_cpp_binaries (only executed when TARGETARCH=arm64)
FROM app_base AS llama_cpp_arm64
ARG LLAMA_CPP_WHEEL_URL
ARG LLAMA_CPP_BINARIES_REF
ARG LLAMA_CPP_BUILD_JOBS
ARG LLAMA_CPP_CMAKE_ARGS
RUN /scripts/build_llama_cpp_arm64.sh

# Base (amd64)
FROM app_base AS app_cpu_amd64
# Install pytorch for CPU
RUN pip3 install --no-cache-dir torch==2.9.1 --index-url https://download.pytorch.org/whl/cpu
# Install oobabooga/textgen
RUN pip3 install --no-cache-dir -r /app/requirements/full/requirements_cpu_only.txt

# Base (arm64 / Raspberry Pi 4)
FROM app_base AS app_cpu_arm64
ARG ARM64_MODE
COPY --from=llama_cpp_arm64 /wheels /tmp/llama_cpp_wheels
RUN /scripts/install_cpu_arm64.sh

# Base
FROM app_cpu_${TARGETARCH} AS app_cpu

# Extended
FROM app_cpu AS app_cpu_x
ARG TARGETARCH
ARG ARM64_EXTENSIONS
# Install extensions
RUN chmod +x /scripts/build_extensions.sh && \
    if [ "$TARGETARCH" = "arm64" ]; then \
        EXTENSIONS_ALLOWLIST="$ARM64_EXTENSIONS" /scripts/build_extensions.sh; \
    else \
        /scripts/build_extensions.sh; \
    fi

# Extended with latest Transformers
FROM app_cpu_x AS app_cpu_x_transformers
ARG TARGETARCH
ARG ARM64_MODE
# Install extensions
RUN if [ "$TARGETARCH" = "arm64" ] && [ "$ARM64_MODE" != "full" ]; then \
        echo "ERROR: transformers-cpu on arm64 requires --build-arg ARM64_MODE=full" >&2; \
        exit 1; \
    fi && \
    pip3 install --no-cache-dir --upgrade transformers

# APPLE [Not possible. Open up your graphics acceleration API, Apple!]


######################
### RUNTIME IMAGES ###
######################

# COMMON
FROM ubuntu:22.04 AS run_base
ARG TARGETARCH
ARG INSTALL_RUNTIME_DEV
ENV DEBIAN_FRONTEND=noninteractive
# Runtime pre-reqs
RUN apt-get update && apt-get install -y software-properties-common \
    && add-apt-repository -y ppa:deadsnakes/ppa
# Extension dependencies
# (slim on arm64 by default; includes dev/ffmpeg on amd64)
RUN set -eu; \
    apt-get update; \
    EXTRA_PKGS=""; \
    if [ "$INSTALL_RUNTIME_DEV" = "true" ] || { [ "$INSTALL_RUNTIME_DEV" = "auto" ] && [ "$TARGETARCH" != "arm64" ]; }; then \
        EXTRA_PKGS="python3.13-dev build-essential ffmpeg"; \
    fi; \
    apt-get install -y \
        python3.13 python3.13-venv git libgomp1 libatomic1 libcurl4 $EXTRA_PKGS && \
    rm -rf /var/lib/apt/lists/*
# Copy app and src
COPY --from=app_base /app /app
COPY --from=app_base /src /src
# Instantiate venv and pre-activate
ENV VIRTUAL_ENV=/venv
ENV PATH="$VIRTUAL_ENV/bin:$PATH"
# Finalise app setup
WORKDIR /app
EXPOSE 7860
EXPOSE 5000
EXPOSE 5005
# Required for Python print statements to appear in logs
ENV PYTHONUNBUFFERED=1
# Force variant layers to sync cache by setting --build-arg BUILD_DATE
ARG BUILD_DATE
ENV BUILD_DATE=$BUILD_DATE
RUN echo "$BUILD_DATE" > /build_date.txt
ARG VERSION_TAG
ENV VERSION_TAG=$VERSION_TAG
RUN echo "$VERSION_TAG" > /version_tag.txt
# Copy and enable all scripts
COPY ./scripts /scripts
RUN chmod +x /scripts/*
# Run
ENTRYPOINT ["/scripts/docker-entrypoint.sh"]


# NVIDIA-CUDA
# Base
FROM run_base AS base-nvidia
# Copy venv
COPY --from=app_nvidia $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN echo "Nvidia Base" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended
FROM run_base AS default-nvidia
# Copy venv
COPY --from=app_nvidia_x $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN echo "Nvidia Extended" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended with latest Transformers
FROM run_base AS transformers-nvidia
# Copy venv
COPY --from=app_nvidia_x_transformers $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN echo "Nvidia Extended with latest Transformers" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]


# ROCM
# Base
FROM run_base AS base-rocm
# Copy venv
COPY --from=app_rocm $VIRTUAL_ENV $VIRTUAL_ENV
# Additional dependencies
RUN apt install -y libvulkan1
# Variant parameters
RUN echo "ROCM Base" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended
FROM run_base AS default-rocm
# Copy venv
COPY --from=app_rocm_x $VIRTUAL_ENV $VIRTUAL_ENV
# Additional dependencies
RUN apt install -y libvulkan1
# Variant parameters
RUN echo "ROCM Extended" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]


# ARC
# Base
FROM run_base AS base-arc
# Copy venv
COPY --from=app_arc $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN echo "ARC Base" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended
FROM run_base AS default-arc
# Copy venv
COPY --from=app_arc_x $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN echo "ARC Extended" > /variant.txt
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]


# CPU
# Base
FROM run_base AS base-cpu
ARG TARGETARCH
ARG ARM64_MODE
# Copy venv
COPY --from=app_cpu $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        echo "CPU Base ($TARGETARCH / $ARM64_MODE)" > /variant.txt; \
    else \
        echo "CPU Base ($TARGETARCH)" > /variant.txt; \
    fi
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended
FROM run_base AS default-cpu
ARG TARGETARCH
ARG ARM64_MODE
# Copy venv
COPY --from=app_cpu_x $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        echo "CPU Extended ($TARGETARCH / $ARM64_MODE)" > /variant.txt; \
    else \
        echo "CPU Extended ($TARGETARCH)" > /variant.txt; \
    fi
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]

# Extended with latest Transformers
FROM run_base AS transformers-cpu
ARG TARGETARCH
ARG ARM64_MODE
# Copy venv
COPY --from=app_cpu_x_transformers $VIRTUAL_ENV $VIRTUAL_ENV
# Variant parameters
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        echo "CPU Extended with latest Transformers ($TARGETARCH / $ARM64_MODE)" > /variant.txt; \
    else \
        echo "CPU Extended with latest Transformers ($TARGETARCH)" > /variant.txt; \
    fi
ENV EXTRA_LAUNCH_ARGS=""
CMD ["python3.13", "/app/server.py"]
