#!/usr/bin/env bash
# Pull base models and build the luxops custom model (run after Ollama is up)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

OLLAMA="$(ollama_bin || true)"
if [[ -z "${OLLAMA}" ]]; then
  echo "The ollama CLI is not on your PATH. ./start.sh can use Ollama.app, but pulls require the CLI." >&2
  echo "Fix: curl -fsSL https://ollama.com/install.sh | sh   or add Homebrew's ollama to PATH." >&2
  exit 1
fi

if ! curl -sf http://127.0.0.1:11434/api/tags >/dev/null; then
  echo "Ollama is not reachable on 127.0.0.1:11434. Run ./start.sh or open Ollama.app first." >&2
  exit 1
fi

echo "Pulling models (this may take a while)…"
"${OLLAMA}" pull qwen3:8b
"${OLLAMA}" pull qwen2.5-coder:7b
"${OLLAMA}" pull embeddinggemma

echo "Building custom model luxops…"
"${OLLAMA}" create luxops -f "${ROOT}/Modelfile"

echo "Done. Installed models:"
"${OLLAMA}" list
