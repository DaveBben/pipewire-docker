# syntax=docker/dockerfile:1.7
FROM debian:12 AS runtime
LABEL org.opencontainers.image.base.name="docker.io/library/debian:12"

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV  DEBIAN_FRONTEND=noninteractive

# Add “Trixie” repo
# Currently, the latest ROC tools are available in Trixie
# but have not made their way into bookworm. Maybe at some
# point this can be updated. But just use “Trixie” repo for now.
# Not sure if there are any reverse ramifications but it seems to
# work fine. 
RUN echo 'deb http://deb.debian.org/debian trixie main' >  /etc/apt/sources.list.d/trixie.list \
 && printf 'Package: *\nPin: release n=trixie\nPin-Priority: 90\n' \
      > /etc/apt/preferences.d/limit-trixie

RUN --mount=type=cache,target=/var/cache/apt \
    --mount=type=cache,target=/var/lib/apt \
    apt-get update && \
    # 1) normal Bookworm packages
    apt-get install -y --no-install-recommends \
        pipewire-audio wireplumber pipewire-pulse alsa-utils rtkit \
        dbus-x11 tini && \
    # 2) Trixie-only packages
    apt-get install -y --no-install-recommends -t trixie \
        libroc0.4 roc-toolkit-tools libpipewire-0.3-modules && \
    apt-get clean && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*


# drop root
ARG  APP_USER=pipeuser
ARG  APP_UID=1000
RUN groupadd --gid ${APP_UID} ${APP_USER} \
 &&  useradd  --uid ${APP_UID} --gid ${APP_UID} --create-home --shell /usr/sbin/nologin ${APP_USER}

# Runtime directories & minimal state 
ENV  XDG_RUNTIME_DIR=/tmp/runtime
RUN mkdir -p ${XDG_RUNTIME_DIR} /run/dbus && \
    chown -R ${APP_USER}:${APP_USER} ${XDG_RUNTIME_DIR} /run/dbus

# User Home setup
WORKDIR /home/${APP_USER}
RUN mkdir -p /home/${APP_USER}/.config/pipewire/pipewire.conf.d && \
    chown -R ${APP_USER}:${APP_USER} /home/${APP_USER}/.config
COPY --chown=${APP_USER}:${APP_USER} --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]

# HEALTHCHECK fails if PipeWire is running
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD wpctl status | grep -q "Audio" || exit 1


# Provide hint not to override health check
ONBUILD RUN echo "Inheriting ENTRYPOINT from base.  Do not override it unless you need to!"

CMD ["bash"]
