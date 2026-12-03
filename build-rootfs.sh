#!/bin/bash
# Assemble the container rootfs for one architecture.
#
# Usage: ./build-rootfs.sh <arm64|amd64>
#
# Output: rootfs-<arch>/ plus a rootfs-<arch>.manifest file listing its entries.
#
# Every regular file copied into the image is attributed to a component, and
# every component must be declared in NOTICE.txt. Symlinks carry no content and
# inherit their target's component, so they are not attributed separately (they
# are only checked for dangling targets).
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

OUT_DIR=${OHOS_ROOT}/out/${BOARD}
ROOTFS=${WORKDIR}/rootfs-${ARCH}
CLAIMS=$(mktemp)
trap 'rm -f "${CLAIMS}"' EXIT

# claim <component> <path-in-image>: remember which component a file belongs to.
claim() {
    printf '%s\t%s\n' "$1" "$2" >> "${CLAIMS}"
}

install_file() {
    local component=$1 src=$2 dest=$3 path
    cp "${src}" "${dest}"
    if [ -d "${dest}" ]; then
        path="${dest%/}/$(basename "${src}")"
    else
        path="${dest}"
    fi
    claim "${component}" "${path#${ROOTFS}}"
}

# FHS scaffolding and files that are not third-party dependencies are tracked
# as "internal" and do not need a licence declaration.
INTERNAL=internal

rm -rf "${ROOTFS}"
mkdir -p "${ROOTFS}"/{bin,lib,lib64/platformsdk,lib64/chipset-sdk-sp,etc/ssl/certs,dev,proc,sys,mnt,storage,opt,tmp,root}

# --- bin: toybox + its applet symlinks ---
install_file toybox "${OUT_DIR}/thirdparty/toybox/toybox" "${ROOTFS}/bin/toybox"
# Extract the applet list from the toybox BUILD.gn (same source the real build uses).
# Apply the same +/- adjustments as the BUILD.gn (chcon added, restorecon removed).
sed -n '/symlink_target_name = \[/,/^    \]/p' "${OHOS_ROOT}/third_party/toybox/BUILD.gn" \
    | grep -vE "symlink_target_name|^    \]" | sed 's/^[[:space:]]*"//;s/",$//' \
    | grep -v '^$' | grep -v '^\.\./' | grep -v '^restorecon$' > /tmp/toybox-applets-${ARCH}.txt
while read -r applet; do
    [ -n "$applet" ] || continue
    ln -s toybox "${ROOTFS}/bin/${applet}"
done < /tmp/toybox-applets-${ARCH}.txt

# --- bin: mksh as /bin/sh ---
install_file mksh "${OUT_DIR}/thirdparty/mksh/sh" "${ROOTFS}/bin/sh"

# --- lib: musl loader ---
LDSO=$(find "${OUT_DIR}/obj/build/common/musl" -name "ld-musl-${MUSL_ARCH}.so.1" | head -1)
[ -n "${LDSO}" ] || { echo "ld-musl-${MUSL_ARCH}.so.1 not found under ${OUT_DIR}" >&2; exit 1; }
install_file musl "${LDSO}" "${ROOTFS}/lib/ld-musl-${MUSL_ARCH}.so.1"
ln -s "../lib/ld-musl-${MUSL_ARCH}.so.1" "${ROOTFS}/lib64/libc.so"

# --- etc: musl namespace config and library search path ---
# The build installs the .path file under an architecture-specific name (for
# x86_64 it is still ld-musl-aarch64.path), while the loader looks for
# /etc/ld-musl-<arch>.path, so rename it on the way into the image.
PATHFILE=$(find "${OUT_DIR}/obj/build/common/musl" -maxdepth 1 -name 'ld-musl-*.path' | head -1)
[ -n "${PATHFILE}" ] || { echo "ld-musl-*.path not found under ${OUT_DIR}" >&2; exit 1; }
install_file musl "${PATHFILE}" "${ROOTFS}/etc/ld-musl-${MUSL_ARCH}.path"

