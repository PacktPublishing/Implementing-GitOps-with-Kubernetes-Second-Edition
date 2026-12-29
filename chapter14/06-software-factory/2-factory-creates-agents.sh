#!/usr/bin/env bash
# The factory at work: one good claim, one claim the guardrails reject.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

"$HERE/factory.sh" sre runbook-writer internal onprem \
  "Turn incident summaries into short runbook entries with steps and owners."

echo; log "a claim whose data class does not match its namespace is rejected before any commit:"
"$HERE/factory.sh" sre leaky-agent public public "Summarize anything." || true

echo; kubectl get agentclaims,agents -n sre
