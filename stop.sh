#!/usr/bin/env bash
# LuxOps Copilot — stop Open WebUI; optionally stop local Ollama
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() { printf '[luxops] %s\n' "$*"; }

stop_webui() {
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    log "Stopping Open WebUI…"
    ( cd "${ROOT}" && docker compose -f docker/docker-compose.yml down )
  else
    log "Docker not available; skipping Open WebUI stop (compose down)."
  fi
}

stop_ollama_cli() {
  # Only targets processes that look like `ollama serve` (not the GUI helper).
  local pid any=0
  while read -r pid; do
    [[ -n "${pid}" ]] || continue
    any=1
    log "Stopping ollama serve (PID ${pid})…"
    kill "${pid}" 2>/dev/null || true
  done < <(pgrep -f 'ollama serve' 2>/dev/null || true)
  if [[ "${any}" -eq 0 ]]; then
    log "No ollama serve process found (CLI mode)."
    return 0
  fi
  sleep 1
  while read -r pid; do
    [[ -n "${pid}" ]] || continue
    log "Force killing remaining ollama serve (PID ${pid})…"
    kill -9 "${pid}" 2>/dev/null || true
  done < <(pgrep -f 'ollama serve' 2>/dev/null || true)
}

stop_ollama_app() {
  if [[ "$(uname -s)" == "Darwin" ]] && pgrep -xq Ollama 2>/dev/null; then
    log "Quitting Ollama.app…"
    osascript -e 'quit app "Ollama"' 2>/dev/null || true
  fi
}

usage() {
  cat <<'EOF'
Usage: ./stop.sh              Stop Open WebUI only (Ollama keeps running).
       ./stop.sh --ollama     Also quit Ollama.app (macOS) and stop `ollama serve`.
       ./stop.sh --serve-only Only stop `ollama serve` (no Docker, no app quit).
EOF
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  --serve-only)
    stop_ollama_cli
    log "Done."
    exit 0
    ;;
  --ollama)
    stop_webui
    stop_ollama_cli
    stop_ollama_app
    log "Stopped WebUI and attempted to stop Ollama."
    exit 0
    ;;
  "")
    stop_webui
    log "Stopped Open WebUI. Ollama left running (use ./stop.sh --ollama to stop it)."
    ;;
  *)
    log "Unknown option: $1"
    usage
    exit 1
    ;;
esac
