#!/usr/bin/env bash
# Platform team: Agent Substrate and kagent 1.0 from the catalog, the platform's
# ModelConfigs per data class, WorkerPools for the existing agent teams, the kagent
# admission policy, and Argo CD resource exclusions.
#
#   ./1-agent-control-plane.sh
#   PUBLIC_MODEL=gpt-4o-mini ./1-agent-control-plane.sh   # optional, see below
#
# Optional: llm-public with a public model. All ModelConfigs use the on-premises model by
# default. If the public listener routes to an external provider
# (04-model-gateway-data-classes/optional-external-provider.sh openai gpt-4o-mini),
# set the same model here with PUBLIC_MODEL, so llm-public names the model that answers.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

add_catalog "$HERE/catalog" ch14-agents
# Refresh the ch14-gateway catalog too: it carries the kagent policy and the Substrate egress rule.
add_catalog "$CH14_ROOT/04-model-gateway-data-classes/catalog" ch14-gateway
set_service podcertificate-controller-system enabled   # Substrate bootstrap + pod certificates
set_service agent-substrate enabled                    # Agent Substrate (as Argo CD Applications)
if [[ -n "${PUBLIC_MODEL:-}" ]]; then
  set_service kagent enabled "{\"model\": \"qwen2.5:1.5b\", \"publicModel\": \"$PUBLIC_MODEL\"}"
else
  set_service kagent enabled '{"model": "qwen2.5:1.5b"}'
fi
set_service agent-pools enabled '{"teams": ["legal", "docs"], "replicas": 1}'
set_service ai-guardrails enabled '{"kagentPolicies": true}'
commit_and_push "platform: Agent Substrate, kagent 1.0, model configs per data class, worker pools"

# Runtime objects the engine must not track. kubara's own exclusions stay; ours are appended.
"$HERE/render-argocd-exclusions.sh" > "$CH14_PLATFORM_REPO/platform-configs/$CH14_HUB/helm/argo-cd/values-exclusions.yaml"
commit_and_push "platform: argo cd ignores queue runtime objects" --no-generate
refresh_apps
wait_app "${CH14_HUB}-podcertificate-controller-system" 900
wait_app "${CH14_HUB}-agent-substrate" 600
for app in substrate-crds substrate-atelet substrate; do wait_app "$app" 1200; done
wait_app "${CH14_HUB}-kagent" 1200
wait_app "${CH14_HUB}-agent-pools" 900
wait_app "${CH14_HUB}-ai-guardrails" 300
wait_app "${CH14_HUB}-argocd" 600
echo; kubectl get modelconfig -n kagent -o custom-columns='NAME:.metadata.name,MODEL:.spec.model,GATEWAY:.spec.openAI.baseUrl'
provider=$(yq '.spec.hub.services.agentgateway.config.publicProvider // "onprem"' "$CH14_PLATFORM_REPO/config.yaml")
if [[ "$provider" != "onprem" && -z "${PUBLIC_MODEL:-}" ]]; then
  warn "the public listener routes to $provider, but llm-public still names the on-premises model."
  echo "   To use a public model for llm-public: PUBLIC_MODEL=<model> ./1-agent-control-plane.sh"
fi
echo; kubectl get workerpools -A
echo; kubectl get validatingpolicy,generatingpolicy
