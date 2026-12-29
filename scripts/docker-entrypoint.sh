#!/bin/bash

# Generate default configs if empty
if [ -d /src/user_data ]; then
  if [ -z "$(ls /app/user_data 2>/dev/null)" ]; then
    echo "*** Initialising /app/user_data ***"
    cp -ar /src/user_data/. /app/user_data/
  else
    for src_file in /src/user_data/*; do
      if [ -f "$src_file" ] && [ ! -e "/app/user_data/$(basename "$src_file")" ]; then
        cp -a "$src_file" /app/user_data/
      fi
    done
  fi
fi
CONFIG_DIRECTORIES=("characters" "grammars" "image_models" "instruction-templates" "loras" "mmproj" "models" "presets" "tools" "training/datasets" "users")
for config_dir in "${CONFIG_DIRECTORIES[@]}"; do
  mkdir -p "/app/user_data/$config_dir"
  if [ -z "$(ls "/app/user_data/$config_dir" 2>/dev/null)" ]; then
    if [ -d "/src/user_data/$config_dir" ] && [ -n "$(ls -A "/src/user_data/$config_dir" 2>/dev/null)" ]; then
      echo "*** Initialising config for: '$config_dir' ***"
      cp -ar "/src/user_data/$config_dir"/. "/app/user_data/$config_dir"/
    fi
  fi
done
if [ "${SKIP_CHOWN:-false}" != "true" ]; then
  find /app/user_data \( ! -uid 1000 -o ! -gid 1000 \) -exec chown 1000:1000 {} + 2>/dev/null || true  # Not ideal... but convenient.
fi

# Populate extension folders if empty
EXTENSIONS_SRC="/src/extensions"
if [ -d "$EXTENSIONS_SRC" ]; then
  EXTENSIONS_DEFAULT=($(find "$EXTENSIONS_SRC" -mindepth 1 -maxdepth 1 -type d -exec basename {} \;))
  for extension_dir in "${EXTENSIONS_DEFAULT[@]}"; do
    if [ -z "$(ls "/app/extensions/$extension_dir" 2>/dev/null)" ]; then
      echo "*** Initialising extension: '$extension_dir' ***"
      mkdir -p "/app/extensions/$extension_dir"
      cp -ar "$EXTENSIONS_SRC/$extension_dir"/. "/app/extensions/$extension_dir"/
    fi
  done
  if [ "${SKIP_CHOWN:-false}" != "true" ]; then
    find /app/extensions \( ! -uid 1000 -o ! -gid 1000 \) -exec chown 1000:1000 {} + 2>/dev/null || true  # Not ideal... but convenient.
  fi
fi

# Runtime extension build
if [[ -n "$BUILD_EXTENSIONS_LIVE" ]]; then
  eval "live_extensions=($BUILD_EXTENSIONS_LIVE)"
  . /scripts/extensions_runtime_rebuild.sh "${live_extensions[@]}"
fi

# Print variant
VARIANT=$(cat /variant.txt)
VERSION_TAG_STR=$(cat /version_tag.txt)
echo "=== Running text-generation-webui variant: '$VARIANT' $VERSION_TAG_STR ===" 

# Print version freshness
if [ "${SKIP_UPDATE_CHECK:-false}" != "true" ]; then
  cur_dir=$(pwd)
  src_dir="/src"
  cd $src_dir
  git fetch origin >/dev/null 2>&1
  if [ $? -ne 0 ]; then
    # An error occurred
    COMMITS_BEHIND="UNKNOWN"
  else
    # The command executed successfully
    COMMITS_BEHIND=$(git rev-list HEAD..origin/main --count 2>/dev/null || echo "UNKNOWN")
  fi
  echo "=== (This version is $COMMITS_BEHIND commits behind origin main) ===" 
  cd $cur_dir
fi

# Print build date
BUILD_DATE=$(cat /build_date.txt)
echo "=== Image build date: $BUILD_DATE ===" 

# Assemble CMD and extra launch args
extra_args_raw="${EXTRA_LAUNCH_ARGS:-}"
if [[ "$extra_args_raw" =~ ^\"[^\"]*\"$ ]]; then
  extra_args_raw="${extra_args_raw#\"}"
  extra_args_raw="${extra_args_raw%\"}"
elif [[ "$extra_args_raw" =~ ^\'[^\']*\'$ ]]; then
  extra_args_raw="${extra_args_raw#\'}"
  extra_args_raw="${extra_args_raw%\'}"
fi
eval "extra_launch_args=($extra_args_raw)"
LAUNCHER=("$@" "${extra_launch_args[@]}")

# Launch the server with ${CMD[@]} + ${EXTRA_LAUNCH_ARGS[@]}
exec "${LAUNCHER[@]}"
