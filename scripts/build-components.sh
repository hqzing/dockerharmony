#!/bin/bash
set -euo pipefail

WORKDIR=$(cd "$(dirname "$0")/.." && pwd)
cd "${WORKDIR}"
ARCH_ARG=${1:-}
[ -n "${ARCH_ARG}" ] || { echo "usage: $0 <arm64|amd64|riscv64|loong64>" >&2; exit 1; }
source ./scripts/common.sh
source ./scripts/arch.sh "${ARCH_ARG}"

SYSROOT=${WORKDIR}/.build/sysroot/${ARCH}
BUILD_DIR=${WORKDIR}/.build/components/${ARCH}
OPENSSL_PREFIX=${BUILD_DIR}/openssl
ZLIB_PREFIX=${BUILD_DIR}/zlib
TOYBOX_BUILD=${WORKDIR}/.build/toybox/${ARCH}
MKSH_BUILD=${WORKDIR}/.build/mksh/${ARCH}
WRAPPER_DIR=${WORKDIR}/.build/toolchains
WRAPPER=${WRAPPER_DIR}/${ARCH}-clang
JOBS=${JOBS:-$(nproc)}

mkdir -p "${BUILD_DIR}"
rm -rf "${BUILD_DIR}/openssl-${OPENSSL_VERSION}" "${BUILD_DIR}/zlib-${ZLIB_VERSION}" \
    "${OPENSSL_PREFIX}" "${ZLIB_PREFIX}" "${BUILD_DIR}/zlib-objects" "${BUILD_DIR}/libz.a"
(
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

    cp -a "${OHOS_ROOT}/third_party/openssl" "${BUILD_DIR}/openssl-${OPENSSL_VERSION}"
    cd "${BUILD_DIR}/openssl-${OPENSSL_VERSION}"
    ./Configure --prefix="${OPENSSL_PREFIX}" --openssldir=/etc/ssl --libdir=lib --shared no-module no-tests "${OPENSSL_TARGET}"
    make -j"${JOBS}"
    make install_sw

    cp -a "${OHOS_ROOT}/third_party/zlib" "${BUILD_DIR}/zlib-${ZLIB_VERSION}"
    ZLIB_SOURCE=${BUILD_DIR}/zlib-${ZLIB_VERSION}
    make -j"${JOBS}" -f "${WORKDIR}/build-helpers/archive.mk" \
        SOURCE_ROOT="${ZLIB_SOURCE}" SOURCE_LIST="${WORKDIR}/build-helpers/zlib.sources" \
        OBJ_DIR="${BUILD_DIR}/zlib-objects" OUTPUT="${BUILD_DIR}/libz.a" \
        CC="${LLVM_BIN}/clang" AR="${LLVM_BIN}/llvm-ar" \
        CFLAGS="--target=${TRIPLE} ${TARGET_CFLAGS} --sysroot=${SYSROOT} -O2 -fPIC" \
        CPPFLAGS="-I${ZLIB_SOURCE} -I${ZLIB_SOURCE}/contrib/minizip"
    mkdir -p "${ZLIB_PREFIX}/lib" "${ZLIB_PREFIX}/include"
    cp "${BUILD_DIR}/libz.a" "${ZLIB_PREFIX}/lib/"
    mapfile -t ZLIB_OBJECTS < <(find "${BUILD_DIR}/zlib-objects" -name '*.o')
    "${LLVM_BIN}/clang" --target="${TRIPLE}" ${TARGET_CFLAGS} --sysroot="${SYSROOT}" \
        -shared -Wl,-soname,libshared_libz.z.so \
        -o "${ZLIB_PREFIX}/lib/libshared_libz.z.so" "${ZLIB_OBJECTS[@]}"
    ln -sf libshared_libz.z.so "${ZLIB_PREFIX}/lib/libz.so"
    cp "${ZLIB_SOURCE}/zlib.h" "${ZLIB_SOURCE}/zconf.h" "${ZLIB_PREFIX}/include/"
)

mkdir -p "${WRAPPER_DIR}"
cat > "${WRAPPER}" <<EOF
#!/bin/sh
exec ${LLVM_BIN}/clang --target=${TRIPLE} --sysroot=${SYSROOT} ${TARGET_CFLAGS} -D_DEFAULT_SOURCE -D_GNU_SOURCE -DTOYBOX_OH_ADAPT -DTOYBOX_EXTENDED_CMD "\$@"
EOF
chmod +x "${WRAPPER}"

mkdir -p "$(dirname "${TOYBOX_BUILD}")"
rm -rf "${TOYBOX_BUILD}" "${MKSH_BUILD}"
cp -a "${OHOS_ROOT}/third_party/toybox" "${TOYBOX_BUILD}"
cd "${TOYBOX_BUILD}"
patch -p1 < "${WORKDIR}/patches/toybox-direct-build.patch"
python3 "${WORKDIR}/build-helpers/toybox_config.py" "${TOYBOX_BUILD}"
make silentoldconfig HOSTCC=cc
make -j"${JOBS}" CPUS="${JOBS}" HOSTCC=cc \
    CC="${WRAPPER}" STRIP="${LLVM_BIN}/llvm-strip" \
    CFLAGS="-I${ZLIB_PREFIX}/include -D_DEFAULT_SOURCE -D_GNU_SOURCE -DTOYBOX_OH_ADAPT -DTOYBOX_EXTENDED_CMD -fPIE -funsigned-char -Wno-unused-function -Wno-misleading-indentation -Wno-string-plus-int -Wno-tautological-constant-compare -Wno-string-conversion -Wno-unused-but-set-variable -Wno-incompatible-pointer-types -Wno-implicit-function-declaration -Wno-int-conversion" \
    LDFLAGS="-pie -Wl,-z,relro,-z,now,-z,noexecstack -L${ZLIB_PREFIX}/lib -Wl,-rpath-link,${ZLIB_PREFIX}/lib"

mkdir -p "${MKSH_BUILD}"
cd "${MKSH_BUILD}"
env TARGET_OS=Linux \
    CC="${LLVM_BIN}/clang --target=${TRIPLE} --sysroot=${SYSROOT} ${TARGET_CFLAGS}" \
    CPPFLAGS="-DMKSH_OH_ADAPT -DMKSH_ASSUME_UTF8 -DMKSH_DONT_EMIT_IDSTRING -DSETUID_CAN_FAIL_WITH_EAGAIN -DMKSH_UNLIMITED" \
    CFLAGS="-O2 -fPIE" \
    LDFLAGS="-pie -Wl,-z,relro,-z,now,-z,noexecstack" \
    sh "${OHOS_ROOT}/third_party/mksh/Build.sh" -r
"${LLVM_BIN}/llvm-strip" mksh -o sh
