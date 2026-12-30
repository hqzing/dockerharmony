# Maintenance and upgrades

## Build layout

Regular builds run without GN or a full OpenHarmony source checkout:

1. `scripts/fetch-sources.sh` fetches musl, toybox, mksh, OpenSSL, zlib, the small set of static musl dependencies, and UAPI headers at fixed commits, then downloads the official Clang/libc++ packages.
2. `scripts/build-musl.sh` creates the musl porting directory, sysroot, and shared libc.
3. `scripts/build-components.sh` builds OpenSSL, zlib, toybox without SELinux or OpenSSL dependencies, and mksh.
4. `scripts/build-curl.sh` uses those libraries to build curl with static libcurl.
5. `scripts/build-rootfs.sh` copies only runtime files. The image contains no init, SELinux, PCRE2, musl `libc.a`, or `libcurl.so`. OpenSSL and zlib use privately named shared libraries.

The source lists and `build-config.sh` files under `build-helpers/musl/<arch>/` come from real OpenHarmony GN output. They record build metadata only and contain no third-party project copies.

## Update the OpenHarmony version

### 1. Rebuild the GN baseline for the same version

`build-helpers/gn/` contains the product definitions and rebuild tools maintained by this project. They generate musl build metadata without adding a complete system to the container image:

- `musl-only-products.patch` directs the four `dockerharmony_*` products to `musl_install`, skipping system images, application packages, and test packages.
- `gn-args-with-equals.patch` lets `--gn-args` carry values containing equals signs, such as `-mabi=lp64d`. RISC-V uses this to select the hard-float ABI for compilation, assembly, and linking.
- `riscv64-musl-no-lto.patch` disables LTO only for the RISC-V musl shared variant, avoiding floating-point ABI link failures when LLVM 15 mixes LTO and native objects. Parameter retains ThinLTO.
- `musl-tests-when-enabled.patch` loads libc-test and benchmark targets only when `musl_unit_test_flag=true`, so the default baseline does not need benchmark, cJSON, or other test dependencies.
- `limit-init-to-parameter.py` retains only `parameterbase`, `parameterbase_noflto`, and their inner-kit declarations. Musl does not need the init service or its other interfaces.
- Each product declares only the device entry, musl, parameter, and static dependencies. SELinux, seccomp, and ramdisk support are disabled because the container does not use them. Leave `product_path` unset so the builder resolves it from the actual repository location and reads `subsystem_config_overlay.json`.
- arm64 uses the official `device/board/hihope/rk3568` entry. amd64 and riscv64 use `device/qemu/x86_64_virt` and `device/qemu/riscv64_virt`, respectively.
- This project maintains `device/qemu/loongarch64_virt` for loong64. Its four entry files declare two empty GN groups and component ownership, with no kernel, drivers, complete board adaptation, or external board project.

Use **Ubuntu 22.04 amd64** for GN baseline builds. Ubuntu 24.04 and newer repositories do not provide `libtinfo5`, which this build system requires, so do not run the rebuild directly on those releases. Use the Ubuntu 22.04 container below on a newer host instead. Regular image builds continue to support Ubuntu 22.04 amd64 or newer.

Run this command from the repository root. Use a new empty source directory. The output directory receives logs, extracted configurations, and a `source-revisions.tsv` that records each synchronized repository commit:

```sh
docker run --rm -it \
    -v "$PWD:/helpers:ro" \
    -v "/absolute/path/to/gn-source:/source" \
    -v "/absolute/path/to/gn-output:/output" \
    ubuntu:22.04 \
    /helpers/build-helpers/gn/rebuild-musl.sh /source /output loong64
```

Omit the architecture to build arm64, amd64, riscv64, and loong64 in sequence, or specify several architectures. The default manifest is the fixed `OpenHarmony-v7.0-Release` tag. Only repositories needed by the baseline are synchronized; a complete OpenHarmony source archive is unnecessary. For an upgrade, set `OHOS_MANIFEST_REF` to a full `refs/tags/<target-release-tag>` reference and check whether the patch still applies. Resolve patch conflicts or component changes against the new source instead of reusing old GN output.

Dependency installation is enabled by default. Set `INSTALL_DEPS=0` in an existing Ubuntu 22.04 build environment, and use `JOBS` to control source synchronization concurrency. The script then downloads the official prebuilt toolchain, runs GN and Ninja, and invokes `build-helpers/extract-musl-config.py`.

The current architecture and output directory mapping is:

| Image architecture | GN output directory | musl architecture | Clang target |
|---|---|---|---|
| arm64 | `out/rk3568` | aarch64 | aarch64-linux-ohos |
| amd64 | `out/x86_64_virt` | x86_64 | x86_64-linux-ohos |
| riscv64 | `out/riscv64_virt` | riscv64 | riscv64-linux-ohos |
| loong64 | `out/loongarch64_virt` | loongarch64 | loongarch64-linux-ohos |

