# LuxOps Copilot

Local AI stack for network, systems, security, DevOps, and coding on macOS (Apple Silicon friendly).

## Stack

- **Ollama** — local inference at `http://127.0.0.1:11434`
- **Open WebUI** — browser UI at `http://localhost:3000`
- **Continue** — copy `continue/config.yaml` to `~/.continue/config.yaml` in Cursor/VS Code

## Quick start

1. Install [Homebrew](https://brew.sh), [Ollama](https://ollama.com) (the **macOS app** is enough for `./start.sh`), and [Docker Desktop](https://www.docker.com/products/docker-desktop/) (for Open WebUI). For `./setup-models.sh` you need the **`ollama` CLI** on your PATH (same install page, or `brew install ollama`, or `curl -fsSL https://ollama.com/install.sh | sh`).

2. From this directory:

   ```bash
   chmod +x start.sh stop.sh setup-models.sh validate.sh scripts/ask scripts/kb-sync.sh scripts/kb-sync-and-notify.sh scripts/install-kb-launchagent.sh
   ./start.sh
   ```

3. **Install LLMs (required).** Ollama ships with **no models** until you pull them — Open WebUI will show an **empty model list** until this finishes:

   ```bash
   ./setup-models.sh
   ```

   This needs the **`ollama` CLI** on your `PATH` (see [Ollama download](https://ollama.com/download)) and downloads several gigabytes. Verify with `ollama list` (you should see `qwen3:8b`, `qwen2.5-coder:7b`, `embeddinggemma`, and `luxops`).

4. Open [http://localhost:3000](http://localhost:3000), create the first admin user, set **Admin → Settings → Documents** embedding model to `embeddinggemma`, upload files from `knowledge/`.

5. Install the **Continue** extension and point it at the bundled `continue/config.yaml` (copy to `~/.continue/config.yaml`).

### Open WebUI still shows no models?

- Confirm Ollama has models: `curl -s http://127.0.0.1:11434/api/tags | jq .` (or run `ollama list`).
- In Open WebUI: **Admin panel → Settings → Connections** (or **External APIs**) and ensure the Ollama URL is **`http://host.docker.internal:11434`** (this repo sets it via Docker; override only if you changed networking).
- Restart Open WebUI after `./setup-models.sh`: `./stop.sh && ./start.sh`.

## Keeping everything updated

Your “AI” has **four** moving parts: **runtime**, **model files**, **chat UI**, and **knowledge**.

| What | Why it matters | How to refresh |
|------|----------------|----------------|
| **Ollama** (app / CLI) | Bug fixes, Metal/backend improvements | macOS: update the **Ollama** app, or `brew upgrade ollama` if you use Homebrew. |
| **Models** (weights) | New quantizations, fixes, or you change `Modelfile` | `ollama pull qwen3:8b` (and other tags you use) — **pull again** anytime to refresh that tag. After editing `Modelfile`, run `ollama create luxops -f Modelfile` again. Re-run `./setup-models.sh` if you want the full set re-pulled. |
| **Open WebUI** | UI and RAG features | `./stop.sh` then `docker compose -f docker/docker-compose.yml pull` then `./start.sh` (run from this repo root so `.env` applies). |
| **Knowledge** (RSS, CVEs, your docs) | “Fresh” answers from news + runbooks | `./scripts/kb-sync.sh` on a schedule (see [Auto-growing knowledge base](#auto-growing-knowledge-base-rss-cves-downloads)); re-upload or refresh **Knowledge** in Open WebUI when you add lots of files. |
| **This repo + Continue** | Scripts and IDE config | `git pull` for LocalAI; update the **Continue** extension in Cursor/VS Code occasionally. |

**Practical rhythm:** once a week or month — update Ollama, `docker compose pull` for Open WebUI, `ollama pull` on the models you care about, and let **kb-sync** (or a manual run) handle news/CVE snapshots.

## Scripts

| Script | Purpose |
|--------|---------|
| `./start.sh` | Ensure Ollama is up, then `docker compose up -d` for Open WebUI. On macOS, if Ollama is missing, offers to run the [official installer](https://ollama.com/install.sh). Non-interactive: `LUXOPS_AUTO_INSTALL_OLLAMA=1 ./start.sh` |
| `./stop.sh` | `docker compose down` for Open WebUI; leaves Ollama running |
| `./stop.sh --ollama` | Also quit Ollama.app / stop `ollama serve` |
| `./setup-models.sh` | `ollama pull` + `ollama create luxops` from `Modelfile` |
| `./validate.sh` | Curl/checks for API, UI, and `luxops` model |
| `./scripts/kb-sync.sh` | Refresh `knowledge/ingested/` from RSS, NVD, and configured URLs |
| `./scripts/kb-sync-and-notify.sh` | Same as `kb-sync.sh`, then optional **email** (Resend) or **Slack-style webhook** (see `.env.example`) |
| `./scripts/install-kb-launchagent.sh` | **One-time:** install LaunchAgent for 00:00 and 12:00 — runs `kb-sync-and-notify.sh` |

## Project layout

- `knowledge/` — runbooks and docs for RAG (sanitize secrets before upload)
- `knowledge/ingested/` — auto-generated snapshots from `kb-sync.sh` (gitignored except `.gitkeep`)
- `config/knowledge_sources.yaml` — feeds, NVD options, and download URLs for the sync job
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

## Access from your LAN (same Wi‑Fi / subnet)

Open WebUI listens on **all interfaces** (`0.0.0.0:3000`). Other devices can use:

`http://<your-mac-lan-ip>:3000` (check **System Settings → Network**; DHCP may change it).

1. **Tell Open WebUI its public URL** (avoids broken links / WebSockets for LAN clients):

   ```bash
   cp .env.example .env
   # Edit WEBUI_URL to match your Mac’s LAN IP and port
   ./stop.sh && ./start.sh
   ```

2. **macOS firewall**: **System Settings → Network → Firewall → Options** and allow **incoming** connections for **Docker Desktop** (or temporarily disable the firewall to test).

3. **Security on a LAN**: anyone who can reach port 3000 can use the UI. In Open WebUI, use **Admin → Settings** to **turn off public signup**, use strong passwords, and treat this like internal tooling—not internet-facing.

Ollama stays on **localhost**; only this Mac’s Open WebUI talks to it via `host.docker.internal`. You do **not** need to expose port 11434 to the LAN.

## Auto-growing knowledge base (RSS, CVEs, downloads)

Open WebUI does **not** automatically read new files from disk; it uses what you **upload** or attach to collections. This repo includes a **refresh job** that writes markdown/text under `knowledge/ingested/` so you can **re-upload** that folder (or sync into a mounted volume later).

**What it does (by design)**

- **RSS / Atom** — fetches headlines and summaries from feeds you list in `config/knowledge_sources.yaml` (respect each publisher’s terms; no generic HTML scraping).
- **CVEs** — pulls recent entries from the **[NIST NVD JSON API](https://nvd.nist.gov/developers/start-ups)** (set `NVD_API_KEY` in `.env` for higher rate limits; [request a key](https://nvd.nist.gov/developers/request-an-api-key)).
- **URLs** — downloads **explicit** `https://` links (e.g. `raw.githubusercontent.com/...`) you add under `url_downloads` — safe extensions only (`.md`, `.txt`, `.yaml`, `.json`, …).

**Is cron / LaunchAgent already running?** **No.** Nothing is scheduled until **you** run `./scripts/install-kb-launchagent.sh` **or** add a **crontab** line yourself. The repo only ships the scripts.

**Run once (no email)**

```bash
chmod +x scripts/kb-sync.sh scripts/kb-sync-and-notify.sh scripts/install-kb-launchagent.sh
./scripts/kb-sync.sh          # add -v for debug
```

**Email (or Slack) after each scheduled run**

1. Copy `.env.example` → `.env` and set one of:
   - **Resend:** `RESEND_API_KEY`, `KB_NOTIFY_TO`, and usually `KB_NOTIFY_FROM` (see [Resend](https://resend.com) — test with `LuxOps <onboarding@resend.dev>`).
   - **Several inboxes:** comma-separated `KB_NOTIFY_TO` — **only works after you [verify a domain](https://resend.com/domains)** and set `KB_NOTIFY_FROM` to an address on that domain. With the default test sender `onboarding@resend.dev`, Resend **only allows your Resend signup email** as the recipient (you’ll see a 403 with that explanation if you add anyone else).
   - **Slack-style webhook:** `KB_NOTIFY_WEBHOOK_URL` (incoming webhook; body uses a `text` field).

2. **Test email only** (no RSS/CVE download — fast check that Resend + addresses work):

```bash
./scripts/kb-sync-and-notify.sh --test-notify
```

You should get a message with subject **`LuxOps notification test`**. Real runs use **`LuxOps knowledge sync — OK`** or **`FAILED`**, with the full sync log in the body.

If Resend returns **403**, read the JSON `message`. The usual case with `onboarding@resend.dev` is: **you can only send to the email address tied to your Resend account** until you verify a domain and change `from` to `something@yourdomain.com`. Resend also requires a **`User-Agent`** on API calls; this script sets one automatically.

3. Full sync + notify:

```bash
./scripts/kb-sync-and-notify.sh
```

**Schedule twice daily (12:00 and 00:00) — macOS LaunchAgent (recommended)**

```bash
./scripts/install-kb-launchagent.sh
# Runs: scripts/kb-sync-and-notify.sh
# Logs: ~/Library/Logs/luxops-kb-sync.log
```

Re-run the installer after `git pull` if the plist template changes.

**Schedule with cron (alternative)**

Use the **same** script so email/webhook still fires (adjust the path to your clone):

```cron
0 0,12 * * * /Users/alexlux/Desktop/LocalAI/scripts/kb-sync-and-notify.sh >>$HOME/Library/Logs/luxops-kb-sync.log 2>&1
```

`cron` does not load `.env` automatically; this script `source`s `${REPO}/.env` itself when it runs.

**After each run:** in Open WebUI, add or refresh your **Knowledge / Documents** from `knowledge/ingested/` (or your own mirror path). For “fresher” answers, re-embed or replace the collection when you add large batches.

**Other APIs you can add later** (not wired in yet): [CISA Known Exploited Vulnerabilities](https://www.cisa.gov/known-exploited-vulnerabilities-catalog) (CSV/JSON), vendor security RSS feeds, [MITRE ATT&CK](https://attack.mitre.org/) (STIX — heavier to parse).

## Security notes

- Keep Ollama on localhost unless you intend LAN exposure.
- Do not expose port 3000 to the internet without auth hardening.
- Strip secrets from anything you upload to the knowledge base.

### Public GitHub repo checklist

- **Never commit** `.env` (gitignored). Only **`.env.example`** should be in git, with **no real keys** (NVD key, passwords, tokens).
- **`knowledge/`** — anything you add (runbooks, exports) may contain secrets; review before `git add`. **`knowledge/ingested/`** is gitignored (generated snapshots).
- **Git history** — if you ever committed a secret, rotating the credential is not enough; purge history or treat the secret as burned. Check: `git log --all --full-history -- .env`
- **This repo** ships only localhost URLs and placeholders; scraped CVE/RSS text in `ingested/` is local-only unless you force-add it.
