#!/bin/bash

# Specify the directory containing the top-level folders
directory="/app/extensions"
allowlist="${EXTENSIONS_ALLOWLIST:-}"
skiplist="${EXTENSIONS_SKIPLIST:-}"

is_in_list() {
    local target="$1"
    local list="$2"
    for item in $list; do
        if [ "$item" = "$target" ]; then
            return 0
        fi
    done
    return 1
}

install_extension() {
    local folder="$1"
    local strict="$2"
    if [ -d "$folder" ]; then
        # Change directory to the current folder
        cd "$folder"

        # Check if requirements.txt file exists
        if [ -f "requirements.txt" ]; then
            echo "Installing requirements in $folder..."
            if [ "$strict" = "true" ]; then
                pip3 install --no-cache-dir -r requirements.txt || exit 1
            else
                pip3 install --no-cache-dir -r requirements.txt || \
                    echo "WARNING: Failed to install requirements for $folder; continuing..."
            fi
            echo "Requirements installed in $folder"
        else
            echo "Skipping $folder: requirements.txt not found"
        fi

        # Change back to the original directory
        cd "$directory"
    else
        echo "Skipping $folder: directory not found"
    fi
}

if [ "${EXTENSIONS_ALLOWLIST+set}" = "set" ]; then
    if [ -n "${allowlist// /}" ]; then
        echo "Installing allowlisted extensions: $allowlist"
        for ext in $allowlist; do
            install_extension "$directory/$ext" "true"
        done
    else
        echo "EXTENSIONS_ALLOWLIST is empty; skipping all extension installs."
    fi
else
    # Iterate over the top-level folders
    for folder in "$directory"/*; do
        if [ -d "$folder" ]; then
            ext_name="$(basename "$folder")"
            if [ -n "${skiplist// /}" ] && is_in_list "$ext_name" "$skiplist"; then
                echo "Skipping $folder: in EXTENSIONS_SKIPLIST"
                continue
            fi
            install_extension "$folder" "false"
        fi
    done
fi
