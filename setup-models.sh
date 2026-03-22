#!/usr/bin/env bash
# Pull base models and build the luxops custom model (run after Ollama is up)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v ollama >/dev/null 2>&1; then
  echo "Install Ollama first: https://ollama.com" >&2
  exit 1
fi

if ! curl -sf http://127.0.0.1:11434/api/tags >/dev/null; then
  echo "Ollama is not reachable on 127.0.0.1:11434. Run ./start.sh or open Ollama.app first." >&2
  exit 1
fi

echo "Pulling models (this may take a while)…"
ollama pull qwen3:8b
ollama pull qwen2.5-coder:7b
ollama pull embeddinggemma

echo "Building custom model luxops…"
ollama create luxops -f "${ROOT}/Modelfile"

echo "Done. ollama list:"
ollama list
