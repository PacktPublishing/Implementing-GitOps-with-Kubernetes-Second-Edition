#!/usr/bin/env bash
# Puts the two runtime paths side by side. Every value comes from an object that Git declared.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
runtime_only "it reads the runtime objects of both cases"
row() { printf '%-22s %-46s %-46s %s\n' "$@"; }
row DECISION "CASE A (legal/nda-review)" "CASE B (docs/docs-helper)" "DECIDED IN"
row "data class" "$(kubectl get ns legal -o jsonpath='{.metadata.labels.data-class}')" \
    "$(kubectl get ns docs -o jsonpath='{.metadata.labels.data-class}')" "team.yaml, in Git (CODEOWNERS)"
row "model tier" "$(kubectl get agentclaim nda-review -n legal -o jsonpath='{.spec.modelTier}')" \
    "$(kubectl get agentclaim docs-helper -n docs -o jsonpath='{.spec.modelTier}')" "AgentClaim, in Git (guardrail-checked)"
listener() { kubectl get modelconfig "$(kubectl get agentclaim "$2" -n "$1" -o jsonpath='{.status.model}')" -n kagent -o jsonpath='{.metadata.name} -> {.spec.openAI.baseUrl}' | sed 's#http://model-gateway.agentgateway.svc.cluster.local#gateway#'; }
row "platform model" "$(listener legal nda-review)" "$(listener docs docs-helper)" "RGD composition + ModelConfig, in Git"
allowed() { kubectl get modelconfig "$1" -n kagent -o jsonpath='{.spec.allowedNamespaces.selector.matchExpressions[0].values}'; }
row "model allowed for" "data-class in $(allowed llm-confidential)" "data-class in $(allowed llm-public)" "ModelConfig allowedNamespaces, in Git"
row "public route backend" "-" \
    "$(b=$(kubectl get httproute llm-public -n agentgateway -o jsonpath='{.spec.rules[0].backendRefs[0].name}'); p=$(kubectl get agentgatewaybackend "$b" -n agentgateway -o jsonpath='{.metadata.labels.ai\.ch14/provider}' 2>/dev/null); echo "$b${p:+ ($p)}")" "agentgateway values (publicProvider), in Git"
np() { kubectl get networkpolicy confidential-egress -n "$1" >/dev/null 2>&1 && echo "pods: DNS, :8081, kagent, ate-system" || echo "no egress restriction"; }
egress() { # inferred model access plus any extra grants the Agent selects
  local n; n=$(kubectl get agent "$2" -n "$1" -o jsonpath='{.spec.egressPolicyRefs}' | yq -p json 'length' 2>/dev/null)
  echo "model only + ${n:-0} extra grants ($(kubectl get agent "$2" -n "$1" -o jsonpath='{.status.conditions[?(@.type=="EgressPoliciesApplied")].reason}'))"
}
row "actor egress" "$(egress legal nda-review)" "$(egress docs docs-helper)" "inferred from ModelConfig + egressPolicyRefs, in Git"
row "network" "$(np legal)" "$(np docs)" "Kyverno generate policy, in Git"
row "GPU sharing" "$(kubectl get clusterqueue team-legal -o jsonpath='borrowingLimit={.spec.resourceGroups[0].flavors[0].resources[2].borrowingLimit}' 2>/dev/null)" \
    "$(kubectl get nodes -o jsonpath='{.items[0].metadata.labels.nvidia\.com/gpu\.sharing-strategy}')" "Kueue + GPU config, in Git"
