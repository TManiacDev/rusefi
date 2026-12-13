# syntax=docker/dockerfile:1.7
# =============================================================================
# rusEFI build environment (firmware, unit tests, simulator, Java tools)
#
# Design notes - keep in sync with docker/docker-compose.yml and the plan in
# C:\Users\lokalDev\.opencode\plan\rusefi-docker-build-plan.md
#
#   * base is ubuntu:24.04 (noble). The in-repo .devcontainer/Dockerfile still
#     uses ubuntu:mantic, which is EOL and has a broken apt archive.
#   * ARM GCC is the official 14.2.rel1 tarball used by CI, *not* the apt
#     package (different patch level => different build output).
#   * JDK 17 is the primary JDK (same as .github/actions/setup-java), JDK 11 is
#     only there because build.gradle pins a JavaLanguageVersion.of(11)
#     toolchain; without it Gradle would try to download one at build time.
#   * gcc/g++-multilib, mingw-w64 and mtools/dosfstools/7zip/xxd are required by
#     misc/actions/ubuntu-install-tools.sh (firmware mass storage image).
#   * the image is built with the *host* UID/GID so that generated sources
#     (firmware/controllers/generated, tunerstudio/generated) stay owned by the
#     developer instead of root.
# =============================================================================
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

# --- pinned versions (must match .github/workflows/build-firmware.yaml) ------
ARG ARM_GCC_TAG=14.2.rel1
# md5 of .../bin/arm-none-eabi-ld inside the tarball, same value that
# firmware/provide_gcc.sh uses for verification
ARG ARM_LD_MD5=74515a27fb04b300fdefa666bd03255b

# --- identity of the non-root build user (override with --build-arg) ---------
ARG USER_NAME=dev
ARG USER_UID=1000
ARG USER_GID=1000

LABEL org.opencontainers.image.title="rusefi-dev" \
      org.opencontainers.image.description="rusEFI firmware, simulator, unit test and Java build environment" \
      org.opencontainers.image.source="https://github.com/TManiacDev/rusefi" \
      org.opencontainers.image.licenses="MIT"

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

# -----------------------------------------------------------------------------
# System packages
#   build basics   : build-essential make git curl ca-certificates xz-utils
#   image tools    : mtools dosfstools 7zip xxd zip unzip file  (create_image.sh)
#   cross builds   : gcc-multilib g++-multilib (host -m32), mingw-w64 (Win sim)
#   java           : openjdk-17 = main JDK, openjdk-11 = Gradle toolchain
#   debug / flash  : gdb gdb-multiarch openocd stlink-tools usbutils
#   accelerators   : ccache bear valgrind
#   misc           : python3 rsync cmake pkg-config sshpass colordiff xvfb ...
# -----------------------------------------------------------------------------
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        build-essential make git curl ca-certificates xz-utils \
        file unzip zip 7zip xxd mtools dosfstools \
        colordiff sshpass rsync \
        cmake pkg-config \
        gcc-multilib g++-multilib gcc-mingw-w64 g++-mingw-w64 \
        openjdk-17-jdk-headless openjdk-11-jdk-headless \
        gdb gdb-multiarch openocd stlink-tools usbutils \
        ccache bear valgrind \
        python3 python3-pip \
        gawk sed grep findutils diffutils coreutils util-linux \
        less procps psmisc iproute2 socat can-utils xvfb \
 && rm -rf /var/lib/apt/lists/*

ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

# -----------------------------------------------------------------------------
# ARM GNU toolchain 14.2.rel1 - identical to CI (carlosperate/arm-none-eabi-gcc)
# -----------------------------------------------------------------------------
RUN set -eux; \
    dir="arm-gnu-toolchain-${ARM_GCC_TAG}-x86_64-arm-none-eabi"; \
    url="https://github.com/rusefi/build_support/raw/master/${dir}.tar.xz"; \
    mkdir -p /opt/arm-gcc; \
    curl -fsSL --retry 3 -o /tmp/toolchain.tar.xz "${url}"; \
    tar -xJf /tmp/toolchain.tar.xz -C /opt/arm-gcc; \
    rm -f /tmp/toolchain.tar.xz; \
    echo "${ARM_LD_MD5}  /opt/arm-gcc/${dir}/bin/arm-none-eabi-ld" | md5sum -c -

# /usr/sbin is needed for mkfs.fat/fatlabel (create_image.sh appends it itself,
# but a plain non-login shell should have it as well)
ENV PATH="/opt/arm-gcc/arm-gnu-toolchain-${ARM_GCC_TAG}-x86_64-arm-none-eabi/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# -----------------------------------------------------------------------------
# Non-root user with the host UID/GID
#
# The ubuntu:24.04 base image already ships an "ubuntu" user with UID/GID 1000,
# which would collide with the usual WSL UID - so remove it first.
# -----------------------------------------------------------------------------
RUN set -eux; \
    if id -u ubuntu >/dev/null 2>&1; then userdel -r -f ubuntu || true; fi; \
    if getent group ubuntu >/dev/null 2>&1; then groupdel ubuntu || true; fi; \
    groupadd -g "${USER_GID}" "${USER_NAME}"; \
    useradd -m -u "${USER_UID}" -g "${USER_GID}" -s /bin/bash "${USER_NAME}"; \
    mkdir -p /opt/gradle-home "/home/${USER_NAME}/.ccache"; \
    chown -R "${USER_UID}:${USER_GID}" /opt/gradle-home "/home/${USER_NAME}/.ccache"

# Gradle and ccache caches live outside the repo so they survive rebuilds
# (docker-compose mounts named volumes there).
ENV GRADLE_USER_HOME=/opt/gradle-home \
    CCACHE_DIR="/home/${USER_NAME}/.ccache" \
    CCACHE_MAXSIZE=5G

# Optional pre-warm: bake the Gradle/codegen jars into the image so that the
# first build inside the container does not need network access. Enable it by
# building with the repo root as context (docker-compose uses context: ..).
# RUN --mount=type=bind,source=.,target=/warm cd /warm && ./gradlew --no-daemon \
#       :config_definition:shadowJar :config_definition_base:shadowJar \
#       :enum_to_string:shadowJar :ts_plugin_launcher:shadowJar \
#       :gcc_map_reader:shadowJar :openblt_wipe_generator:shadowJar

USER ${USER_NAME}
WORKDIR /work
CMD ["/bin/bash"]
