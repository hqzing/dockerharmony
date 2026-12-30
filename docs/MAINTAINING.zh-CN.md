# 维护与升级

## 构建结构

常规构建不运行 GN，也不下载完整 OpenHarmony 源码包：

1. `scripts/fetch-sources.sh` 按固定 commit 获取 musl、toybox、mksh、OpenSSL、zlib、少量 musl 静态依赖及 UAPI 头文件，并下载官方 Clang/libc++。
2. `scripts/build-musl.sh` 生成 musl 移植目录、sysroot 和动态 libc。
3. `scripts/build-components.sh` 编译 OpenSSL、zlib、无 SELinux 和无 OpenSSL 依赖的 toybox，以及 mksh。
4. `scripts/build-curl.sh` 使用上一步的 OpenSSL 和 zlib，编译采用静态 libcurl 的 curl 可执行文件。
5. `scripts/build-rootfs.sh` 只复制运行时文件。镜像中没有 init、SELinux、PCRE2、musl `libc.a` 或 `libcurl.so`。OpenSSL 和 zlib 使用私有名称的共享库。

`build-helpers/musl/<arch>/` 中的源码清单和 `build-config.sh` 都来自真实 OpenHarmony GN 输出。它们只记录构建元数据，不包含第三方项目副本。

## 更新 OpenHarmony 版本

### 1. 重建同版本 GN 基线

`build-helpers/gn/` 保存本项目自维护的产品定义和重建工具。它们只用于生成 musl 构建元数据，不会把完整系统带入容器镜像：

- `musl-only-products.patch` 使四个 `dockerharmony_*` 产品只进入 `musl_install`，不生成系统镜像、应用包或测试包。
- `gn-args-with-equals.patch` 允许通过 `--gn-args` 传递 `-mabi=lp64d` 等含等号的值。RISC-V 使用它统一编译、汇编和链接的硬浮点 ABI。
- `riscv64-musl-no-lto.patch` 仅关闭 RISC-V 的 musl shared LTO，避免 LLVM 15 在混合 LTO 与原生对象时出现浮点 ABI 链接冲突；parameter 的 ThinLTO 保留。
- `musl-tests-when-enabled.patch` 仅在 `musl_unit_test_flag=true` 时加载 libc-test 和 benchmark，默认基线无需下载 benchmark、cJSON 等测试依赖。
- `limit-init-to-parameter.py` 只保留 `parameterbase`、`parameterbase_noflto` 及其 inner-kit 声明。musl 不需要 init 的服务进程和其他接口。
- 产品只声明设备入口、musl、parameter 及静态依赖，统一关闭 SELinux、seccomp 和 ramdisk。容器不使用这些系统功能。产品配置不填写 `product_path`，由构建器从实际仓库位置解析，以确保 `subsystem_config_overlay.json` 被读取。
- arm64 使用官方 `device/board/hihope/rk3568`，amd64 和 riscv64 分别使用官方 `device/qemu/x86_64_virt`、`device/qemu/riscv64_virt` 的设备入口。
- loong64 的 `device/qemu/loongarch64_virt` 由本项目维护。四个入口文件只声明两个空 GN group 及组件归属，不包含内核、驱动或完整板级适配，也不依赖外部板级项目。

GN 基线构建使用 **Ubuntu 22.04 amd64**。Ubuntu 24.04 及更高版本的软件源没有该构建系统要求的 `libtinfo5`，不能直接运行这套重建流程；这些宿主机可以改用下面的 Ubuntu 22.04 容器。日常镜像构建仍支持 Ubuntu 22.04 amd64 或更高版本。

在仓库根目录运行以下命令。源码目录应为全新空目录，输出目录用于保存日志、提取结果和固定到各同步仓库 commit 的 `source-revisions.tsv`：

```sh
docker run --rm -it \
    -v "$PWD:/helpers:ro" \
    -v "/absolute/path/to/gn-source:/source" \
    -v "/absolute/path/to/gn-output:/output" \
    ubuntu:22.04 \
    /helpers/build-helpers/gn/rebuild-musl.sh /source /output loong64
```

