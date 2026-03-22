# LuxOps Copilot

Local AI stack for network, systems, security, DevOps, and coding on macOS (Apple Silicon friendly).

## Stack

- **Ollama** — local inference at `http://127.0.0.1:11434`
- **Open WebUI** — browser UI at `http://localhost:3000`
- **Continue** — copy `continue/config.yaml` to `~/.continue/config.yaml` in Cursor/VS Code

## Quick start

1. Install [Homebrew](https://brew.sh), [Ollama](https://ollama.com), and [Docker Desktop](https://www.docker.com/products/docker-desktop/) (for Open WebUI).

2. From this directory:

   ```bash
   chmod +x start.sh stop.sh setup-models.sh validate.sh scripts/ask
   ./start.sh
   ./setup-models.sh
   ```

3. Open [http://localhost:3000](http://localhost:3000), create the first admin user, set **Admin → Settings → Documents** embedding model to `embeddinggemma`, upload files from `knowledge/`.

4. Install the **Continue** extension and point it at the bundled `continue/config.yaml` (copy to `~/.continue/config.yaml`).

## Scripts

| Script | Purpose |
|--------|---------|
| `./start.sh` | Ensure Ollama is up, then `docker compose up -d` for Open WebUI |
| `./stop.sh` | `docker compose down` for Open WebUI; leaves Ollama running |
| `./stop.sh --ollama` | Also quit Ollama.app / stop `ollama serve` |
| `./setup-models.sh` | `ollama pull` + `ollama create luxops` from `Modelfile` |
| `./validate.sh` | Curl/checks for API, UI, and `luxops` model |

## Project layout

- `knowledge/` — runbooks and docs for RAG (sanitize secrets before upload)
- `prompts/` — reusable prompt templates
- `scripts/ask` — CLI: `scripts/ask 'your question'` (needs `jq`, model `luxops`)
- `scripts/api/local_llm.py` — Python client (`pip install -r scripts/api/requirements.txt`)

## Optional: Python venv for `local_llm.py`

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r scripts/api/requirements.txt
python scripts/api/local_llm.py "Summarize a secure nginx TLS config."
```

## Security notes

- Keep Ollama on localhost unless you intend LAN exposure.
- Do not expose port 3000 to the internet without auth hardening.
- Strip secrets from anything you upload to the knowledge base.
