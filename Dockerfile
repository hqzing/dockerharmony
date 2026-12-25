FROM scratch

# Public architecture name, in Docker/OCI spelling: arm64 | amd64 | riscv64 | loong64.
ARG TARGETARCH
COPY rootfs-${TARGETARCH}/ /

WORKDIR /root
CMD ["/bin/sh"]
