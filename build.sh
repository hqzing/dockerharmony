#!/bin/bash
# Build the container rootfs without GN or a full OpenHarmony source checkout.
# Usage: ./build.sh [arm64|amd64|riscv64|loong64 ...]
set -euo pipefail

WORKDIR=$(cd "$(dirname "$0")" && pwd)
cd "${WORKDIR}"
ARCHES=${*:-"arm64 amd64 riscv64 loong64"}

./scripts/fetch-sources.sh
for arch in ${ARCHES}; do
    echo "===== ${arch} ====="
    ./scripts/build-musl.sh "${arch}"
    ./scripts/build-components.sh "${arch}"
    ./scripts/build-curl.sh "${arch}"
    ./scripts/build-rootfs.sh "${arch}"
done

echo "rootfs ready: $(for arch in ${ARCHES}; do printf 'rootfs-%s ' "${arch}"; done)"
