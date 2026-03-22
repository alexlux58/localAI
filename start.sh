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

ensure_ollama() {
  if wait_for_ollama 3; then
    log "Ollama is already responding at ${OLLAMA_URL}"
    return 0
  fi

  if ! command -v ollama >/dev/null 2>&1; then
    log "ERROR: ollama not found. Install from https://ollama.com or: curl -fsSL https://ollama.com/install.sh | sh"
    exit 1
  fi

  if [[ "$(uname -s)" == "Darwin" ]] && [[ -d "/Applications/Ollama.app" ]]; then
    log "Starting Ollama.app…"
    open -a Ollama
    if wait_for_ollama 60; then
      return 0
    fi
    log "WARN: Ollama.app did not become ready in time; check the Ollama menu bar app."
    exit 1
  fi

  log "Starting ollama serve in background (logs: ${LOG_DIR}/ollama.log)…"
  nohup env OLLAMA_HOST=127.0.0.1:11434 ollama serve >>"${LOG_DIR}/ollama.log" 2>&1 &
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

ensure_models() {
  if ! ollama list 2>/dev/null | grep -q 'luxops'; then
    log "Custom model 'luxops' not found. Run once: ./setup-models.sh"
  fi
}

ensure_ollama
ensure_docker

log "Starting Open WebUI (http://localhost:3000)…"
docker compose -f "${ROOT}/docker/docker-compose.yml" up -d

if docker ps --format '{{.Names}}' | grep -q '^open-webui$'; then
  log "Open WebUI container is up."
else
  log "WARN: open-webui container not listed as running; try: docker compose -f ${ROOT}/docker/docker-compose.yml logs"
fi

ensure_models
log "Done. Open http://localhost:3000 — Ollama API: ${OLLAMA_URL}"
