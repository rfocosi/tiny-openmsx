FROM debian:bookworm-slim

ARG BUILDROOT_VERSION=2026.02.3
ARG UID=1000
ARG GID=1000

ENV DEBIAN_FRONTEND=noninteractive \
    FORCE_UNSAFE_CONFIGURE=1 \
    LC_ALL=C.UTF-8 \
    LANG=C.UTF-8

RUN apt-get update && apt-get install -y --no-install-recommends \
    bc \
    bison \
    build-essential \
    ca-certificates \
    cpio \
    curl \
    file \
    flex \
    gawk \
    git \
    libncurses-dev \
    libssl-dev \
    locales \
    openssh-client \
    patch \
    perl \
    python3 \
    python3-pil \
    rsync \
    texinfo \
    unzip \
    wget \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

RUN curl -fsSL "https://buildroot.org/downloads/buildroot-${BUILDROOT_VERSION}.tar.xz" -o /tmp/buildroot.tar.xz \
    && mkdir -p /opt/buildroot \
    && tar -xf /tmp/buildroot.tar.xz -C /opt/buildroot --strip-components=1 \
    && rm -f /tmp/buildroot.tar.xz

RUN groupadd -g "${GID}" builder || true \
    && useradd -m -u "${UID}" -g "${GID}" -s /bin/bash builder || true \
    && mkdir -p /work/external /work/dl /work/output \
    && chown -R "${UID}:${GID}" /work /opt/buildroot

USER "${UID}:${GID}"
WORKDIR /work
