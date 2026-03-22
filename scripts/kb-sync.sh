#!/usr/bin/env bash
# Refresh knowledge/ingested from RSS, NVD, and configured URLs.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

VENV="${ROOT}/.venv-kb"
if [[ ! -d "${VENV}" ]]; then
  python3 -m venv "${VENV}"
fi
# shellcheck disable=SC1091
source "${VENV}/bin/activate"
pip install -q -r "${ROOT}/scripts/kb_ingest/requirements.txt"

if [[ -f "${ROOT}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${ROOT}/.env"
  set +a
fi

exec python "${ROOT}/scripts/kb_ingest/refresh_kb.py" --config "${ROOT}/config/knowledge_sources.yaml" "$@"
