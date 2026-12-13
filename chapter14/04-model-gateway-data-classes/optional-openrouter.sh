#!/usr/bin/env bash
# Optional: route the public listener to OpenRouter. The key goes into OpenBao,
# Git only holds the ExternalSecret that references it.
#   OPENROUTER_API_KEY=sk-or-... ./optional-openrouter.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
[[ -n "${OPENROUTER_API_KEY:-}" ]] || die "export OPENROUTER_API_KEY first"

token=$(kubectl -n openbao exec openbao-0 -c openbao -- sh -c \
  "tr -d '\n\r' < /openbao/data/local-bootstrap/init.json | sed -n 's/.*\"root_token\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p'")
kubectl -n openbao exec openbao-0 -c openbao -- env BAO_TOKEN="$token" \
  bao kv put kv/agentgateway/openrouter apiKey="$OPENROUTER_API_KEY" >/dev/null
ok "key stored in OpenBao at kv/agentgateway/openrouter"

set_service agentgateway enabled '{"publicProvider": "openrouter", "openrouterModel": "openai/gpt-4o-mini"}'
commit_and_push "platform: public listener routes to OpenRouter"
refresh_apps
wait_app "${CH14_HUB}-agentgateway" 600
"$(dirname "$0")/3-test-routing.sh"
