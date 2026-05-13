#!/usr/bin/env bash
# One-shot: refresh knowledge/ingested, then optionally email (or webhook) a report.
#
# Usage:
#   ./scripts/kb-sync-and-notify.sh              # full sync + notify
#   ./scripts/kb-sync-and-notify.sh --test-notify # only send test email/webhook (no sync)
#   ./scripts/kb-sync-and-notify.sh -v           # pass -v through to the Python ingest
#
# Configure in .env:
#   KB_NOTIFY_TO=comma-separated@emails (e.g. you@live.com,spouse@example.com)
#   RESEND_API_KEY + KB_NOTIFY_FROM → https://resend.com
#   KB_NOTIFY_WEBHOOK_URL → Slack-style webhook
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

if [[ -f "${ROOT}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${ROOT}/.env"
  set +a
fi

# Args: everything except --test-notify goes to kb-sync.sh
SYNC_ARGS=()
TEST_ONLY=0
for a in "$@"; do
  if [[ "$a" == "--test-notify" ]]; then
    TEST_ONLY=1
  else
    SYNC_ARGS+=("$a")
  fi
done

notify_resend() {
  [[ -n "${RESEND_API_KEY:-}" ]] || {
    echo "[luxops] Resend skipped (set RESEND_API_KEY and KB_NOTIFY_TO in .env)." >&2
    return 0
  }
  [[ -n "${KB_NOTIFY_TO:-}" ]] || {
    echo "[luxops] Resend skipped (KB_NOTIFY_TO empty)." >&2
    return 0
  }
  local json pr
  set +e
  json="$(
    python3 - "${LOG}" "${SUBJECT}" <<'PY'
import json, os, sys

path, subject = sys.argv[1], sys.argv[2]
text = open(path, "r", errors="replace").read()
if len(text) > 400_000:
    text = "(truncated…)\n" + text[-400_000:]

raw = os.environ.get("KB_NOTIFY_TO", "")
recipients = [
    x.strip()
    for x in raw.replace(";", ",").split(",")
    if x.strip()
]
if not recipients:
    sys.exit(0)

payload = {
    "from": os.environ.get("KB_NOTIFY_FROM", "LuxOps <onboarding@resend.dev>"),
    "to": recipients,
    "subject": subject,
    "text": text,
}
print(json.dumps(payload))
PY
  )"
  pr=$?
  set -e
  if [[ "${pr}" -ne 0 ]]; then
    echo "[luxops] WARN: could not build Resend JSON (check KB_NOTIFY_TO)." >&2
    return 1
  fi
  [[ -n "${json}" ]] || return 0
  # Resend returns 403 (error 1010) if User-Agent is missing — required for direct HTTP calls.
  local resp http
  resp="$(mktemp)"
  http="$(curl -sS -o "${resp}" -w "%{http_code}" -X POST https://api.resend.com/emails \
    -H "Authorization: Bearer ${RESEND_API_KEY}" \
    -H "Content-Type: application/json" \
    -H "User-Agent: LuxOps-LocalAI/1.0 (kb-sync-notify)" \
    --data-binary "${json}")"
  if [[ "${http}" =~ ^2[0-9][0-9]$ ]]; then
    rm -f "${resp}"
    echo "[luxops] Sent email via Resend to: ${KB_NOTIFY_TO//,/ }"
    return 0
  fi
  echo "[luxops] WARN: Resend HTTP ${http} (403 often = missing User-Agent, bad API key, or unverified recipients/domain)." >&2
  if [[ -s "${resp}" ]]; then
    echo "[luxops] Resend response body:" >&2
    cat "${resp}" >&2
  fi
  rm -f "${resp}"
  return 1
}

notify_webhook() {
  [[ -n "${KB_NOTIFY_WEBHOOK_URL:-}" ]] || return 0
  local json
  json="$(
    python3 - "${SUBJECT}" "${LOG}" <<'PY'
import json, sys

subject, path = sys.argv[1], sys.argv[2]
body = open(path, "r", errors="replace").read()
snippet = body[-8000:] if len(body) > 8000 else body
text = f"{subject}\n\n{snippet}"
print(json.dumps({"text": text}))
PY
  )"
  if curl -sfS -X POST "${KB_NOTIFY_WEBHOOK_URL}" \
    -H "Content-Type: application/json" \
    --data-binary "${json}" >/dev/null; then
    echo "[luxops] Posted summary to webhook."
  else
    echo "[luxops] WARN: Webhook POST failed." >&2
    return 1
  fi
}

notify_mail() {
  [[ "${KB_USE_LOCAL_MAIL:-}" == "1" ]] || return 0
  [[ -n "${KB_NOTIFY_TO:-}" ]] || return 0
  if ! command -v mail >/dev/null 2>&1; then
    echo "[luxops] KB_USE_LOCAL_MAIL=1 but mail(1) not found." >&2
    return 0
  fi
  local addr
  local _tmp="${KB_NOTIFY_TO//;/,}"
  IFS=',' read -ra _KB_TO <<<"${_tmp}"
  for addr in "${_KB_TO[@]}"; do
    addr="${addr// /}"
    [[ -n "${addr}" ]] || continue
    mail -s "${SUBJECT}" "${addr}" <"${LOG}" || true
  done
  echo "[luxops] Sent mail via local mail(1) (per recipient)."
}

LOG="$(mktemp -t luxops-kb)"
trap 'rm -f "${LOG}"' EXIT

if [[ "${TEST_ONLY}" -eq 1 ]]; then
  SUBJECT="LuxOps notification test"
  {
    echo "This is a test from LuxOps (LocalAI)."
    echo ""
    echo "If you see this in your inbox, Resend (and your .env) are set up correctly."
    echo "Scheduled runs will send a similar message with subject:"
    echo "  LuxOps knowledge sync — OK   (or FAILED)"
    echo "and the full log of the knowledge refresh in the body."
    echo ""
    echo "Time (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } >"${LOG}"
  RC=0
  echo "[luxops] Sending test notification (no knowledge sync)…"
  notify_resend || true
  notify_webhook || true
  notify_mail || true
  exit 0
fi

set +e
bash "${ROOT}/scripts/kb-sync.sh" "${SYNC_ARGS[@]}" 2>&1 | tee "${LOG}"
RC=${PIPESTATUS[0]}
set -e

SUBJECT="LuxOps knowledge sync — $([[ "${RC}" -eq 0 ]] && echo OK || echo FAILED)"

notify_resend || true
notify_webhook || true
notify_mail || true

exit "${RC}"
