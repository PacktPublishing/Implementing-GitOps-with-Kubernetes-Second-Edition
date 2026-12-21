#!/usr/bin/env bash
# Optional: route the public listener to an external model provider. Confidential and
# internal prompts never reach it. The key goes into OpenBao; Git only holds the
# ExternalSecret that references it, and config.yaml says which provider.
#
#   LLM_API_KEY=sk-...     ./optional-external-provider.sh openai     gpt-4o-mini
#   LLM_API_KEY=sk-ant-... ./optional-external-provider.sh anthropic  claude-haiku-4-5
#   LLM_API_KEY=...        ./optional-external-provider.sh gemini     gemini-2.5-flash
#   LLM_API_KEY=sk-or-...  ./optional-external-provider.sh openrouter openai/gpt-4o-mini
#   LLM_API_KEY=...        ./optional-external-provider.sh openai-compatible mistral-small-latest api.mistral.ai
#   LLM_API_KEY=...        ./optional-external-provider.sh openai-compatible my-model vllm.example.internal 8000
#   ./optional-external-provider.sh onprem            # back to on-premises only
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
PROVIDER="${1:?usage: $0 <openai|anthropic|gemini|openrouter|openai-compatible|onprem> <model> [host] [port]}"
MODEL="${2:-}" HOST="${3:-}" PORT="${4:-}"

case "$PROVIDER" in
  onprem) ;;
  openai|anthropic|gemini|openrouter) ;;
  openai-compatible) [[ -z "$MODEL" || -n "$HOST" ]] || die "openai-compatible needs a host, for example api.mistral.ai" ;;
  *) die "unknown provider $PROVIDER" ;;
esac

# Without a model, the gateway forwards the model name from the request, and teams ask for
# the on-premises model (for example qwen2.5:1.5b), which the provider doesn't know.
if [[ "$PROVIDER" != "onprem" && -z "$MODEL" ]]; then
  case "$PROVIDER" in
    openai) example=gpt-4o-mini ;;
    anthropic) example=claude-haiku-4-5 ;;
    gemini) example=gemini-2.5-flash ;;
    openrouter) example=openai/gpt-4o-mini ;;
    *) example="mistral-small-latest api.mistral.ai" ;;
  esac
  die "name the provider's model, for example: $0 $PROVIDER $example"
fi

if [[ "$PROVIDER" != "onprem" ]] && dry_run; then
  warn "dry run: the API key is not needed and nothing is stored in OpenBao"
elif [[ "$PROVIDER" != "onprem" ]]; then
  [[ -n "${LLM_API_KEY:-}" ]] || die "export LLM_API_KEY first (the provider's API key)"
  token=$(kubectl -n openbao exec openbao-0 -c openbao -- sh -c \
    "tr -d '\n\r' < /openbao/data/local-bootstrap/init.json | sed -n 's/.*\"root_token\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p'")
  kubectl -n openbao exec openbao-0 -c openbao -- env BAO_TOKEN="$token" \
    bao kv put "kv/agentgateway/$PROVIDER" apiKey="$LLM_API_KEY" >/dev/null
  ok "key stored in OpenBao at kv/agentgateway/$PROVIDER (not in Git)"
fi

cfg=$(PROVIDER="$PROVIDER" MODEL="$MODEL" HOST="$HOST" PORT="$PORT" yq -n -o json '
  .publicProvider = strenv(PROVIDER) |
  (select(strenv(MODEL) != "") | .externalModel = strenv(MODEL)) // . |
  (select(strenv(HOST) != "") | .externalHost = strenv(HOST)) // . |
  (select(strenv(PORT) != "") | .externalPort = (strenv(PORT) | to_number)) // .' | tr -d '\n ')
set_service agentgateway enabled "$cfg"
commit_and_push "platform: public listener -> $PROVIDER${MODEL:+ ($MODEL)}"
refresh_apps
wait_app "${CH14_HUB}-agentgateway" 600
kubectl get agentgatewaybackend -n agentgateway -L ai.ch14/provider
"$(dirname "$0")/3-test-routing.sh"
