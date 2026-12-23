#!/bin/sh
set -eu

CONFIG_PATH="${MCUI_AGENT_CONFIG:-/var/lib/mcui-agent/agent.json}"
DATA_DIR="${MCUI_AGENT_DATA_DIR:-/var/lib/mcui-agent}"
BIN="/usr/local/bin/mcui-agent"

MASTER_URL="${MCUI_MASTER_URL:-}"
ENROLL_TOKEN="${MCUI_ENROLL_TOKEN:-}"
ENROLL_TOKEN_FILE="${MCUI_ENROLL_TOKEN_FILE:-}"
INSECURE="${MCUI_INSECURE_TLS:-0}"

if [ $# -gt 0 ]; then
  case "$1" in
    run|start) shift ;;
  esac
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --master|--token|--token-file|--config|--data-dir)
      if [ $# -lt 2 ] || [ -z "$2" ]; then
        echo "Error: $1 requires a value" >&2
        exit 1
      fi
      case "$1" in
        --master) MASTER_URL="$2" ;;
        --token) ENROLL_TOKEN="$2" ;;
        --token-file) ENROLL_TOKEN_FILE="$2" ;;
        --config) CONFIG_PATH="$2" ;;
        --data-dir) DATA_DIR="$2" ;;
      esac
      shift 2 ;;
    --insecure) INSECURE=1; shift ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

if [ -n "$ENROLL_TOKEN_FILE" ] && [ -z "$ENROLL_TOKEN" ]; then
  if [ ! -r "$ENROLL_TOKEN_FILE" ]; then
    echo "Error: enrollment token file is not readable: ${ENROLL_TOKEN_FILE}" >&2
    exit 1
  fi
  ENROLL_TOKEN=$(tr -d '\r\n' <"$ENROLL_TOKEN_FILE")
fi

if [ -z "$MASTER_URL" ] && [ -f "$CONFIG_PATH" ]; then
  MASTER_URL=$(sed -n 's/.*"masterUrl"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$CONFIG_PATH" | head -n 1)
fi
if [ -z "$MASTER_URL" ]; then
  echo "Error: --master / MCUI_MASTER_URL is required on first start" >&2
  exit 1
fi

if [ ! -f "$CONFIG_PATH" ]; then
  if [ -z "$ENROLL_TOKEN" ]; then
    echo "Error: first start requires an enrollment token (--token, MCUI_ENROLL_TOKEN, or MCUI_ENROLL_TOKEN_FILE)" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$CONFIG_PATH")" "$DATA_DIR"
  chmod 700 "$(dirname "$CONFIG_PATH")" "$DATA_DIR"
  insecure_json="false"
  if [ "$INSECURE" = "1" ] || [ "$INSECURE" = "true" ]; then
    insecure_json="true"
  fi
  umask 077
  cat >"$CONFIG_PATH" <<EOF
{
  "masterUrl": "${MASTER_URL}",
  "enrollToken": "${ENROLL_TOKEN}",
  "dataDir": "${DATA_DIR}",
  "insecureTls": ${insecure_json}
}
EOF
  chmod 600 "$CONFIG_PATH"
fi

mkdir -p "$DATA_DIR"
chmod 700 "$DATA_DIR"

# Keep the running binary inside the data volume so self-updates from the
# master survive container recreation (docker rm / compose up --force-recreate).
# The image binary is only copied when the volume has none or the image's copy
# is newer (e.g. after pulling a newer image), preserving a panel self-update.
PERSISTED_BIN="$DATA_DIR/bin/mcui-agent"
if [ -f "$BIN" ]; then
  need_sync=0
  if [ ! -f "$PERSISTED_BIN" ]; then
    need_sync=1
  else
    img_mtime=$(stat -c %Y "$BIN" 2>/dev/null || echo 0)
    vol_mtime=$(stat -c %Y "$PERSISTED_BIN" 2>/dev/null || echo 0)
    if [ "$img_mtime" -gt "$vol_mtime" ]; then
      need_sync=1
    fi
  fi
  if [ "$need_sync" = "1" ]; then
    mkdir -p "$(dirname "$PERSISTED_BIN")"
    cp -p "$BIN" "$PERSISTED_BIN"
    chmod 755 "$PERSISTED_BIN"
  fi
fi
if [ -x "$PERSISTED_BIN" ]; then
  BIN="$PERSISTED_BIN"
fi

# Tsubasa gateway mode writes net.ipv4.ip_forward (and IPv6 forwarding) under
# /proc/sys, which Docker mounts read-only even with NET_ADMIN. With SYS_ADMIN
# we can remount it writable; without it the remount fails and is ignored.
# BusyBox mount needs the explicit fstype/source form: a bare remount path
# lookup fails on the symlinked /proc/mounts inside the container.
mount -o remount,rw -t proc proc /proc/sys 2>/dev/null || true

set -- -config "$CONFIG_PATH" -data-dir "$DATA_DIR"
if [ "$INSECURE" = "1" ] || [ "$INSECURE" = "true" ]; then
  set -- "$@" -insecure
fi

exec "$BIN" "$@"
