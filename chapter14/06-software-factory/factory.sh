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
# With --dry-run there is no server-side dry run: the factory checks the same rules as the
# agentclaim-guardrails policy against the dry-run repository, then commits locally.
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

# local_guardrails <tier>: the rules of agentclaim-guardrails (06 catalog), for a dry run without
# a cluster. The namespace data class comes from teams/<team>/team.yaml, as in the cluster.
local_guardrails() {
  local tier="$1" ns_class max count
  ns_class=$(yq '.data.dataClass // "none"' "$CH14_PLATFORM_REPO/teams/$TEAM/team.yaml" 2>/dev/null || echo none)
  max=$(yq '.spec.hub.services.agent-platform-api.config.maxAgentsPerTeam // 3' "$CH14_PLATFORM_REPO/config.yaml")
  count=$(find "$CH14_PLATFORM_REPO/teams/$TEAM" -name 'agent-*.yaml' ! -name "agent-$NAME.yaml" 2>/dev/null | wc -l | tr -d ' ')
  case "$CLASS" in confidential|internal|public) ;; *)
    echo "AgentClaims need spec.team and a spec.dataClass of confidential, internal, or public."; return 1;; esac
  if [[ "$CLASS" == "confidential" && "$tier" != "onprem" ]]; then
    echo "A confidential AgentClaim must use modelTier: onprem."; return 1; fi
  if [[ "$CLASS" != "$ns_class" ]]; then
    echo "spec.dataClass ($CLASS) must match the namespace data class ($ns_class)."; return 1; fi
  if (( count >= max )); then
    echo "Team quota reached: at most $max agents per team."; return 1; fi
}

attempt() {
  local tier="$1" out
  log "factory: AgentClaim $TEAM/$NAME (dataClass=$CLASS, modelTier=$tier)"
  if dry_run; then
    log "CI (dry run): the guardrail rules, checked locally against the dry-run repository"
    if out=$(local_guardrails "$tier" 2>&1); then ok "CI passed"; TIER="$tier"; return 0; fi
    printf '   %s\n' "$out"; return 1
  fi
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
dry_run && { ok "dry run: in the cluster kro now composes the agent from the claim"; exit 0; }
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
