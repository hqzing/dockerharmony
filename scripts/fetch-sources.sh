#!/bin/bash
set -euo pipefail

WORKDIR=$(cd "$(dirname "$0")/.." && pwd)
cd "${WORKDIR}"
source ./scripts/common.sh

fetch_repo() {
    local repo=$1 revision=$2 destination=$3 sparse_path=${4:-}
    if [ -d "${destination}/.git" ] && [ "$(git -C "${destination}" rev-parse HEAD)" = "${revision}" ]; then
        return
    fi
    if [ -d "${destination}" ] && [ ! -d "${destination}/.git" ] && [ -n "$(ls -A "${destination}")" ]; then
        return
    fi
    rm -rf "${destination}"
    mkdir -p "${destination}"
    git -C "${destination}" init -q
    git -C "${destination}" remote add origin "https://atomgit.com/openharmony/${repo}.git"
    if [ -n "${sparse_path}" ]; then
        git -C "${destination}" sparse-checkout init --cone
        git -C "${destination}" sparse-checkout set "${sparse_path}"
    fi
    git -C "${destination}" fetch -q --depth 1 --filter=blob:none origin "${revision}"
    git -C "${destination}" checkout -q --detach FETCH_HEAD
}

fetch_repo third_party_musl 415a7e7e24c2e1a97ca1cc4c4122f3b12a032cee "${OHOS_ROOT}/third_party/musl"
fetch_repo third_party_toybox 6e7d558fe7bfb55880073e36f18b7d8f9e31ea16 "${OHOS_ROOT}/third_party/toybox"
fetch_repo third_party_mksh d05184eaab44fc58927237f49ad69345edbb2478 "${OHOS_ROOT}/third_party/mksh"
fetch_repo third_party_openssl 5a0e3355ad86cafa0bb9d1076b2af95640ebb274 "${OHOS_ROOT}/third_party/openssl"
fetch_repo third_party_zlib 0bbf6b04fd307f141f82f6ff0d83e132adfbbf83 "${OHOS_ROOT}/third_party/zlib"
fetch_repo third_party_FreeBSD 74f769337b059bc4ee13123e7ce159b8b7447e71 "${OHOS_ROOT}/third_party/FreeBSD"
fetch_repo third_party_optimized_routines a52a7d4792ef1618a854271e2421e2ab66d24f99 "${OHOS_ROOT}/third_party/optimized-routines"
fetch_repo startup_init e4851e3d61d1032bcbef08151c471d7ab769011f "${OHOS_ROOT}/base/startup/init"
fetch_repo kernel_linux_patches 083cce1466a7e4dc5e365bbc095b379fa50908f1 "${OHOS_ROOT}/kernel/linux/patches" linux-5.10/prebuilts/usr/include

mkdir -p "${DOWNLOAD_DIR}"
download() {
    local url=$1 sha256=$2 filename=${3##*/}
    if [ ! -f "${DOWNLOAD_DIR}/${filename}" ]; then
        curl -fL --retry 3 -o "${DOWNLOAD_DIR}/${filename}.tmp" "$1"
        mv "${DOWNLOAD_DIR}/${filename}.tmp" "${DOWNLOAD_DIR}/${filename}"
    fi
    echo "${sha256}  ${DOWNLOAD_DIR}/${filename}" | sha256sum -c -
}

CLANG_ARCHIVE=clang_linux-x86_64-3f002d-20260617.tar.gz
if [ ! -x "${LLVM_BIN}/clang" ]; then
    download "https://repo.huaweicloud.com/openharmony/compiler/clang/15.0.4-3f002d_sp1/linux/${CLANG_ARCHIVE}" c145541d4ba1be88c6f94f96707a1a8d84f93e3c7e447e3d8adc8581ddbf2169 "${CLANG_ARCHIVE}"
    rm -rf "${LLVM_DIR}"
    mkdir -p "${LLVM_DIR}"
    tar -xzf "${DOWNLOAD_DIR}/${CLANG_ARCHIVE}" -C "${LLVM_DIR}" --strip-components=1
fi

LIBCXX_ARCHIVE=libcxx-ndk_linux-x86_64-3f002d-20260617.tar.gz
if [ ! -d "${TOOLCHAIN_ROOT}/libcxx-ndk" ]; then
    download "https://repo.huaweicloud.com/openharmony/compiler/clang/15.0.4-3f002d_sp1/linux/${LIBCXX_ARCHIVE}" d86b60af3aba966fe29accf6172419f730a42942199133ea61c8352c79275d74 "${LIBCXX_ARCHIVE}"
    rm -rf "${TOOLCHAIN_ROOT}/libcxx-ndk"
    mkdir -p "${TOOLCHAIN_ROOT}/libcxx-ndk"
    tar -xzf "${DOWNLOAD_DIR}/${LIBCXX_ARCHIVE}" -C "${TOOLCHAIN_ROOT}/libcxx-ndk" --strip-components=1
fi