These directories come from the `board` values in our product definitions; they are not official product names. If product or device entries change, use the actual `out/<board>` directory and update this table and the extraction commands. The GN baseline and direct build must use the same OpenHarmony release.

Major version upgrades do not require the complete OpenHarmony source archive; use the minimal-source workflow above by default. If the new GN structure is incompatible with our definitions or dependencies are difficult to resolve, apply the same product definitions and patches in a complete source environment for comparison. After resolving the issue, add the required repositories, configuration changes, or patches back to the minimal workflow and verify it again in a clean environment, so the complete archive does not become a long-term dependency. Complete device system validation requires the complete source environment.

### 2. Extract the build configuration again

Run this for each architecture:

```sh
python3 build-helpers/extract-musl-config.py \
    /path/to/OpenHarmony/out/riscv64_virt \
    build-helpers/musl/riscv64
```

Replace the architecture and board names in the input and output paths, then repeat for all four architectures. The script reads:

- `obj/third_party/musl/soft_musl_*.ninja`
- `obj/third_party/musl/soft_libc_musl_shared.ninja`
- `obj/base/startup/init/services/param/base/parameterbase.ninja`
- `obj/third_party/FreeBSD/libc_static.ninja`
- `obj/third_party/optimized-routines/optimized_static.ninja`
- `obj/third_party/optimized-routines/optimize_math.ninja` (only when linked)
- `obj/third_party/FreeBSD/ld128_static.ninja` (only when linked)
- `obj/build/common/musl/ld-musl-*.path`

It generates or updates:

- `musl.sources`: source files in the device's shared musl
- `parameter.sources`, `freebsd.sources`, `optimized.sources`: static dependency source files
- `optimize_math.sources`, `ld128.sources`: optional static dependencies selected from the final musl link list
- `build-config.sh`: macros, include paths, link flags, and additional runtime libraries
- `ld-musl.path`: runtime shared-library search path

Do not maintain `build-config.sh` by hand; extract it again after changing the GN configuration. `scripts/build-musl.sh` reads these generated files.

The container does not use SELinux label mappings from the system parameter service. The dedicated GN baseline disables SELinux for every architecture. The extractor also removes `param_selinux.c` and `PARAM_SUPPORT_SELINUX` from the parameter sources and does not fetch the `security_selinux_adapter` repository. Using an official full product configuration with these interfaces does not change this intentional container-specific reduction.

The extractor checks static archives in `soft_libc_musl_shared.ninja`. It currently handles parameter, FreeBSD, optimized-routines, and runtime libraries specified directly by GN. If a new version adds another archive, add a source extraction rule for the new dependency instead of reusing the old archive.

### 3. Update source and toolchain versions

Use the generated `source-revisions.tsv` in the rebuild output directory to update the commits for these GN baseline projects in `scripts/fetch-sources.sh`:

- `third_party_musl`
- `third_party_FreeBSD`
- `third_party_optimized_routines`
- `startup_init`
- `kernel_linux_patches`

Toybox, mksh, OpenSSL, and zlib are not part of the GN baseline and are not included in `source-revisions.tsv`. When upgrading `third_party_toybox`, `third_party_mksh`, `third_party_openssl`, and `third_party_zlib`, review fixed commits in the corresponding repository or branch for the target release, and confirm that the required fork patches are present. Do not replace the selected versions solely because these projects share a release tag with the GN baseline.

Find the corresponding Clang and libc++-ndk packages in `build/prebuilts_config.json`, then update their URLs, filenames, and SHA-256 checksums. A regular build needs only the Linux x86_64 host toolchain, not the public SDK.

Also update `OHOS_VERSION` in `scripts/common.sh`, plus any changed targets, UAPI directory names, and architecture parameters in `scripts/arch.sh`.

### 4. Compare musl interfaces

Build one architecture, then compare the dynamic exported symbols from the GN and direct builds of the same version. The GN path below corresponds to `/source` in the rebuild command, while the direct-build LLVM is under the project's `.build` directory:

```sh
./scripts/build-musl.sh loong64
python3 build-helpers/compare-symbols.py \
    .build/sources/OpenHarmony/prebuilts/clang/ohos/linux-x86_64/llvm/bin/llvm-nm \
    /absolute/path/to/gn-source/out/loongarch64_virt/obj/third_party/musl/usr/lib/loongarch64-linux-ohos/libc.so \
    .build/sysroot/loong64/usr/lib/loongarch64-linux-ohos/libc.so
```

All four architectures should produce `missing=0 extra=0` when compared with the dedicated GN baseline above. When using an official full product configuration with SELinux, only the parameter SELinux label differences described above are allowed. If a new upstream version intentionally changes its interfaces, confirm that the differences come from upstream rather than missing sources, macros, or static archives. Do not enable interfaces disabled upstream merely to make linking succeed, such as standard pthread cancellation.