# Only the plain namespace config is shipped: the loader selects the -flex/-New
# variants only when /vendor/lib64/chipset-sdk-sp or /sys_prod/etc/musl exist,
# which is never the case inside the container.
install_file musl "${OUT_DIR}/obj/third_party/musl/third_party/musl/config/ld-musl-namespace-${MUSL_ARCH}.ini" \
    "${ROOTFS}/etc/ld-musl-namespace-${MUSL_ARCH}.ini"

# --- lib64: openssl / zlib ---
install_file openssl "${OUT_DIR}/thirdparty/openssl/libcrypto_openssl.z.so" "${ROOTFS}/lib64/platformsdk/"
install_file openssl "${OUT_DIR}/thirdparty/openssl/libssl_openssl.z.so" "${ROOTFS}/lib64/platformsdk/"
install_file zlib "${OUT_DIR}/thirdparty/zlib/libshared_libz.z.so" "${ROOTFS}/lib64/platformsdk/"

# --- lib64: selinux / pcre2 (real file under chipset-sdk-sp, symlink under platformsdk) ---
install_file selinux "${OUT_DIR}/thirdparty/selinux/libselinux.z.so" "${ROOTFS}/lib64/chipset-sdk-sp/"
install_file pcre2 "${OUT_DIR}/thirdparty/pcre2/libpcre2.z.so" "${ROOTFS}/lib64/chipset-sdk-sp/"
ln -s ../chipset-sdk-sp/libselinux.z.so "${ROOTFS}/lib64/platformsdk/libselinux.z.so"
ln -s ../chipset-sdk-sp/libpcre2.z.so "${ROOTFS}/lib64/platformsdk/libpcre2.z.so"

# --- lib64: libc++ ---
install_file libc++ "${OUT_DIR}/obj/build/common/libcpp/prebuilts/clang/ohos/linux-x86_64/libcxx-ndk/lib/${TRIPLE}/libc++_shared.so" \
    "${ROOTFS}/lib64/"
install_file libc++ "${OUT_DIR}/obj/build/common/musl/prebuilts/clang/ohos/linux-x86_64/llvm/lib/${TRIPLE}/libc++.so" \
    "${ROOTFS}/lib64/chipset-sdk-sp/"

# --- bin: curl (built by build-curl.sh) ---
install_file curl "${WORKDIR}/curl-8.8.0-ohos-${ARCH}/bin/curl" "${ROOTFS}/bin/"
patchelf --replace-needed libssl.so.3 libssl_openssl.z.so "${ROOTFS}/bin/curl"
patchelf --replace-needed libcrypto.so.3 libcrypto_openssl.z.so "${ROOTFS}/bin/curl"
patchelf --replace-needed libz.so.1 libshared_libz.z.so "${ROOTFS}/bin/curl"

# --- etc: CA certificates ---
# Use the latest Mozilla CA bundle from curl.se. Fail hard if it cannot be
# downloaded, so the image never ships a stale certificate bundle.
curl -fsSL --retry 3 -m 60 -o "${ROOTFS}/etc/ssl/certs/cacert.pem" https://curl.se/ca/cacert.pem
claim cacert /etc/ssl/certs/cacert.pem

# Complete the FHS directory.
mkdir -p "${ROOTFS}/usr" "${ROOTFS}/system"
ln -s ../bin "${ROOTFS}/usr/bin"
ln -s ../lib "${ROOTFS}/usr/lib"
ln -s ../lib64 "${ROOTFS}/usr/lib64"
chmod 700 "${ROOTFS}/root"

# --- project stubs: NDK shims for programs that expect an OpenHarmony device ---
# These are project code (attributed as internal), compiled with the same
# toolchain and musl sysroot as the rest of the image so they match its ABI.
SYSROOT=${OUT_DIR}/obj/third_party/musl
CLANG=${OHOS_ROOT}/prebuilts/clang/ohos/linux-x86_64/llvm/bin/clang
STUB_DIR=${WORKDIR}/.build/stubs/${ARCH}
rm -rf "${STUB_DIR}"
mkdir -p "${STUB_DIR}" "${ROOTFS}/lib64/ndk"