省略最后的架构名会依次构建 arm64、amd64、riscv64、loong64；也可以一次指定多个架构。脚本默认使用固定标签 `OpenHarmony-v7.0-Release`，只同步基线所需的源码仓库，不下载完整 OpenHarmony 源码包。升级时通过 `OHOS_MANIFEST_REF` 指定 `refs/tags/<目标版本标签>` 形式的引用，并检查补丁是否仍能应用；补丁冲突或组件结构变化时，应按新版本源码修改自有定义，不能复用旧 GN 输出。

默认会安装构建依赖。已有依赖的 Ubuntu 22.04 环境可以设置 `INSTALL_DEPS=0`，`JOBS` 控制源码同步并发数。脚本随后下载官方预编译工具链，运行 GN 和 Ninja，最后调用 `build-helpers/extract-musl-config.py`。

当前架构与输出目录的对应关系为：

| 镜像架构 | GN 输出目录 | musl 架构 | Clang target |
|---|---|---|---|
| arm64 | `out/rk3568` | aarch64 | aarch64-linux-ohos |
| amd64 | `out/x86_64_virt` | x86_64 | x86_64-linux-ohos |
| riscv64 | `out/riscv64_virt` | riscv64 | riscv64-linux-ohos |
| loong64 | `out/loongarch64_virt` | loongarch64 | loongarch64-linux-ohos |

这些目录由自有产品定义中的 `board` 值决定，不是官方产品名。升级时若产品或设备入口变化，以实际生成的 `out/<board>` 为准，并同步修改下表和提取命令。GN 基线和直接构建必须使用同一个 OpenHarmony release。

大版本升级不要求下载完整 OpenHarmony 源码包，默认使用上述最小源码流程。若新版本 GN 结构无法兼容自有定义，或依赖关系难以定位，可以在完整源码环境中应用相同的产品定义和补丁进行对照。问题解决后，应将必要的仓库、配置或补丁补回最小流程，并重新验证全新环境，避免形成对完整源码包的长期依赖。完整设备系统验证则使用完整源码环境。

### 2. 重新提取构建配置

对每个架构运行：

```sh
python3 build-helpers/extract-musl-config.py \
    /path/to/OpenHarmony/out/riscv64_virt \
    build-helpers/musl/riscv64
```

替换输入和输出中的架构/板级目录，完成全部四项。脚本读取：

- `obj/third_party/musl/soft_musl_*.ninja`
- `obj/third_party/musl/soft_libc_musl_shared.ninja`
- `obj/base/startup/init/services/param/base/parameterbase.ninja`
- `obj/third_party/FreeBSD/libc_static.ninja`
- `obj/third_party/optimized-routines/optimized_static.ninja`
- `obj/third_party/optimized-routines/optimize_math.ninja`（仅实际链接时）
- `obj/third_party/FreeBSD/ld128_static.ninja`（仅实际链接时）
- `obj/build/common/musl/ld-musl-*.path`

生成或更新：

- `musl.sources`：设备共享 musl 的源码集合
- `parameter.sources`、`freebsd.sources`、`optimized.sources`：静态依赖源码集合
- `optimize_math.sources`、`ld128.sources`：按最终 musl 链接清单决定的可选静态依赖
- `build-config.sh`：宏、包含路径、链接参数及额外运行库
- `ld-musl.path`：运行时动态库搜索路径

不要手工维护 `build-config.sh`；修改 GN 配置后重新提取。`scripts/build-musl.sh` 会读取这些生成文件。

容器不使用系统参数的 SELinux 标签映射。上述专用 GN 基线统一关闭 SELinux；提取器还会从 parameter 源码中删除 `param_selinux.c` 和 `PARAM_SUPPORT_SELINUX`，不获取 `security_selinux_adapter` 仓库。若改用包含这些接口的官方完整产品配置，这仍是容器有意的裁剪。

