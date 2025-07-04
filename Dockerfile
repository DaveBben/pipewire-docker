# syntax=docker/dockerfile:1.7
FROM debian:12 AS builder
LABEL org.opencontainers.image.title  = "PipeWire-ROC builder"


SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
ENV  DEBIAN_FRONTEND=noninteractive

ARG PIPEWIRE_VERSION=1.4
ARG ROC_VERSION=v0.4.0

# -----------------------------------------------------------------------------
# Build dependencies
# -----------------------------------------------------------------------------
RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      build-essential cmake meson ninja-build pkg-config \
      git wget curl ca-certificates   \
      libuv1-dev libunwind-dev libspeexdsp-dev libsox-dev libssl-dev \
      libsndfile-dev libpulse-dev libasound2-dev \
      libavcodec-dev libavformat-dev libva-dev \
      libgstreamer1.0-dev libglib2.0-dev \
      libdbus-1-dev libdbus-glib-1-dev libudev-dev \
      libx11-dev unzip\
      autoconf automake libtool intltool scons ragel gengetopt \
      python3-pip python3-docutils && \
    rm -rf /var/lib/apt/lists/*


WORKDIR /src

# -----------------------------------------------------------------------------
# Build ROC toolkit
# -----------------------------------------------------------------------------
ARG ROC_VERSION=v0.4.0
ARG ROC_URL=https://github.com/roc-streaming/roc-toolkit/archive/refs/tags

# Download
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        unzip \
        curl \
        ca-certificates \
        scons && \
    \
    curl -fsSL "${ROC_URL}/${ROC_VERSION}.zip" -o /tmp/roc.zip && \
    mkdir -p /opt && \
    unzip -q /tmp/roc.zip -d /opt && \
    rm /tmp/roc.zip && \
    \
    rm -rf /var/lib/apt/lists/*

# BUild
RUN SRC_DIR="$(find /opt -maxdepth 1 -type d -name 'roc-toolkit-*')" && \
    cd "${SRC_DIR}" && \
    scons -Q --build-3rdparty=openfec && \
    DESTDIR=/roc-install scons -Q --build-3rdparty=openfec install && \
    \
    # optional: drop sources after install to save space
    rm -rf "${SRC_DIR}"

# Expose ROC to the system so Meson can find it
RUN cp -a /roc-install/usr/* /usr/ && ldconfig

# -----------------------------------------------------------------------------
# Build PipeWire
# -----------------------------------------------------------------------------
ARG PW_URL=https://gitlab.freedesktop.org/pipewire/pipewire.git
RUN git clone --depth=1 --branch ${PIPEWIRE_VERSION} "${PW_URL}" pipewire && \
    cd pipewire && \
    meson setup builddir &&\
    meson configure builddir -Dprefix=/usr && \
    meson compile  -C builddir --verbose -j"$(nproc)" && \
    meson install  -C builddir --destdir /pw-install

###############################################################################
# Copy the ROC ⇢ PipeWire modules into the runtime path
###############################################################################
RUN set -euo pipefail && \
    DEB_MULTIARCH="$(dpkg-architecture -qDEB_HOST_MULTIARCH)" && \
    SRC_DIR="/pw-install/usr/lib/${DEB_MULTIARCH}/pipewire-0.3" && \
    DST_DIR="/usr/lib/${DEB_MULTIARCH}/pipewire-0.3" && \
    mkdir -p "${DST_DIR}" && \
    # copy both sink + source modules in one go
    install -m644 "${SRC_DIR}"/libpipewire-module-roc-*.so "${DST_DIR}/"

# ────────────────────────────────────────────────────────────────
#  Runtime stage 
# ────────────────────────────────────────────────────────────────
FROM debian:12-slim AS runtime

LABEL org.opencontainers.image.title="PipeWire-ROC runtime (${DEBIAN_RELEASE})"

SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
ENV  DEBIAN_FRONTEND=noninteractive

# -----------------------------------------------------------------------------
# Runtime libraries only
# -----------------------------------------------------------------------------
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      libpipewire-0.3-0 libpipewire-0.3-modules \
      libspa-0.2-modules \
      libsndfile1 libspeexdsp1 libuv1 libunwind8 \
      tini dbus-user-session dbus-daemon \
      pipewire-pulse libpulse0 pulseaudio-utils \
      pipewire-bin rtkit dbus-x11 tini alsa-utils gosu && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
# Copy artifacts from builder
# -----------------------------------------------------------------------------
COPY --from=builder /roc-install/ /
COPY --from=builder /pw-install/  /

# -----------------------------------------------------------------------------
# Non-root user - uses gosu in EntryPoint to switch. Need to stay root for setup
# -----------------------------------------------------------------------------
ARG APP_USER=appuser
ARG APP_UID=1000
RUN groupadd --gid ${APP_UID} ${APP_USER} && \
    useradd  --uid ${APP_UID} --gid ${APP_UID} --create-home --shell /bin/bash ${APP_USER} \
    && mkdir -p /run/dbus
WORKDIR /home/${APP_USER}

# -----------------------------------------------------------------------------
#  Entrypoint
# -----------------------------------------------------------------------------
COPY --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
     CMD wpctl status | grep -q "Audio" || exit 1

CMD ["bash"]
