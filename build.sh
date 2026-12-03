#!/bin/bash
# Build the container rootfs for one or more architectures.
#
# Usage: ./build.sh [arm64|amd64 ...]    (default: arm64 and amd64)
#
# This is the single entry point: it runs build-components.sh, build-curl.sh
# and build-rootfs.sh for every requested architecture.
set -e

WORKDIR=$(cd "$(dirname "$0")" && pwd)
cd "${WORKDIR}"

ARCHES=${*:-"arm64 amd64"}

for arch in ${ARCHES}; do
    echo "===== ${arch} ====="
    ./build-components.sh "${arch}"
    ./build-curl.sh "${arch}"
    ./build-rootfs.sh "${arch}"
done

echo "rootfs ready: $(for arch in ${ARCHES}; do printf 'rootfs-%s ' "${arch}"; done)"
