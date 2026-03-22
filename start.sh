#!/usr/bin/env bash
# LuxOps Copilot — start Ollama (if needed) and Open WebUI
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OLLAMA_URL="${OLLAMA_URL:-http://127.0.0.1:11434}"
LOG_DIR="${LUXOPS_LOG_DIR:-$HOME/Library/Logs/luxops-copilot}"
mkdir -p "$LOG_DIR"

log() { printf '[luxops] %s\n' "$*"; }

wait_for_ollama() {
  local max="${1:-45}"
  local i=0
  while (( i < max )); do
    if curl -sf "${OLLAMA_URL}/api/tags" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
    ((i++)) || true
  done
  return 1
}

ollama_bin() {
  if command -v ollama >/dev/null 2>&1; then
    command -v ollama
    return 0
  fi
  local p
  for p in /opt/homebrew/bin/ollama /usr/local/bin/ollama; do
    if [[ -x "$p" ]]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

refresh_path_for_ollama() {
  PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"
  export PATH
  hash -r 2>/dev/null || true
}

# When Ollama.app and CLI are both missing on macOS, run https://ollama.com/install.sh
# Non-interactive: LUXOPS_AUTO_INSTALL_OLLAMA=1 ./start.sh
install_ollama_darwin() {
  if ! command -v curl >/dev/null 2>&1; then
    log "ERROR: curl not found; cannot run the Ollama installer."
    return 1
  fi
  if [[ "${LUXOPS_AUTO_INSTALL_OLLAMA:-}" == "1" ]]; then
    log "LUXOPS_AUTO_INSTALL_OLLAMA=1 — running official Ollama installer…"
    if curl -fsSL https://ollama.com/install.sh | sh; then
      return 0
    fi
    log "Installer exited with an error."
    return 1
  fi
  if [[ ! -t 0 ]]; then
    log "Ollama is not installed. Open a terminal (TTY) and run ./start.sh again,"
    log "or run: LUXOPS_AUTO_INSTALL_OLLAMA=1 ./start.sh"
    return 1
  fi
  local ans
  read -r -p "[luxops] Ollama not found. Run official installer (ollama.com/install.sh)? [y/N] " ans || true
  case "${ans}" in
    y|Y|yes|YES)
      log "Downloading and running installer…"
      if curl -fsSL https://ollama.com/install.sh | sh; then
        return 0
      fi
      log "Installer exited with an error."
      return 1
      ;;
    *)
      log "Skipped. Install manually: https://ollama.com/download"
      return 1
      ;;
  esac
}

ensure_ollama() {
  if wait_for_ollama 3; then
    log "Ollama is already responding at ${OLLAMA_URL}"
    return 0
  fi

  local ob
  ob="$(ollama_bin || true)"

  if [[ "$(uname -s)" == "Darwin" ]] && [[ ! -d "/Applications/Ollama.app" ]] && [[ -z "${ob}" ]]; then
    if install_ollama_darwin; then
      refresh_path_for_ollama
      ob="$(ollama_bin || true)"
    else
      log "ERROR: Ollama is still not installed."
      exit 1
    fi
  fi

  # Mac app: starts the local API (works even when `ollama` is not on PATH yet).
  if [[ "$(uname -s)" == "Darwin" ]] && [[ -d "/Applications/Ollama.app" ]]; then
    log "Starting Ollama.app…"
    open -a Ollama
    if wait_for_ollama 90; then
      return 0
    fi
    log "WARN: Ollama.app did not become ready in time. Open Ollama from Applications and wait for the menu bar icon, then run ./start.sh again."
    exit 1
  fi

  if [[ -z "${ob}" ]]; then
    ob="$(ollama_bin || true)"
  fi
  if [[ -z "${ob}" ]]; then
    log "ERROR: Ollama is not running and no ollama CLI was found."
    log "macOS: install from https://ollama.com/download — Linux: curl -fsSL https://ollama.com/install.sh | sh"
    exit 1
  fi

  log "Starting ollama serve in background (logs: ${LOG_DIR}/ollama.log)…"
  nohup env OLLAMA_HOST=127.0.0.1:11434 "${ob}" serve >>"${LOG_DIR}/ollama.log" 2>&1 &
  if wait_for_ollama 45; then
    return 0
  fi
  log "ERROR: ollama serve failed to listen on 11434. See ${LOG_DIR}/ollama.log"
  exit 1
}

ensure_docker() {
  if ! command -v docker >/dev/null 2>&1; then
    log "ERROR: docker not found. Install Docker Desktop for Mac or use pip install open-webui instead."
    exit 1
  fi
  if ! docker info >/dev/null 2>&1; then
    log "ERROR: Docker daemon not running. Open Docker Desktop and retry."
    exit 1
  fi
}

model_count_from_tags() {
  local tags="$1"
  [[ -n "${tags}" ]] || {
    echo 0
    return
  }
  if command -v jq >/dev/null 2>&1; then
    echo "${tags}" | jq -r '.models | length // 0' 2>/dev/null || echo 0
    return
  fi
  python3 -c "import json,sys; d=json.load(sys.stdin); print(len(d.get('models') or []))" <<<"${tags}" 2>/dev/null || echo 0
}

ensure_models() {
  local tags
  tags="$(curl -sf "${OLLAMA_URL}/api/tags" 2>/dev/null || true)"
  local n
  n="$(model_count_from_tags "${tags}")"
  if [[ "${n}" == "0" ]]; then
    log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    log "No models in Ollama yet — Open WebUI’s model list will be EMPTY."
    log "Download models + build luxops (needs ollama CLI, ~10+ GB):"
    log "  ./setup-models.sh"
    log "Then refresh the browser. Check: ollama list"
    log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    return
  fi
  if ! grep -q 'luxops' <<<"${tags}"; then
    log "Custom model 'luxops' not found. Run once: ./setup-models.sh"
  fi
}

ensure_ollama
ensure_docker

log "Starting Open WebUI…"
(
  cd "${ROOT}"
  docker compose -f docker/docker-compose.yml up -d
)

if docker ps --format '{{.Names}}' | grep -q '^open-webui$'; then
  log "Open WebUI container is up."
else
  log "WARN: open-webui container not listed as running; try: (cd \"${ROOT}\" && docker compose -f docker/docker-compose.yml logs)"
fi

ensure_models
log "Done — Ollama API: ${OLLAMA_URL}"
log "Open WebUI on this Mac: http://localhost:3000"
if [[ -f "${ROOT}/.env" ]] && grep -q '^WEBUI_URL=' "${ROOT}/.env" 2>/dev/null; then
  # shellcheck source=/dev/null
  WEBUI_URL_FROM_ENV="$(grep -m1 '^WEBUI_URL=' "${ROOT}/.env" | cut -d= -f2- | tr -d '\r')"
  log "LAN / bookmark URL (from .env): ${WEBUI_URL_FROM_ENV}"
fi
