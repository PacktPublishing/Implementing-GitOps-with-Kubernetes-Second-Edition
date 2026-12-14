#!/usr/bin/env bash
# A minimal software factory. It turns a request into an AgentClaim, runs the same checks
# CI would run (server-side dry run = schema + Kyverno guardrails), and only then commits
# the claim to the team folder. It never runs kubectl apply against the cluster.
#
#   ./factory.sh <team> <name> <dataClass> <modelTier> "<instructions>"
#   ./factory.sh legal nda-review confidential onprem "Check NDA clauses against the playbook."
#   ./factory.sh marketing tagline-writer public public "Write one short tagline."
#
#   dataClass: confidential | internal | public   (must match the team namespace)
#   modelTier: onprem | public                    (confidential allows onprem only)
#
# Set FACTORY_AUTOFIX=1 to let the factory correct a rejected modelTier, like an agent would.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
[[ $# -eq 5 ]] || die "usage: ./factory.sh <team> <name> <confidential|internal|public> <onprem|public> \"<instructions>\""
TEAM="$1" NAME="$2" CLASS="$3" TIER="$4" INSTR="$5"
claim_file="$CH14_PLATFORM_REPO/teams/$TEAM/agent-$NAME.yaml"

render() {
  cat <<EOT
# Written by the software factory. Reviewed like any other pull request.
apiVersion: kro.run/v1alpha1
kind: AgentClaim
metadata:
  name: $NAME
  namespace: $TEAM
spec:
  team: $TEAM
  dataClass: $CLASS
  modelTier: $1
  description: "$NAME, created by the software factory"
  instructions: "$INSTR"
EOT
}

attempt() {
  local tier="$1" out
  log "factory: AgentClaim $TEAM/$NAME (dataClass=$CLASS, modelTier=$tier)"
  log "CI: server-side dry run (CRD schema + Kyverno guardrails)"
  if out=$(render "$tier" | kubectl apply --dry-run=server -f - 2>&1); then
    ok "CI passed"; TIER="$tier"; return 0
  fi
  printf '%s\n' "$out" | sed 's/^/   /' | grep -v '^   *$'
  return 1
}

if ! attempt "$TIER"; then
  if [[ "${FACTORY_AUTOFIX:-0}" == "1" && "$TIER" != "onprem" ]]; then
    warn "factory: reading the policy message and correcting modelTier to onprem"
    attempt onprem || die "still rejected"
  else
    die "rejected by policy - nothing was committed"
  fi
fi

render "$TIER" > "$claim_file"
commit_and_push "factory: agent $NAME for team $TEAM ($CLASS, $TIER)" --no-generate
refresh_apps
wait_synced "team-$TEAM" 300
log "waiting for kro to compose the agent and kagent to compile it on Agent Substrate"
for _ in $(seq 1 120); do
  [[ "$(kubectl get agentclaim "$NAME" -n "$TEAM" -o jsonpath='{.status.agentReady}' 2>/dev/null)" == "true" ]] && break
  sleep 5
done
model=$(kubectl get agentclaim "$NAME" -n "$TEAM" -o jsonpath='{.status.model}')
listener=$(kubectl get modelconfig "$model" -n kagent -o jsonpath='{.spec.openAI.baseUrl}' 2>/dev/null)
kubectl get agentclaim "$NAME" -n "$TEAM" -o custom-columns='CLAIM:.metadata.name,STATE:.status.state,AGENT READY:.status.agentReady,MODEL:.status.model'
echo "   ModelConfig $model ($(kubectl get modelconfig "$model" -n kagent -o jsonpath='{.spec.model}' 2>/dev/null)) -> gateway listener ${listener:-?}"
echo "   talk to it: ../05-agent-runtime-kagent/ask-agent.sh $TEAM $NAME \"<message>\""