Then build and run container tests for all four architectures, including the shell, dynamic loader, and a curl HTTPS request under QEMU for newly added architectures.

## Update zlib

The device library name and SONAME are both `libshared_libz.z.so`. The GN `ohos_shared_library("shared_libz")` target in `third_party/zlib/BUILD.gn` also compiles the minizip files `ioapi.c`, `unzip.c`, and `zip.c` into this library.

The zlib sources come from a fixed `third_party_zlib` commit. For an upgrade, update the commit in `scripts/fetch-sources.sh`, synchronize `ZLIB_VERSION` in `scripts/common.sh`, and update `build-helpers/zlib.sources` against that GN target while retaining the minizip sources. `libz.so` in the build directory is only for link-time lookup; the rootfs installs only `libshared_libz.z.so`. The `DT_NEEDED` entries in curl and toybox must use the device name.

## Update curl and OpenSSL

The OpenSSL sources come from a fixed `third_party_openssl` commit. For an upgrade, update the commit in `scripts/fetch-sources.sh` and synchronize `OPENSSL_VERSION` in `scripts/common.sh`. Update the curl version and download checksum in `scripts/build-curl.sh`. Curl uses `--enable-static --disable-shared`, while OpenSSL uses `--shared no-module no-tests`, so:

- `DT_NEEDED` may contain only the private names `libssl_openssl.z.so` and `libcrypto_openssl.z.so`, not the upstream `libssl.so` or `libcrypto.so` names.
- The curl installation directory must not contain `libcurl.so*`.
- The rootfs installs only the privately named OpenSSL shared libraries, and the OpenSSL NOTICE must remain present.

OpenSSL default certificate paths are set through build arguments and the rootfs layout:

- `--openssldir=/etc/ssl` sets the default certificate directory to `/etc/ssl/certs` and the default aggregate file to `/etc/ssl/cert.pem`.
- `/etc/ssl/cert.pem` in the rootfs is a symlink to `certs/cacert.pem`.
- Curl separately uses `--with-ca-bundle=/etc/ssl/certs/cacert.pem` and `--with-ca-path=/etc/ssl/certs`.

After an upgrade, run both the curl HTTPS test and `s_client` from the built `apps/openssl` without specifying `-CAfile`; confirm `Verify return code: 0 (ok)`. `scripts/build-rootfs.sh` continues to download the CA aggregate file from curl.se.

## Update toybox and mksh

`build-helpers/toybox_config.py` generates the toybox configuration from its release headers, explicitly disables SELinux and `TOYBOX_LIBCRYPTO`, and retains the six built-in hash commands and extended commands. After an upgrade, verify that `DT_NEEDED` contains only `libshared_libz.z.so` and musl, then run all six hash commands.

mksh is cross-compiled directly with the upstream `Build.sh`; no GN source list needs to be maintained.

## Update NOTICE.txt

`NOTICE.txt` is the complete notice file committed to the repository for human review. Do not rewrite it automatically during builds. After changing a component version or the rootfs file set, build at least one architecture, then run manually:

```sh
python3 build-helpers/update_notice.py
git diff NOTICE.txt
```

The generator updates only each section's `Notices for file(s)` index and version fields, preserving the license text. `scripts/build-rootfs.sh` records actual ownership in `.build/notice/claims-<arch>.tsv` and uses `--check` during every build to detect a stale NOTICE. If it is stale, run the generator manually and review the diff.

`build-helpers/notice.json` maps software names to `claim()` components, and versions come from `scripts/common.sh`. The musl architectures in `scripts/arch.sh` expand loader and configuration filenames. `scripts/build-rootfs.sh` passes the current architecture through `--arch`. The optional `arches` field in `notice.json` limits the architectures that include a component; for example, `optimized-routines` belongs only to arm64, while other architectures preserve its existing file index.

When adding a component:

1. Mark it through `install_file()` or `claim()` in `scripts/build-rootfs.sh`.
2. Add its mapping and version variable in `notice.json`.
3. Add its formal name, version, source repository in `Repo`, and license text to `NOTICE.txt` manually.
4. Add its notice check in `notice_marker()`.
5. Run the generator and review the generated file index.

The original NDK stubs belong to `dockerharmony`, with the root Apache-2.0 license included in NOTICE. `internal` is reserved for generated content that needs no independent license notice, such as directories, `/etc/passwd`, and `/etc/group`.

A file can belong to more than one component. For example, the musl loader belongs to musl, OpenBSD, FreeBSD, startup_init, and LLVM; the arm64 loader also belongs to optimized-routines. `/bin/curl` belongs only to curl, while OpenSSL and zlib each have their own library files. `libc++_shared.so`, `libc++.so`, and the Compiler-RT/libunwind code statically linked into musl all belong to LLVM.
