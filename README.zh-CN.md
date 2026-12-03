<div align="center">
<p><a href="README.md">English</a> | 简体中文 </p>
</div>

# DockerHarmony
由于 OpenHarmony 的 userland 可以运行在 Linux kernel 上，因此 OpenHarmony 的容器化是可行的。

该项目将 OpenHarmony 的 mini rootfs 做成 Docker 容器镜像，使我们能够使用 Linux 服务器来运行和测试我们的命令行程序，而不用依赖 OpenHarmony 物理设备。

## 用法
从 Docker Hub 拉取镜像并运行
```sh
docker pull hqzing/dockerharmony:latest
docker run -itd --name=ohos hqzing/dockerharmony:latest
docker exec -it ohos sh
```

从 GitHub Container Registry 拉取镜像并运行
```sh
docker pull ghcr.io/hqzing/dockerharmony:latest
docker run -itd --name=ohos ghcr.io/hqzing/dockerharmony:latest
docker exec -it ohos sh
```

可用的标签
| 标签   | 描述                                                                                         | 支持的架构   |
|--------|----------------------------------------------------------------------------------------------|--------------|
| latest | 最新的正式版本（当前等价于 7.0）                                                             | arm64        |
| 7.0    | 基于 OpenHarmony 7.0 Release 制作的镜像                                                      | arm64        |
| 6.1    | 基于 OpenHarmony 6.1 Release 制作的镜像                                                      | arm64        |
| 6.0    | 基于 OpenHarmony 6.0 Release 制作的镜像                                                      | arm64        |
| main   | 主干版本，基于本仓库 main 分支的最新构建脚本进行构建                                         | arm64, amd64 |

## 需要更多软件?
OpenHarmony 的根文件系统（rootfs）主要由三个部分组成：[musl libc](https://musl.libc.org)、[toybox](https://landley.net/toybox) 和 [mksh](https://github.com/MirBSD/mksh)。命令行实用工具（Command-line utilities）由 `toybox` 提供，它只提供了很少量的命令。

由于 OpenHarmony 目前还没有包管理器，所以我们没法通过一条命令去自动下载安装软件包，只能手动下载。

为了方便用户手动下载软件，容器镜像中预置了一个 `curl`。

许多为 linux-musl 平台编译的软件都可以在这个容器中运行。例如，来自 Alpine Linux 软件仓库的 `make` 就是兼容的:

```sh
package_name="make"
alpine_repository="http://dl-cdn.alpinelinux.org/alpine/v3.22/main/aarch64"
curl -fsSL ${alpine_repository}/APKINDEX.tar.gz | tar -zx -C /tmp
package_version=$(grep -A1 "^P:${package_name}$" /tmp/APKINDEX | sed -n "s/^V://p")
apk_file_name=${package_name}-${package_version}.apk
curl -L -O ${alpine_repository}/${apk_file_name}
tar -zxf ${apk_file_name} -C /

# 现在你可以使用 make 命令了
```

此外，你也可以使用一些第三方的包管理器来获取软件包，例如：[Harmonybrew](https://atomgit.com/Harmonybrew)。

## 在 GitHub 工作流中使用

你可以在 GitHub 工作流中使用这个镜像。GitHub 提供了 arm64 和 amd64 架构的 [runner images](https://github.com/actions/runner-images)，我们可以免费使用它们。

需要注意的是，GitHub 上许多预置的工作流（例如 actions/checkout）依赖于 Node.js 运行时环境，我们需要为此做一些特殊准备。

```yml
jobs:
  buid:
    name: build
    runs-on: ubuntu-24.04-arm
    container:
      image: hqzing/dockerharmony:latest
      volumes:
        - /opt/node24:/__e/node24:rw,rshared
    steps:
      - name: Setup node for actions
        run: |
          curl -L -O https://github.com/hqzing/ohos-node/releases/download/v24.2.0/node-v24.2.0-openharmony-arm64.tar.gz
          mkdir /__e/node24/bin
          tar -zxf node-v24.2.0-openharmony-arm64.tar.gz -C /opt
          ln -s /opt/node-v24.2.0-openharmony-arm64/bin/node /__e/node24/bin/node
      - name: Checkout
        uses: actions/checkout@v5
      # 编写你的业务
```

## 从源码构建镜像

环境要求:
- Ubuntu 22.04 amd64（不支持 24.04）
- 至少 300GB 的可用磁盘空间（`build-components.sh` 会下载并解压 71GB 的源码包）
- 一个通畅的网络环境，可以正常访问 GitHub（`build-curl.sh` 需要从 GitHub 下载源码）
- 安装了 Docker

安装依赖：
```sh
sudo apt update
sudo apt install -y \
    bison ccache default-jdk flex gcc-arm-linux-gnueabi gcc-arm-none-eabi \
    genext2fs liblz4-tool libssl-dev libtinfo5 libtool mtd-utils mtools \
    openssl patchelf pkg-config python-is-python3 ruby scons u-boot-tools \
    unzip zip aria2 cmake autoconf git patch
```

构建镜像：
```sh
git clone https://github.com/hqzing/dockerharmony.git
cd dockerharmony
# 一次构建两个架构的 rootfs（arm64 + amd64）
./build.sh

# 构建多架构镜像
DOCKER_BUILDKIT=1 docker buildx build \
    --platform linux/arm64,linux/amd64 -t dockerharmony:main .
```

Dockerfile 会根据目标平台选择 `rootfs-arm64` 或 `rootfs-amd64`，因此多架构构建不需要 QEMU 执行任何指令就能生成 manifest list。

由于构建机是 amd64 架构的，arm64 容器不能直接在构建机上运行。

如果你想在构建机上运行 arm64 容器，你需要安装 QEMU 并注册 QEMU 解释器。

你可以使用 `tonistiigi/binfmt` 镜像，通过一条命令完成这件事：

```sh
docker run --privileged --rm tonistiigi/binfmt --install all
```

现在你可以在 amd64 宿主机上运行 arm64 容器了：

```sh
docker run --name=ohos -itd --platform linux/arm64 dockerharmony:main
```

由于软件模拟的速度远慢于原生 arm64 硬件，此方法仅适用于快速验证，不适用于日常工作。
