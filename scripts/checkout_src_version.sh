#!/bin/bash

set -ex

# Get current directory
cur_dir=$(pwd)
src_dir="/src"

# Strip accidental surrounding quotes from VERSION_TAG
version_tag="${VERSION_TAG:-}"
version_tag="${version_tag%\"}"
version_tag="${version_tag#\"}"
version_tag="${version_tag%\'}"
version_tag="${version_tag#\'}"

# Go to source code
cd "$src_dir"

# If the version number is not an empty string
if [ -n "$version_tag" ]; then
  # If NOT the tag is "nightly"...
  if [ "$version_tag" != "nightly" ]; then
    # Use the version number as a tag to checkout
    git checkout -b "$version_tag" "$version_tag"
  fi
fi

# Go back to the original directory
cd "$cur_dir"
