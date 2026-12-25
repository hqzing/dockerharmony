#!/bin/bash
# Map Docker/OCI architecture names to OpenHarmony toolchain settings.

case "${1:-}" in
    arm64)
        ARCH=arm64
        MUSL_ARCH=aarch64
        TRIPLE=aarch64-linux-ohos
        OPENSSL_TARGET=linux-aarch64
        CURL_HOST=aarch64-linux
        UAPI_ASM=asm-arm64
        MUSL_DEFINES=-DMUSL_AARCH64_ARCH
        TARGET_CFLAGS=
        ;;
    amd64)
        ARCH=amd64
        MUSL_ARCH=x86_64
        TRIPLE=x86_64-linux-ohos
        OPENSSL_TARGET=linux-x86_64
        CURL_HOST=x86_64-linux
        UAPI_ASM=asm-arm64
        MUSL_DEFINES=-DMUSL_X86_64_ARCH
        TARGET_CFLAGS=
        ;;
    riscv64)
        ARCH=riscv64
        MUSL_ARCH=riscv64
        TRIPLE=riscv64-linux-ohos
        OPENSSL_TARGET=linux64-riscv64
        CURL_HOST=riscv64-linux
        UAPI_ASM=asm-riscv
        MUSL_DEFINES=
        TARGET_CFLAGS="-march=rv64imafdc -mabi=lp64d"
        ;;
    loong64)
        ARCH=loong64
        MUSL_ARCH=loongarch64
        TRIPLE=loongarch64-linux-ohos
        OPENSSL_TARGET=linux64-loongarch64
        CURL_HOST=loongarch64-linux
        UAPI_ASM=asm-loongarch
        MUSL_DEFINES=
        TARGET_CFLAGS=
        ;;
    *)
        echo "usage: source scripts/arch.sh <arm64|amd64|riscv64|loong64>" >&2
        return 1 2>/dev/null || exit 1
        ;;
esac
