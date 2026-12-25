#!/bin/bash
set -euo pipefail

WORKDIR=$(cd "$(dirname "$0")/.." && pwd)
cd "${WORKDIR}"
ARCH_ARG=${1:-}
[ -n "${ARCH_ARG}" ] || { echo "usage: $0 <arm64|amd64|riscv64|loong64>" >&2; exit 1; }
source ./scripts/common.sh
source ./scripts/arch.sh "${ARCH_ARG}"

BUILD_DIR=${WORKDIR}/.build/musl/${ARCH}
SYSROOT=${WORKDIR}/.build/sysroot/${ARCH}
MANIFEST_DIR=${WORKDIR}/build-helpers/musl/${ARCH}
MUSL_SOURCE=${OHOS_ROOT}/third_party/musl
UAPI_SOURCE=${OHOS_ROOT}/kernel/linux/patches/linux-5.10/prebuilts/usr/include
JOBS=${JOBS:-$(nproc)}
source "${MANIFEST_DIR}/build-config.sh"
expand_config() {
    local value=$1
    value=${value//@BUILD_DIR@/${BUILD_DIR}}
    value=${value//@SYSROOT@/${SYSROOT}}
    value=${value//@OHOS_ROOT@/${OHOS_ROOT}}
    value=${value//@LLVM_RESOURCE_DIR@/${LLVM_RESOURCE_DIR}}
    printf '%s' "${value}"
}
for variable in \
    GN_MUSL_INCLUDE_DIRS GN_MUSL_LDFLAGS GN_MUSL_LIBS \
    GN_PARAMETER_INCLUDES GN_PARAMETER_CFLAGS GN_PARAMETER_ASMFLAGS \
    GN_FREEBSD_INCLUDES GN_FREEBSD_CFLAGS GN_FREEBSD_ASMFLAGS \
    GN_OPTIMIZED_INCLUDES GN_OPTIMIZED_CFLAGS GN_OPTIMIZED_ASMFLAGS \
    GN_OPTIMIZE_MATH_INCLUDES GN_OPTIMIZE_MATH_CFLAGS GN_OPTIMIZE_MATH_ASMFLAGS \
    GN_LD128_INCLUDES GN_LD128_CFLAGS GN_LD128_ASMFLAGS; do
    printf -v "${variable}" '%s' "$(expand_config "${!variable}")"
done

cd "${MUSL_SOURCE}"
if patch -p1 -N --dry-run -f -s < "${WORKDIR}/patches/disable-hilog.patch" >/dev/null 2>&1; then
    patch -p1 -N < "${WORKDIR}/patches/disable-hilog.patch"
elif ! patch -p1 -N -R --dry-run -f -s < "${WORKDIR}/patches/disable-hilog.patch" >/dev/null 2>&1; then
    echo "cannot apply disable-hilog.patch" >&2
    exit 1
fi

rm -rf "${BUILD_DIR}" "${SYSROOT}"
mkdir -p "${BUILD_DIR}" "${SYSROOT}/usr/include/${TRIPLE}" "${DOWNLOAD_DIR}"
sh "${MUSL_SOURCE}/scripts/porting.sh" -i "${MUSL_SOURCE}" -o "${BUILD_DIR}" -p linux
cd "${BUILD_DIR}"
patch -p1 < "${WORKDIR}/patches/musl-direct-make.patch"

python3 "${MUSL_SOURCE}/scripts/generate_uapi.py" \
    --musl-uapi-dir "${UAPI_SOURCE}" \
    --musl-linux-kernel-dir "${OHOS_ROOT}/kernel/linux/linux-5.10" \
    --target-cpu "${ARCH}" \
    --uapi-file-list "${BUILD_DIR}/uapi_files.stamp" \
    --output-uapi "${SYSROOT}/usr/include/${TRIPLE}"
cp -a "${UAPI_SOURCE}/${UAPI_ASM}/asm" "${SYSROOT}/usr/include/${TRIPLE}/"
cp -a "${UAPI_SOURCE}/scsi" "${SYSROOT}/usr/include/${TRIPLE}/"
cp "${OHOS_ROOT}/third_party/FreeBSD/contrib/libexecinfo/execinfo.h" "${SYSROOT}/usr/include/${TRIPLE}/"
mkdir -p "${SYSROOT}/usr/include/${TRIPLE}/sys"
cp "${OHOS_ROOT}/third_party/FreeBSD/sys/sys/queue.h" "${SYSROOT}/usr/include/${TRIPLE}/sys/"

COMMON_CFLAGS="--target=${TRIPLE} ${TARGET_CFLAGS} --sysroot=${SYSROOT} -O2 -fPIC -ffunction-sections -fdata-sections -Wno-int-conversion"
build_archive() {
    local name=$1 list=$2 cppflags=$3 extra_cflags=${4:-} asmflags=${5:-}
    make -j"${JOBS}" -f "${WORKDIR}/build-helpers/archive.mk" \
        SOURCE_ROOT="${OHOS_ROOT}" SOURCE_LIST="${MANIFEST_DIR}/${list}" \
        OBJ_DIR="${BUILD_DIR}/objects/${name}" OUTPUT="${BUILD_DIR}/${name}" \
        CC="${LLVM_BIN}/clang" AR="${LLVM_BIN}/llvm-ar" \
        CFLAGS="${COMMON_CFLAGS} ${extra_cflags}" CPPFLAGS="${cppflags}" ASMFLAGS="${asmflags}"
}

MUSL_LINK_LIBS="${BUILD_DIR}/lib/libdl.a ${BUILD_DIR}/lib/libpthread.a -Wl,--whole-archive ${BUILD_DIR}/libparameterbase.a ${BUILD_DIR}/liboptimize.a ${BUILD_DIR}/liboptimize_math.a ${BUILD_DIR}/libc_static.a ${BUILD_DIR}/libld128.a -Wl,--no-whole-archive ${GN_MUSL_LIBS} -L${LLVM_RESOURCE_DIR}/lib/${TRIPLE} -lclang_rt.builtins -lunwind -L${BUILD_DIR}/lib -ldl -lpthread"

cat > "${BUILD_DIR}/config.mak" <<EOF
ARCH = ${MUSL_ARCH}
CC = ${LLVM_BIN}/clang --target=${TRIPLE}
AR = ${LLVM_BIN}/llvm-ar
RANLIB = ${LLVM_BIN}/llvm-ranlib
prefix = /usr
libdir = /usr/lib/${TRIPLE}
includedir = /usr/include/${TRIPLE}
syslibdir = /lib
CFLAGS_AUTO = -O2 -pipe -Wno-int-conversion -ffunction-sections -fdata-sections ${TARGET_CFLAGS}
CPPFLAGS = -I./src/hook -I./src/network -I./src/gwp_asan -isystem ${LLVM_RESOURCE_DIR}/include ${GN_MUSL_DEFINES} ${GN_MUSL_INCLUDE_DIRS}
LIBCC = ${MUSL_LINK_LIBS}
LDFLAGS_AUTO = ${GN_MUSL_LDFLAGS} -Wl,-u,backtrace ${TARGET_CFLAGS}
EOF

make MUSL_SOURCE_LIST="${MANIFEST_DIR}/musl.sources" DESTDIR="${SYSROOT}" install-headers
build_archive libparameterbase.a parameter.sources \
    "${GN_PARAMETER_DEFINES} ${GN_PARAMETER_INCLUDES}" "${GN_PARAMETER_CFLAGS}" "${GN_PARAMETER_ASMFLAGS}"
build_archive libc_static.a freebsd.sources \
    "${GN_FREEBSD_DEFINES} ${GN_FREEBSD_INCLUDES}" "${GN_FREEBSD_CFLAGS}" "${GN_FREEBSD_ASMFLAGS}"
build_archive liboptimize.a optimized.sources \
    "${GN_OPTIMIZED_DEFINES} ${GN_OPTIMIZED_INCLUDES}" "${GN_OPTIMIZED_CFLAGS}" "${GN_OPTIMIZED_ASMFLAGS}"
build_archive liboptimize_math.a optimize_math.sources \
    "${GN_OPTIMIZE_MATH_DEFINES} ${GN_OPTIMIZE_MATH_INCLUDES}" "${GN_OPTIMIZE_MATH_CFLAGS}" "${GN_OPTIMIZE_MATH_ASMFLAGS}"
build_archive libld128.a ld128.sources \
    "${GN_LD128_DEFINES} ${GN_LD128_INCLUDES}" "${GN_LD128_CFLAGS}" "${GN_LD128_ASMFLAGS}"

make MUSL_SOURCE_LIST="${MANIFEST_DIR}/musl.sources" lib/libdl.a lib/libpthread.a
make -j"${JOBS}" MUSL_SOURCE_LIST="${MANIFEST_DIR}/musl.sources" \
    lib/libc.so lib/crt1.o lib/Scrt1.o lib/rcrt1.o lib/crtplus.o lib/crti.o lib/crtn.o \
    lib/libm.a lib/librt.a lib/libcrypt.a lib/libutil.a lib/libxnet.a lib/libresolv.a
[ ! -e "${BUILD_DIR}/lib/libc.a" ]
mkdir -p "${SYSROOT}/usr/lib/${TRIPLE}"
cp -a "${BUILD_DIR}/lib/libc.so" "${BUILD_DIR}/lib/"*.o "${BUILD_DIR}/lib/"*.a "${SYSROOT}/usr/lib/${TRIPLE}/"