提取器会检查 `soft_libc_musl_shared.ninja` 中的静态归档。当前处理 parameter、FreeBSD、optimized-routines 和 GN 直接指定的运行库。如果新版本增加其他归档，需要为新依赖添加源码提取规则，不能直接复用旧归档。

### 3. 更新源码和工具链版本

从重建输出目录的 `source-revisions.tsv` 更新 `scripts/fetch-sources.sh` 中这些 GN 基线项目的 commit：

- `third_party_musl`
- `third_party_FreeBSD`
- `third_party_optimized_routines`
- `startup_init`
- `kernel_linux_patches`

toybox、mksh、OpenSSL 和 zlib 不参与 GN 基线，因此不包含在 `source-revisions.tsv` 中。升级 `third_party_toybox`、`third_party_mksh`、`third_party_openssl`、`third_party_zlib` 时，应在目标 release 的对应仓库或分支中选择并审核固定 commit，同时确认所需 fork 补丁仍然存在。不要仅因为这些项目与 GN 基线使用同一版本标签就替换现有版本。

从 `build/prebuilts_config.json` 找到对应 Clang 和 libc++-ndk 包，更新 URL、文件名和 SHA-256。普通构建只需要 Linux x86_64 宿主工具链，不需要公共 SDK。

同时更新 `scripts/common.sh` 中的 `OHOS_VERSION`，以及 `scripts/arch.sh` 中发生变化的 target、UAPI 目录名和架构参数。

### 4. 对比 musl 接口

先构建一个架构，再比较同版本 GN 和直接构建的动态导出符号。下面的 GN 路径对应重建命令中的 `/source`，直接构建的 LLVM 路径则位于项目 `.build` 目录：

```sh
./scripts/build-musl.sh loong64
python3 build-helpers/compare-symbols.py \
    .build/sources/OpenHarmony/prebuilts/clang/ohos/linux-x86_64/llvm/bin/llvm-nm \
    /absolute/path/to/gn-source/out/loongarch64_virt/obj/third_party/musl/usr/lib/loongarch64-linux-ohos/libc.so \
    .build/sysroot/loong64/usr/lib/loongarch64-linux-ohos/libc.so
```

与上述专用 GN 基线比较时，四种架构都应做到 `missing=0 extra=0`。若使用包含 SELinux 接口的官方完整产品配置，只允许存在上述 parameter SELinux 标签相关差异。若新版本上游主动调整接口，应先确认差异来自上游，而不是漏掉源码、宏或静态归档。不要为了通过链接而启用上游未启用的接口，例如标准 pthread cancellation。

随后完成四架构构建和容器运行测试，并在 QEMU 下检查新增架构的 shell、动态加载器和 curl HTTPS 请求。

## 更新 zlib

真实设备的动态库名称和 SONAME 都是 `libshared_libz.z.so`。GN 的 `third_party/zlib/BUILD.gn` 中 `ohos_shared_library("shared_libz")` 还把 minizip 的 `ioapi.c`、`unzip.c`、`zip.c` 编入该库。

zlib 源码来自 `third_party_zlib` 的固定 commit。升级时在 `scripts/fetch-sources.sh` 中更新提交，在 `scripts/common.sh` 中同步 `ZLIB_VERSION`，并对照该 GN 目标更新 `build-helpers/zlib.sources`，保留 minizip 源码。构建目录中的 `libz.so` 仅用于编译时查找，rootfs 只安装 `libshared_libz.z.so`。curl 和 toybox 的 `DT_NEEDED` 应记录该设备名称。

## 更新 curl 和 OpenSSL

OpenSSL 源码来自 `third_party_openssl` 的固定 commit。升级时在 `scripts/fetch-sources.sh` 中更新提交，并在 `scripts/common.sh` 中同步 `OPENSSL_VERSION`。curl 的版本及下载校验值在 `scripts/build-curl.sh` 中更新。curl 使用 `--enable-static --disable-shared`，OpenSSL 使用 `--shared no-module no-tests`，因此：

