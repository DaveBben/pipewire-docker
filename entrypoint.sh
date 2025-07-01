#!/usr/bin/env bash
set -euo pipefail


CFG_DIR="$HOME/.config/pipewire/pipewire.conf.d"

###############################################################################
# Environment & D-Bus
###############################################################################
export DISABLE_RTKIT=y
mkdir -p "$XDG_RUNTIME_DIR" /run/dbus

dbus-daemon --system --fork 
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS

###############################################################################
# Start PipeWire stack
###############################################################################
pipewire & 
wireplumber &
pipewire-pulse &
echo "[entrypoint] PipeWire stack launched"


###############################################################################
#  Handle Autolink
###############################################################################
AUTO_LINK_SOURCE="${AUTO_LINK_SOURCE:-}"
AUTO_LINK_TARGET="${AUTO_LINK_TARGET:-}"

if [[ -n "${AUTO_LINK_SOURCE}" && -n "${AUTO_LINK_TARGET}" ]]; then
  echo "[entrypoint] Waiting for WirePlumber graph to link ${AUTO_LINK_SOURCE} → ${AUTO_LINK_TARGET} …"
  for i in {1..30}; do
    sleep 1
    if pw-cli ls | grep -q "${AUTO_LINK_TARGET}"; then
      pw-link "${AUTO_LINK_SOURCE}" "${AUTO_LINK_TARGET}" && \
      echo "[entrypoint] Linked ${AUTO_LINK_SOURCE} → ${AUTO_LINK_TARGET}"
      break
    fi
  done
fi


###############################################################################
# Hand off to CMD
###############################################################################
exec "$@"
