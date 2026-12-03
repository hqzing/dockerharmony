#!/bin/bash
# Build the OpenHarmony userland components that make up the container rootfs.
#
# Usage: ./build-components.sh <arm64|amd64>
#
# The source tree is downloaded and extracted only once and is shared by every
# architecture; the product definition and the patches are applied idempotently,
# so the script can be re-run for the second architecture in the same tree.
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

CODE_TARBALL=code-v${OHOS_VERSION}.tar.gz
CODE_URL=https://repo.huaweicloud.com/openharmony/os/${OHOS_VERSION}/${CODE_TARBALL}

# --- source tree (shared by both architectures) ---
if [ ! -d "${OHOS_ROOT}" ]; then
    if [ ! -f "${WORKDIR}/${CODE_TARBALL}" ]; then
        aria2c -s 16 -x 16 -k 1M -d "${WORKDIR}" -o "${CODE_TARBALL}" "${CODE_URL}"
    fi
    tar -zxf "${WORKDIR}/${CODE_TARBALL}" -C "${WORKDIR}"
fi

cd "${OHOS_ROOT}"

# --- product definition ---
mkdir -p vendor/dockerharmony
rm -rf "vendor/dockerharmony/${PRODUCT}"
cp -a "${WORKDIR}/products/${PRODUCT}" "vendor/dockerharmony/${PRODUCT}"

# --- patches (skip hunks that are already applied) ---
apply_patch() {
    local patch_file=$1
    local target_dir=$2
    cd "${target_dir}"
    if patch -p1 -N --dry-run -f -s < "${patch_file}" >/dev/null 2>&1; then
        patch -p1 -N < "${patch_file}"
    elif patch -p1 -N -R --dry-run -f -s < "${patch_file}" >/dev/null 2>&1; then
        echo "patch already applied: $(basename "${patch_file}")"
    else
        echo "cannot apply patch: ${patch_file}" >&2
        exit 1
    fi
    cd - >/dev/null
}

apply_patch "${WORKDIR}/patches/disable-hilog.patch" "${OHOS_ROOT}/third_party/musl"
apply_patch "${WORKDIR}/patches/toybox-Werror.patch" "${OHOS_ROOT}"

# --- build ---
# --no-prebuilt-sdk : a fresh source tree cannot build the prebuilt SDK in 7.0
#                     (cortex_m link failure); the container does not need it.
# --load-test-config=false : do not pull test/fuzz targets (large dependency set).
# runtime_core_enable_codegen=false : the x86_64 ArkTS compiler backend needs
#                     third_party/asmjit, which is not shipped in the release.
./build.sh --product-name "${PRODUCT}" --target-cpu "${OHOS_CPU}" \
    --no-prebuilt-sdk=true \
    --load-test-config=false \
    --gn-args runtime_core_enable_codegen=false \
    --build-target musl_install \
    --build-target libcpp_install \
    --build-target toybox \
    --build-target sh \
    --build-target libcrypto_shared \
    --build-target libssl_shared \
    --build-target shared_libz \
    --build-target libselinux \
    --build-target libpcre2