- `DT_NEEDED` 中只能出现私有名称 `libssl_openssl.z.so`、`libcrypto_openssl.z.so`，不得出现上游 `libssl.so` 或 `libcrypto.so`。
- curl 安装目录中不得出现 `libcurl.so*`。
- rootfs 只安装私有名称的 OpenSSL 共享库，NOTICE 仍必须保留。

OpenSSL 默认证书路径通过构建参数和 rootfs 布局设置：

- `--openssldir=/etc/ssl` 将默认证书目录设为 `/etc/ssl/certs`，默认聚合文件设为 `/etc/ssl/cert.pem`。
- rootfs 中的 `/etc/ssl/cert.pem` 是指向 `certs/cacert.pem` 的符号链接。
- curl 另有 `--with-ca-bundle=/etc/ssl/certs/cacert.pem` 和 `--with-ca-path=/etc/ssl/certs` 配置。

升级后既要运行 curl 的 HTTPS 测试，也要用构建出的 `apps/openssl` 在不指定 `-CAfile` 的情况下测试 `s_client`，确认默认路径为 `Verify return code: 0 (ok)`。rootfs 中的 CA 聚合文件仍由 `scripts/build-rootfs.sh` 从 curl.se 获取。

## 更新 toybox 和 mksh

toybox 的配置由 `build-helpers/toybox_config.py` 从其发布头文件生成，显式关闭 SELinux 和 `TOYBOX_LIBCRYPTO`，保留六种内置哈希及 extended commands。升级后检查 `DT_NEEDED` 只包含 `libshared_libz.z.so` 和 musl，并逐一执行六种哈希命令。

mksh 直接使用上游 `Build.sh` 交叉编译。无需维护 GN 的源码列表。

## 更新 NOTICE.txt

`NOTICE.txt` 是提交到仓库、供人工审查的完整声明。不要在构建时自动改写它。更新组件版本或 rootfs 文件集合后，先构建至少一个架构，再手动运行：

```sh
python3 build-helpers/update_notice.py
git diff NOTICE.txt
```

生成器只更新各段的 `Notices for file(s)` 和版本字段，保留许可证正文。`scripts/build-rootfs.sh` 将实际归属保存为 `.build/notice/claims-<arch>.tsv`，并在每次构建时以 `--check` 校验 NOTICE 是否过期；过期时应手动运行生成器并审查 diff。

`build-helpers/notice.json` 定义软件名与 `claim()` 组件的映射，版本统一从 `scripts/common.sh` 读取。`scripts/arch.sh` 中的 musl 架构用于展开加载器和配置文件名。`scripts/build-rootfs.sh` 通过 `--arch` 告知生成器当前架构；`notice.json` 中可选的 `arches` 用于限定组件进入哪些架构，例如 `optimized-routines` 仅归属 arm64，其他架构会保留其现有文件索引。

新增组件时需要：

1. 在 `scripts/build-rootfs.sh` 中通过 `install_file()` 或 `claim()` 标记组件。
2. 在 `notice.json` 中增加映射及版本变量。
3. 在 `NOTICE.txt` 中人工补充该组件的正式名称、版本、`Repo` 源码仓库地址和许可证正文。
4. 在 `notice_marker()` 中添加对应的声明检查。
5. 运行生成器并审查生成的文件索引。

本项目原创的 NDK 桩库归属 `dockerharmony`，NOTICE 中包含根目录的 Apache-2.0 许可证正文。`internal` 只用于目录结构、`/etc/passwd`、`/etc/group` 等无需独立许可证声明的生成内容。

同一文件可以出现在多个组件下。例如 musl 加载器归属 musl、OpenBSD、FreeBSD、startup_init 和 LLVM，arm64 加载器还归属 optimized-routines。`/bin/curl` 只归属 curl，OpenSSL 和 zlib 各有独立的库文件；`libc++_shared.so`、`libc++.so` 以及静态链接到 musl 的 Compiler-RT/libunwind 统一归属 LLVM。
