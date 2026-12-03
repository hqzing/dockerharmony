#!/bin/bash
# Map the public (Docker/OCI) architecture name to the OpenHarmony build settings.
#
#   public name | OHOS target_cpu | toolchain triple    | product
#   ------------+-----------------+---------------------+------------------------
#   arm64       | arm64           | aarch64-linux-ohos  | dockerharmony_arm64
#   amd64       | x86_64          | x86_64-linux-ohos   | dockerharmony_x86_64
#
# Usage: source arch.sh <arm64|amd64>

case "${1:-}" in
    arm64)
        ARCH=arm64
        OHOS_CPU=arm64
        MUSL_ARCH=aarch64
        TRIPLE=aarch64-linux-ohos
        BOARD=rk3568
        PRODUCT=dockerharmony_arm64
        SDK_CLANG=aarch64-unknown-linux-ohos-clang
        OPENSSL_TARGET=linux-aarch64
        CURL_HOST=aarch64-linux
        ;;
    amd64)
        ARCH=amd64
        OHOS_CPU=x86_64
        MUSL_ARCH=x86_64
        TRIPLE=x86_64-linux-ohos
        BOARD=x86_64_virt
        PRODUCT=dockerharmony_x86_64
        SDK_CLANG=x86_64-unknown-linux-ohos-clang
        OPENSSL_TARGET=linux-x86_64
        CURL_HOST=x86_64-linux
        ;;
    *)
        echo "usage: source arch.sh <arm64|amd64>" >&2
        return 1 2>/dev/null || exit 1
        ;;
esac
