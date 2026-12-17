#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
INTERVAL="hourly"
ENABLE_TIMER=false
ENABLE_SERVER=false
BUN_BIN="${BUN_BIN:-$(command -v bun || echo /root/.bun/bin/bun)}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --interval)
      INTERVAL="$2"
      shift 2
      ;;
    --enable-timer)
      ENABLE_TIMER=true
      shift
      ;;
    --enable-server)
      ENABLE_SERVER=true
      shift
      ;;
    --bun)
      BUN_BIN="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--interval <OnCalendar>] [--enable-server] [--enable-timer] [--bun <path>]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ ! -x "${BUN_BIN}" ]]; then
  echo "bun executable not found at: ${BUN_BIN}" >&2
  exit 1
fi

render_unit() {
  local src="$1"
  local dst="$2"
  sed \
    -e "s|__WORKDIR__|${SERVER_DIR}|g" \
    -e "s|__BUN_BIN__|${BUN_BIN}|g" \
    -e "s|__ON_CALENDAR__|${INTERVAL}|g" \
    "${src}" > "${dst}"
}

render_unit "${SCRIPT_DIR}/messages-box-server.service" /etc/systemd/system/messages-box-server.service
render_unit "${SCRIPT_DIR}/messages-box-sender.service" /etc/systemd/system/messages-box-sender.service
render_unit "${SCRIPT_DIR}/messages-box-sender.timer" /etc/systemd/system/messages-box-sender.timer

if [[ ! -f /etc/messages-box-server.env ]]; then
  cp "${SERVER_DIR}/.env.example" /etc/messages-box-server.env
  chmod 600 /etc/messages-box-server.env
  echo "Created /etc/messages-box-server.env from template (please edit tokens before production use)."
fi

systemctl daemon-reload

if [[ "${ENABLE_SERVER}" == "true" ]]; then
  systemctl enable --now messages-box-server.service
fi

if [[ "${ENABLE_TIMER}" == "true" ]]; then
  systemctl enable --now messages-box-sender.timer
fi

echo "Installed systemd units for ${SERVER_DIR} (timer OnCalendar=${INTERVAL})."
