#!/usr/bin/env bash
# Sends one message to an agent over A2A (JSON-RPC SendMessage, A2A v1), from a pod in the
# agent's own team namespace, through the gateway's A2A listener for the team's data class,
# and prints the answer and the model behind it.
#   ./ask-agent.sh marketing campaign-writer "Write a tagline for our GitOps platform."
#   ./ask-agent.sh legal contract-review "Clause: the NDA lasts forever."
#   ./ask-agent.sh sre ai-sre "Which pods in payments are not running?"
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
runtime_only "it sends a message to an agent over A2A"
require_hub
TEAM="${1:?usage: ./ask-agent.sh <team> <agent> [message]}"
AGENT="${2:?usage: ./ask-agent.sh <team> <agent> [message]}"
MSG="${3:-Hi from team $TEAM. Who are you, in one sentence?}"

client=""
for d in a2a-client alert-bridge llm-client; do
  kubectl get deploy "$d" -n "$TEAM" >/dev/null 2>&1 && { client="$d"; break; }
done
[[ -n "$client" ]] || die "no client pod in namespace $TEAM (a2a-client, alert-bridge, or llm-client)"
mc=$(kubectl get agent "$AGENT" -n "$TEAM" -o jsonpath='{.spec.template.inline.modelConfig.name}' 2>/dev/null) \
  || die "agent $TEAM/$AGENT not found"
if [[ -z "$mc" ]]; then   # the agent uses an AgentTemplate
  tpl=$(kubectl get agent "$AGENT" -n "$TEAM" -o jsonpath='{.spec.template.ref.name}')
  mc=$(kubectl get agenttemplate "$tpl" -n "$TEAM" -o jsonpath='{.spec.modelConfig.name}')
fi
model=$(kubectl get modelconfig "$mc" -n kagent -o jsonpath='{.spec.model}' 2>/dev/null)

echo "team:   $TEAM (data-class=$(kubectl get ns "$TEAM" -o jsonpath='{.metadata.labels.data-class}'))"
echo "agent:  $AGENT -> ModelConfig $mc (${model:-?})"
echo "prompt: $MSG"
body=$(M="$MSG" ID="ask-$(date +%s)" yq -n -o json -I0 '.jsonrpc = "2.0" | .id = "1" | .method = "SendMessage" |
  .params.message = {"role": "ROLE_USER", "messageId": strenv(ID), "parts": [{"text": strenv(M)}]}')
log "sending over A2A (CPU inference can take a few minutes)"
reply=$(kubectl exec -n "$TEAM" deploy/"$client" -- curl -s -m 900 \
  -H 'content-type: application/json' -H 'A2A-Version: 1.0' -H "X-User-Id: $TEAM" \
  -d "$body" "$(a2a_url "$TEAM" "$AGENT")") || true
[[ -n "$reply" ]] || die "no reply from kagent (is the agent Ready? kubectl get agent $AGENT -n $TEAM)"
# Tool and sub-agent calls the actor made (runtime state, not in Git).
calls=$(printf '%s' "$reply" | yq -p json '[.result.task.artifacts[].parts[] | select(.data.args != null) | .data.name] | join(", ")' 2>/dev/null)
[[ -n "$calls" ]] && echo "calls:  $calls"
printf '%s' "$reply" | yq -p json -o yaml '
  ([.result.task.artifacts[].parts[] | select(has("text")) | .text] | .[-1]) // .result.task.status.message.parts[0].text // .error.message // "(no answer - raw reply follows)"' 2>/dev/null \
  | sed 's/^/  /' || printf '%s\n' "$reply"
