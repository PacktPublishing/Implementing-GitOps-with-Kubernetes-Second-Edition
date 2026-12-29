#!/usr/bin/env bash
# Plays Alertmanager: the alert bridge sends the alert to the AI SRE agent over A2A
# (JSON-RPC SendMessage, A2A v1), through the gateway's a2a-internal listener. Substrate restores or starts the
# agent's actor on the team's WorkerPool; the agent calls read-only tools, then answers.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
runtime_only "it sends an alert to the agent over A2A"
require_hub
# Rendered like an Alertmanager template: labels plus the runbook hint that the alert rule carries.
ALERT="${1:-ALERT KubePodCrashLooping firing. labels: namespace=payments, deployment=checkout. Runbook: call k8s_get_resources with resource_type pod and namespace payments, then call k8s_get_pod_logs for every pod that is not Running, then propose a fix.}"

body=$(printf '{"jsonrpc":"2.0","id":"1","method":"SendMessage","params":{"message":{"role":"ROLE_USER","messageId":"alert-%s","parts":[{"text":"%s"}]}}}' "$(date +%s)" "$ALERT")
log "sending the alert over A2A (CPU inference: expect several minutes with qwen2.5:1.5b)"
reply=$(kubectl exec -n sre deploy/alert-bridge -- curl -s -m 1500 \
  -H 'content-type: application/json' -H 'A2A-Version: 1.0' -H 'X-User-Id: alert-bridge' \
  -d "$body" "$(a2a_url sre ai-sre)")
printf '%s' "$reply" > "${TMPDIR:-/tmp}/ch14-last-a2a-reply.json"

echo; log "what the actor did (runtime state - kept by kagent and Substrate, not in Git):"
printf '%s' "$reply" | yq -p json -o yaml '.result.task.artifacts[].parts[] |
  if .data.args != null then "  call   " + .data.name + " " + (.data.args | to_json(0))
  elif .data.response != null then "  result " + .data.name + ": " + ((.data.response.output.output // (.data.response | to_json(0))) | split("\n") | map(select(. != "")) | .[0:2] | join(" | "))
  else "" end' 2>/dev/null | grep -v '^$' | cut -c1-220 || true

echo; log "answer ($(printf '%s' "$reply" | yq -p json '.result.task.status.state' 2>/dev/null)):"
printf '%s' "$reply" | yq -p json -o yaml '
  ([.result.task.artifacts[].parts[] | select(has("text")) | .text] | .[-1]) // .result.task.status.message.parts[0].text // .error.message // "(no answer - see the raw reply)"' 2>/dev/null \
  || printf '%s\n' "$reply"
echo; log "raw reply saved to ${TMPDIR:-/tmp}/ch14-last-a2a-reply.json"
