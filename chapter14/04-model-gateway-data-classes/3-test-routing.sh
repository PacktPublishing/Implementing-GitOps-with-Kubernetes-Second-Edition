#!/usr/bin/env bash
# Sends the same prompt from both teams to every listener, to the model server directly,
# and to the internet. The data class decides what works.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
runtime_only "it sends prompts through the gateway"
GW=http://model-gateway.agentgateway.svc
# Ask for the model that prod serves right now (example 03 may have promoted a new one).
MODEL=$(grep ^MODEL= "$CH14_PLATFORM_REPO/teams/ml-prod/model.env" 2>/dev/null | cut -d= -f2)
MODEL=${MODEL:-qwen2.5:0.5b}
BODY='{"model":"'"$MODEL"'","max_tokens":12,"messages":[{"role":"user","content":"Say hello in five words."}]}'

probe() { # <team> <label> <url> [body]
  # --connect-timeout separates "the network drops it" (blocked) from "the CPU model is slow".
  local out
  if [[ -n "${4:-}" ]]; then
    out=$(kubectl exec -n "$1" deploy/llm-client -- curl -s --connect-timeout 5 -m 180 -o /dev/null -w '%{http_code}' -H 'content-type: application/json' -d "$4" "$3" 2>/dev/null || true)
  else
    out=$(kubectl exec -n "$1" deploy/llm-client -- curl -s --connect-timeout 5 -m 20 -o /dev/null -w '%{http_code}' "$3" 2>/dev/null || true)
  fi
  [[ -z "$out" || "$out" == "000" ]] && out="blocked"
  printf '  %-9s %-34s %s\n' "$1" "$2" "$out"
}
for team in legal docs; do
  echo "team $team (data-class=$(kubectl get ns $team -o jsonpath='{.metadata.labels.data-class}')):"
  probe $team "gateway llm-confidential (:8081)" "$GW:8081/v1/chat/completions" "$BODY"
  probe $team "gateway llm-public (:8083)"       "$GW:8083/v1/chat/completions" "$BODY"
  probe $team "model server directly"            "http://contract-llm.ml-prod.svc:11434/api/tags"
  probe $team "internet (https://example.com)"   "https://example.com"
done
echo; echo "A reply through the confidential listener:"
kubectl exec -n legal deploy/llm-client -- curl -s -m 180 -H 'content-type: application/json' -d "$BODY" "$GW:8081/v1/chat/completions" | sed 's/.*"content":"\([^"]*\)".*/  \1/'
