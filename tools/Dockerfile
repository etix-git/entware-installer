# The whole build environment: docker (and make) is all the host needs.
#   - ares-cli-rs (ares-package) builds the ipk
#   - busybox and dash: the scripts' tests run under the shell the TV has and under a strict one
#   - shellcheck for the scripts, node for a syntax check of the app's JavaScript
#   - Pillow and DejaVu for the icons (make icons), ssh/sshpass for the TV
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        busybox dash procps shellcheck nodejs curl ca-certificates gzip \
        python3 python3-pil fonts-dejavu-core openssh-client sshpass \
    && rm -rf /var/lib/apt/lists/*

# ares-cli-rs: ares-package builds the ipk.
ARG ARES_VERSION=v0.7.0
RUN curl -fsSL "https://github.com/webosbrew/ares-cli-rs/releases/download/${ARES_VERSION}/ares-cli-rs-${ARES_VERSION}-linux-x86_64.tar.gz" \
        | tar -xz -C /tmp \
    && find /tmp -maxdepth 3 -type f -name 'ares-*' -perm -u+x -exec install -m 0755 {} /usr/local/bin/ \; \
    && rm -rf /tmp/* \
    && command -v ares-package

ENV HOME=/tmp
