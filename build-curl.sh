#!/bin/bash
# Build curl (static libcurl, dynamic libc/openssl/zlib) for the container image.
#
# Usage: ./build-curl.sh <arm64|amd64>
#
# The OHOS public SDK and the source tarballs are shared between architectures;
# only the per-architecture build tree is recreated.
set -e

WORKDIR=$(cd "$(dirname "$0")" && pwd)
cd "${WORKDIR}"

ARCH_ARG=${1:-}
if [ -z "${ARCH_ARG}" ]; then
    echo "usage: $0 <arm64|amd64>" >&2
    exit 1
fi
source ./common.sh
source ./arch.sh "${ARCH_ARG}"

BUILD_DIR=${WORKDIR}/.build/${ARCH}
SDK_ROOT=${WORKDIR}/.build/ohos-sdk
SDK_TARBALL=${WORKDIR}/ohos-sdk-windows_linux-public.tar.gz
SDK_URL=https://repo.huaweicloud.com/openharmony/os/${OHOS_VERSION}/ohos-sdk-windows_linux-public.tar.gz

# --- ohos-sdk (shared by both architectures) ---
if [ ! -x "${SDK_ROOT}/ohos-sdk/linux/native/llvm/bin/${SDK_CLANG}" ]; then
    rm -rf "${SDK_ROOT}"
    mkdir -p "${SDK_ROOT}"
    if [ ! -f "${SDK_TARBALL}" ]; then
        aria2c -s 16 -x 16 -k 1M -d "${WORKDIR}" -o "$(basename "${SDK_TARBALL}")" "${SDK_URL}"
    fi
    tar -zxf "${SDK_TARBALL}" -C "${SDK_ROOT}"
    ( cd "${SDK_ROOT}/ohos-sdk/linux" && unzip -q native-*.zip )
fi
SDK_NATIVE=${SDK_ROOT}/ohos-sdk/linux/native

# --- toolchain ---
LLVM_BIN=${SDK_NATIVE}/llvm/bin
export CC=$LLVM_BIN/${SDK_CLANG}
export CXX=$LLVM_BIN/${SDK_CLANG}++
export LD=$LLVM_BIN/ld.lld
export AR=$LLVM_BIN/llvm-ar
export AS=$LLVM_BIN/llvm-as
export NM=$LLVM_BIN/llvm-nm
export OBJCOPY=$LLVM_BIN/llvm-objcopy
export OBJDUMP=$LLVM_BIN/llvm-objdump
export RANLIB=$LLVM_BIN/llvm-ranlib
export STRIP=$LLVM_BIN/llvm-strip

OPENSSL_PREFIX=${BUILD_DIR}/openssl-3.0.9-ohos-${ARCH}
ZLIB_PREFIX=${BUILD_DIR}/zlib-1.3.1-ohos-${ARCH}
CURL_PREFIX=${WORKDIR}/curl-8.8.0-ohos-${ARCH}

mkdir -p "${BUILD_DIR}"

# --- openssl ---
if [ ! -f "${WORKDIR}/openssl-3.0.9.tar.gz" ]; then
    curl -fL -o "${WORKDIR}/openssl-3.0.9.tar.gz" \
        https://github.com/openssl/openssl/releases/download/openssl-3.0.9/openssl-3.0.9.tar.gz
fi
cd "${BUILD_DIR}"
[ -d openssl-3.0.9 ] || tar -zxf "${WORKDIR}/openssl-3.0.9.tar.gz"
cd openssl-3.0.9
./Configure --prefix=${OPENSSL_PREFIX} ${OPENSSL_TARGET}
make -j$(nproc)
make install_sw
cd ..

# --- zlib ---
if [ ! -f "${WORKDIR}/zlib-1.3.1.tar.gz" ]; then
    curl -fL -o "${WORKDIR}/zlib-1.3.1.tar.gz" \
        https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz
fi
[ -d zlib-1.3.1 ] || tar -zxf "${WORKDIR}/zlib-1.3.1.tar.gz"
cd zlib-1.3.1
./configure --prefix=${ZLIB_PREFIX}
make -j$(nproc)
make install
cd ..

# --- curl ---
if [ ! -f "${WORKDIR}/curl-8.8.0.tar.gz" ]; then
    curl -fL -o "${WORKDIR}/curl-8.8.0.tar.gz" https://curl.se/download/curl-8.8.0.tar.gz
fi
[ -d curl-8.8.0 ] || tar -zxf "${WORKDIR}/curl-8.8.0.tar.gz"
cd curl-8.8.0
./configure \
    --host=${CURL_HOST} \
    --prefix=${CURL_PREFIX} \
    --enable-static \
    --disable-shared \
    --with-openssl=${OPENSSL_PREFIX} \
    --with-zlib=${ZLIB_PREFIX} \
    --with-ca-bundle=/etc/ssl/certs/cacert.pem \
    --with-ca-path=/etc/ssl/certs \
    CPPFLAGS="-D_GNU_SOURCE"
make -j$(nproc)
make install
cd ..

# Keep the tarballs and the SDK for the other architecture, drop this arch's tree.
rm -rf "${BUILD_DIR}"

echo "curl ready: ${CURL_PREFIX}/bin/curl"
