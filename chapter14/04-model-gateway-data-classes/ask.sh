#!/usr/bin/env bash
# Sends one prompt from a team's namespace to a model gateway listener and prints the answer.
#   ./ask.sh <team> [confidential|internal|public] ["message"]
# Without a listener, the team uses the listener of its own data class.
#   ./ask.sh legal                      # legal -> llm-confidential: answer
#   ./ask.sh legal public               # legal -> llm-public: blocked by the NetworkPolicy
#   ./ask.sh docs public "Hi from docs"
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
runtime_only "it sends a prompt through the gateway"
require_hub

TEAM="${1:?usage: ./ask.sh <team> [confidential|internal|public] [message]}"
CLASS=$(kubectl get ns "$TEAM" -o jsonpath='{.metadata.labels.data-class}' 2>/dev/null) \
  || die "namespace $TEAM not found"
LISTENER="${2:-$CLASS}"
MSG="${3:-Hi from team $TEAM. Who are you? Answer in one sentence.}"
case "$LISTENER" in
  confidential) PORT=8081;; internal) PORT=8082;; public) PORT=8083;;
  *) die "listener must be confidential, internal, or public (got: $LISTENER)";;
esac
kubectl get deploy llm-client -n "$TEAM" >/dev/null 2>&1 || die "team $TEAM has no llm-client (see 2-teams-use-the-gateway.sh)"

MODEL=$(grep ^MODEL= "$CH14_PLATFORM_REPO/teams/ml-prod/model.env" 2>/dev/null | cut -d= -f2)
MODEL=${MODEL:-qwen2.5:0.5b}
BODY=$(M="$MODEL" C="$MSG" yq -n -o json -I0 '.model = strenv(M) | .max_tokens = 60 |
  .messages = [{"role": "user", "content": strenv(C)}]')
URL="http://model-gateway.agentgateway.svc:$PORT/v1/chat/completions"

echo "team:     $TEAM (data-class=${CLASS:-none})"
echo "listener: llm-$LISTENER (:$PORT)"
echo "prompt:   $MSG"
# --connect-timeout separates "the network drops it" from "the CPU model is slow".
rc=0
out=$(kubectl exec -n "$TEAM" deploy/llm-client -- curl -s --connect-timeout 5 -m 180 \
  -w '\n%{http_code}' -H 'content-type: application/json' -d "$BODY" "$URL" 2>/dev/null) || rc=$?
code=$(printf '%s' "$out" | tail -n 1)
resp=$(printf '%s' "$out" | sed '$d')

if [[ $rc -ne 0 && ( -z "$code" || "$code" == "000" ) ]]; then
  printf '\033[1;31mblocked\033[0m   no connection. '
  if kubectl get networkpolicy -n "$TEAM" -l created-by=kyverno -o name 2>/dev/null | grep -q .; then
    echo "The NetworkPolicy that Kyverno generated for data-class=$CLASS drops it:"
    echo "          kubectl describe networkpolicy confidential-egress -n $TEAM"
  else
    echo "(curl exit code $rc)"
  fi
  exit 1
elif [[ "$code" != "200" ]]; then
  printf '\033[1;33mHTTP %s\033[0m  %s\n' "$code" "$(printf '%s' "$resp" | cut -c1-300)"
  exit 1
fi
printf '\033[1;32manswer:\033[0m   %s\n' "$(printf '%s' "$resp" | yq -p json '.choices[0].message.content')"
echo "          (model: $(printf '%s' "$resp" | yq -p json '.model'))"
