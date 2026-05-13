#!/usr/bin/env bash
# Install LaunchAgent: runs kb-sync-and-notify.sh daily at 00:00 and 12:00 local time.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENT_DIR="${HOME}/Library/LaunchAgents"
PLIST_NAME="com.luxops.kb-refresh.plist"
SRC="${ROOT}/scripts/launchd/${PLIST_NAME}"
DEST="${AGENT_DIR}/${PLIST_NAME}"

mkdir -p "${AGENT_DIR}"
sed -e "s|LUXOPS_ROOT_REPLACE|${ROOT}|g" -e "s|LUXOPS_HOME_REPLACE|${HOME}|g" "${SRC}" >"${DEST}"
chmod 644 "${DEST}"

launchctl bootout "gui/$(id -u)" "${DEST}" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "${DEST}"

echo "Installed ${DEST}"
echo "Logs: ${HOME}/Library/Logs/luxops-kb-sync.log"
echo "Uninstall: launchctl bootout gui/$(id -u) ${DEST} && rm ${DEST}"
