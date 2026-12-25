#!/bin/bash
set -euo pipefail

SOURCE_DIR=$(realpath -m "${1:?"usage: $0 <source-dir> <output-dir> [arm64|amd64|riscv64|loong64 ...]"}")
OUTPUT_DIR=$(realpath -m "${2:?"usage: $0 <source-dir> <output-dir> [arm64|amd64|riscv64|loong64 ...]"}")
HELPERS=$(cd "$(dirname "$0")/.." && pwd)
ARCHES=("${@:3}")
if [ "${#ARCHES[@]}" -eq 0 ]; then
    ARCHES=(arm64 amd64 riscv64 loong64)
fi

source /etc/os-release
if [ "${ID:-}" != ubuntu ] || [ "${VERSION_ID:-}" != 22.04 ]; then
    echo "GN baseline builds require Ubuntu 22.04; found ${PRETTY_NAME:-unknown}" >&2
    exit 1
fi

if [ "${INSTALL_DEPS:-1}" = 1 ]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq \
        bison ccache default-jdk flex gcc-arm-linux-gnueabi gcc-arm-none-eabi \
        genext2fs liblz4-tool libssl-dev libtinfo5 libtool mtd-utils mtools \
        openssl patchelf pkg-config python-is-python3 ruby scons u-boot-tools \
        unzip zip aria2 cmake autoconf git patch repo git-lfs curl ca-certificates \
        python3-jinja2 python3-venv python3-pip python3 xz-utils build-essential wget
fi

git lfs install --system
git config --global user.name 'OpenHarmony Build'
git config --global user.email 'build@example.com'

mkdir -p "${SOURCE_DIR}" "${OUTPUT_DIR}"
cd "${SOURCE_DIR}"
repo init -q -u https://atomgit.com/openharmony/manifest.git \
    -b "${OHOS_MANIFEST_REF:-refs/tags/OpenHarmony-v7.0-Release}" --depth=1
PROJECTS=(
    build device_qemu productdefine_common third_party_musl
    third_party_optimized_routines third_party_FreeBSD startup_init kernel_linux_patches
    developtools_integration_verification testfwk_developer_test third_party_f2fs-tools
    third_party_e2fsprogs third_party_bounds_checking_function
)
if [[ " ${ARCHES[*]} " == *" arm64 "* ]]; then
    PROJECTS+=(device_board_hihope)
fi
repo sync -j"${JOBS:-16}" "${PROJECTS[@]}"
repo forall "${PROJECTS[@]}" -c \
    'printf "%s\t%s\t%s\n" "$REPO_PROJECT" "$REPO_PATH" "$(git rev-parse HEAD)"' \
    > "${OUTPUT_DIR}/source-revisions.tsv"

cp -a "${HELPERS}/gn/vendor" "${SOURCE_DIR}/"
mkdir -p "${SOURCE_DIR}/device"
cp -a "${HELPERS}/gn/device/." "${SOURCE_DIR}/device/"
for PATCH_FILE in "${HELPERS}/gn/patches/"*.patch; do
    if patch -p1 -N --dry-run -f -s < "${PATCH_FILE}"; then
        patch -p1 -N --no-backup-if-mismatch < "${PATCH_FILE}"
    elif ! patch -p1 -R --dry-run -f -s < "${PATCH_FILE}"; then
        echo "cannot apply ${PATCH_FILE}" >&2
        exit 1
    fi
done
python3 "${HELPERS}/gn/limit-init-to-parameter.py" \
    "${SOURCE_DIR}/base/startup/init/bundle.json"

./build/prebuilts_download.sh
./prebuilts/python/linux-x86/current/bin/python3 -m pip install jinja2

for ARCH in "${ARCHES[@]}"; do
    case "${ARCH}" in
        arm64) PRODUCT=dockerharmony_arm64; BOARD=rk3568 ;;
        amd64) PRODUCT=dockerharmony_x86_64; BOARD=x86_64_virt ;;
        riscv64) PRODUCT=dockerharmony_riscv64; BOARD=riscv64_virt ;;
        loong64) PRODUCT=dockerharmony_loongarch64; BOARD=loongarch64_virt ;;
        *) echo "unsupported architecture: ${ARCH}" >&2; exit 1 ;;
    esac
    GN_ARGS=()
    if [ "${ARCH}" = riscv64 ]; then
        GN_ARGS=(--gn-args 'ohos_extra_cflags="-mabi=lp64d"'
            'ohos_extra_asmflags="-mabi=lp64d"' 'ohos_extra_ldflags="-mabi=lp64d"')
    fi
    ./build.sh --product-name "${PRODUCT}" \
        --build-target build/common/musl:musl_install --no-prebuilt-sdk \
        "${GN_ARGS[@]}" 2>&1 | tee "${OUTPUT_DIR}/${ARCH}-build.log"
    python3 "${HELPERS}/extract-musl-config.py" \
        "${SOURCE_DIR}/out/${BOARD}" "${OUTPUT_DIR}/${ARCH}"
done
