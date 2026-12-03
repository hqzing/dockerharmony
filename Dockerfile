FROM scratch

# Public architecture name, in Docker/OCI spelling: arm64 | amd64.
ARG TARGETARCH
COPY rootfs-${TARGETARCH}/ /

CMD ["/bin/sh"]