build_stub() {
    local source=$1 output=$2
    "${CLANG}" --target="${TRIPLE}" -shared -fPIC -O2 -Wall \
        --sysroot="${SYSROOT}" \
        -I"${SYSROOT}/usr/include/${TRIPLE}" \
        -L"${SYSROOT}/usr/lib/${TRIPLE}" \
        "${WORKDIR}/stubs/${source}" -o "${STUB_DIR}/${output}"
    install_file "${INTERNAL}" "${STUB_DIR}/${output}" "${ROOTFS}/lib64/ndk/"
}

build_stub time_service.c libtime_service_ndk.so
build_stub deviceinfo.c libdeviceinfo_ndk.z.so

# On a device the NDK libraries live under /system/lib64/ndk; point /system at
# the container's /lib64 so programs that dlopen them by absolute path work.
ln -s /lib64 "${ROOTFS}/system/lib64"

# /etc/passwd and /etc/group are not third-party dependencies.
echo "root:x:0:0:root:/root:/bin/sh" > "${ROOTFS}/etc/passwd"
echo "root:x:0:" > "${ROOTFS}/etc/group"
claim "${INTERNAL}" /etc/passwd
claim "${INTERNAL}" /etc/group

# NOTICE.txt is a component-level notice (software names + license texts, no
# per-file paths), so it is identical for every architecture.
cp "${WORKDIR}/NOTICE.txt" "${ROOTFS}/etc/"
claim "${INTERNAL}" /etc/NOTICE.txt

# --- licence coverage check ---
# The marker that NOTICE.txt must contain for a component. Components without a
# "Software:" entry are matched on their licence text instead.
notice_marker() {
    case "$1" in
        cacert) echo "Mozilla Public License Version 2.0" ;;
        libc++) echo "Copyright 2015 The Chromium Authors" ;;
        openssl) echo "Software: OpenSSL" ;;
        pcre2) echo "Software: PCRE2" ;;
        *) echo "Software: $1" ;;
    esac
}

while read -r component; do
    [ "${component}" = "${INTERNAL}" ] && continue
    marker=$(notice_marker "${component}")
    if ! grep -qF "${marker}" "${WORKDIR}/NOTICE.txt"; then
        echo "NOTICE.txt does not declare component '${component}' (expected marker: '${marker}')" >&2
        echo "Add its licence to NOTICE.txt before shipping it in the image." >&2
        exit 1
    fi
done < <(cut -f1 "${CLAIMS}" | sort -u)

# Symlinks are not attributed to a component, but they must not be dangling.
# Absolute targets are resolved inside the image, not on the build host.
BROKEN_LINKS=""
while IFS= read -r link; do
    target=$(readlink "${link}")
    case "${target}" in
        /*) resolved="${ROOTFS}${target}" ;;
        *)  resolved="$(dirname "${link}")/${target}" ;;
    esac
    if [ ! -e "${resolved}" ]; then
        BROKEN_LINKS="${BROKEN_LINKS}${link}"$'\n'
    fi
done < <(find "${ROOTFS}" -type l)
if [ -n "${BROKEN_LINKS}" ]; then
    echo "rootfs contains dangling symlinks:" >&2
    printf '%s' "${BROKEN_LINKS}" >&2
    exit 1
fi

# Every regular file in the image must be attributed to a component, so a file
# added without going through install_file()/claim() is caught here.
find "${ROOTFS}" -mindepth 1 -type f | sed "s|^${ROOTFS}||" | sort > /tmp/rootfs-actual-${ARCH}.txt
cut -f2 "${CLAIMS}" | sort > /tmp/rootfs-claimed-${ARCH}.txt
if ! diff -q /tmp/rootfs-claimed-${ARCH}.txt /tmp/rootfs-actual-${ARCH}.txt >/dev/null; then
    echo "rootfs contains files with no component attribution:" >&2
    diff -u /tmp/rootfs-claimed-${ARCH}.txt /tmp/rootfs-actual-${ARCH}.txt >&2
    exit 1
fi

# Per-architecture file manifest, used to review file-set changes between builds.
find "${ROOTFS}" -mindepth 1 \( -type f -o -type l \) | sed "s|^${ROOTFS}||" | sort > "${WORKDIR}/rootfs-${ARCH}.manifest"

echo "rootfs ready: ${ROOTFS}"
du -sh "${ROOTFS}"
