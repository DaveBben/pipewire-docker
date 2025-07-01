#!/usr/bin/env bash
set -euo pipefail

# PART 1: EXECUTED AS ROOT #####################################################

# Define runtime directories. Use PIPEWIRE_RUNTIME_DIR if set, otherwise default.
export PIPEWIRE_RUNTIME_DIR="${PIPEWIRE_RUNTIME_DIR:-/run/pipewire}"
export XDG_RUNTIME_DIR="${PIPEWIRE_RUNTIME_DIR}" # Keep XDG dir in sync for compatibility

# Create runtime directories at startup to ensure they exist
echo "Ensuring runtime directories exist..."
mkdir -p "${PIPEWIRE_RUNTIME_DIR}" /run/dbus

export DISABLE_RTKIT=y
echo "Starting system D-Bus as root..."
dbus-daemon --system --fork --nopidfile

# Determine user and group IDs
# Fallback to default ID if not specified during runetime
USER_ID=${PUID:-1000}
GROUP_ID=${PGID:-1000}
AUDIO_GROUP_ID=${AUDIO_GID:-29} # 29 is 'audio' in Debian
APP_USER=appuser

# Modify the default appuser to match the runtime UID and GID.
echo "Updating 'appuser' to use UID: ${USER_ID} and GID: ${GROUP_ID}..."
groupmod -o -g "${GROUP_ID}" "${APP_USER}"
usermod -o -u "${USER_ID}" -g "${GROUP_ID}" "${APP_USER}"

# Ensure the user is in the audio group, creating it if necessary
if ! getent group "${AUDIO_GROUP_ID}" >/dev/null; then
    groupadd -g "${AUDIO_GROUP_ID}" audio
fi

# Always make sure the user is in the audio group
usermod -aG audio "${APP_USER}"

# Fix permissions: Give the new user ownership of their home and runtime dirs
echo "Setting permissions for user ${USER_ID}..."
chown -R "${USER_ID}:${GROUP_ID}" "/home/${APP_USER}"
chown -R "${USER_ID}:${GROUP_ID}" "${XDG_RUNTIME_DIR}"

# Export variables so the sub-shell run by gosu can see them
export AUTO_LINK_SOURCE="${AUTO_LINK_SOURCE:-}"
export AUTO_LINK_TARGET="${AUTO_LINK_TARGET:-}"

# PART 2: SWITCH TO NON-ROOT USER AND EXECUTE THE REST ########################

echo "Switching to user ${USER_ID}:${GROUP_ID} to start PipeWire and application..."

# This single command now switches user and runs all subsequent logic
exec gosu "${USER_ID}" bash -c '
set -euo pipefail

# Start user-level D-Bus session
eval "$(dbus-launch --sh-syntax)"

# Start PipeWire stack in the background
echo "[entrypoint] PipeWire stack launched"
pipewire &
wireplumber &
pipewire-pulse &

# Handle Autolink
if [[ -n "${AUTO_LINK_SOURCE}" && -n "${AUTO_LINK_TARGET}" ]]; then
  echo "[entrypoint] Waiting for WirePlumber graph to link ${AUTO_LINK_SOURCE} → ${AUTO_LINK_TARGET} …"
  
  # Wait up to 60 seconds for BOTH nodes to appear
  for i in {1..60}; do
    # Check if both source and target are listed by pw-cli
    if pw-cli ls | grep "${AUTO_LINK_SOURCE}"; then
      echo "[entrypoint] Node found. Attempting to link..."
      # the sleep is a bit hackish but seems to make it stable
      sleep 5
      if pw-link "${AUTO_LINK_SOURCE}" "${AUTO_LINK_TARGET}"; then
        echo "[entrypoint] Successfully linked ${AUTO_LINK_SOURCE} → ${AUTO_LINK_TARGET}"
        break # Exit the loop on success
      else
        echo "[entrypoint] Nodes found, but link failed. Will retry..."
      fi
    fi
    
    # If we are on the last iteration and it still has not worked, print an error.
    if [ "$i" -eq 60 ]; then
      echo "[entrypoint] ERROR: Timed out waiting to link nodes." >&2
      break
    fi
    
    sleep 1
  done
fi

# Hand off to the container'"'"'s CMD
echo "[entrypoint] Handing off to CMD: $@"
exec "$@"
' -- "$@"