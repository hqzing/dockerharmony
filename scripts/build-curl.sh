#!/bin/bash
set -euo pipefail

WORKDIR=$(cd "$(dirname "$0")/.." && pwd)
cd "${WORKDIR}"
ARCH_ARG=${1:-}
[ -n "${ARCH_ARG}" ] || { echo "usage: $0 <arm64|amd64|riscv64|loong64>" >&2; exit 1; }
source ./scripts/common.sh
source ./scripts/arch.sh "${ARCH_ARG}"

SYSROOT=${WORKDIR}/.build/sysroot/${ARCH}
BUILD_DIR=${WORKDIR}/.build/curl/${ARCH}
OPENSSL_PREFIX=${WORKDIR}/.build/components/${ARCH}/openssl
ZLIB_PREFIX=${WORKDIR}/.build/components/${ARCH}/zlib
CURL_PREFIX=${WORKDIR}/curl-${CURL_VERSION}-ohos-${ARCH}
JOBS=${JOBS:-$(nproc)}

export CC="${LLVM_BIN}/clang --target=${TRIPLE} --sysroot=${SYSROOT} ${TARGET_CFLAGS} -D__MUSL__"
export CXX="${LLVM_BIN}/clang++ --target=${TRIPLE} --sysroot=${SYSROOT} ${TARGET_CFLAGS} -D__MUSL__"
export LD=${LLVM_BIN}/ld.lld
export AR=${LLVM_BIN}/llvm-ar
export AS=${LLVM_BIN}/llvm-as
export NM=${LLVM_BIN}/llvm-nm
export OBJCOPY=${LLVM_BIN}/llvm-objcopy
export OBJDUMP=${LLVM_BIN}/llvm-objdump
export RANLIB=${LLVM_BIN}/llvm-ranlib
export STRIP=${LLVM_BIN}/llvm-strip

mkdir -p "${BUILD_DIR}" "${DOWNLOAD_DIR}"
download_source() {
    local url=$1 filename=$2 sha256=${3:-}
    if [ ! -f "${DOWNLOAD_DIR}/${filename}" ]; then
        curl -fL --retry 3 -o "${DOWNLOAD_DIR}/${filename}.tmp" "${url}"
        mv "${DOWNLOAD_DIR}/${filename}.tmp" "${DOWNLOAD_DIR}/${filename}"
    fi
    if [ -n "${sha256}" ]; then
        echo "${sha256}  ${DOWNLOAD_DIR}/${filename}" | sha256sum -c -
    fi
}

download_source "https://curl.se/download/curl-${CURL_VERSION}.tar.gz" "curl-${CURL_VERSION}.tar.gz" 879678355aba249bff88332d297dae28c606dbd435720faa52d166c2abf15ef4

for REQUIRED in \
    "${OPENSSL_PREFIX}/lib/libssl.so.3" \
    "${OPENSSL_PREFIX}/lib/libcrypto.so.3" \
    "${ZLIB_PREFIX}/lib/libshared_libz.z.so" \
    "${ZLIB_PREFIX}/lib/libz.a" \
    "${ZLIB_PREFIX}/include/zlib.h"; do
    if [ ! -f "${REQUIRED}" ]; then
        echo "missing ${REQUIRED}; run ./scripts/build-components.sh ${ARCH_ARG} first" >&2
        exit 1
    fi
done

rm -rf "${BUILD_DIR}/curl-${CURL_VERSION}" "${CURL_PREFIX}"

tar -xzf "${DOWNLOAD_DIR}/curl-${CURL_VERSION}.tar.gz" -C "${BUILD_DIR}"
cd "${BUILD_DIR}/curl-${CURL_VERSION}"
./configure \
    --host="${CURL_HOST}" \
    --prefix="${CURL_PREFIX}" \
    --enable-static \
    --disable-shared \
    --with-openssl="${OPENSSL_PREFIX}" \
    --with-zlib="${ZLIB_PREFIX}" \
    --with-ca-bundle=/etc/ssl/certs/cacert.pem \
    --with-ca-path=/etc/ssl/certs \
    --without-libpsl \
    CPPFLAGS="-D_GNU_SOURCE" \
    LDFLAGS="-Wl,-rpath-link,${OPENSSL_PREFIX}/lib -Wl,-rpath-link,${ZLIB_PREFIX}/lib"
make -j"${JOBS}"
make install
