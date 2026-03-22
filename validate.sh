#!/usr/bin/env bash
# Quick health checks for LuxOps Copilot
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAIL=0

check() {
  local name="$1"
  shift
  if "$@"; then
    printf 'OK  %s\n' "$name"
  else
    printf 'FAIL %s\n' "$name"
    FAIL=1
  fi
}

check "Ollama API" curl -sf http://127.0.0.1:11434/api/tags >/dev/null
check "Docker daemon" sh -c 'command -v docker >/dev/null && docker info >/dev/null'
check "Open WebUI port 3000" curl -sf -o /dev/null http://127.0.0.1:3000
check "luxops model" sh -c 'curl -sf http://127.0.0.1:11434/api/tags | grep -q luxops'
check "ask script + jq" sh -c 'command -v jq >/dev/null && test -x "${ROOT}/scripts/ask"'

if [[ "$FAIL" -eq 0 ]]; then
  echo "All checks passed."
else
  echo "Some checks failed. Start stack: ./start.sh  |  Models: ./setup-models.sh" >&2
  exit 1
fi
