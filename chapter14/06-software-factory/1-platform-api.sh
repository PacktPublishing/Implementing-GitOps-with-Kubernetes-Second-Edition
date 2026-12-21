#!/usr/bin/env bash
# Platform team: kro and the AgentClaim platform API, plus the guardrails for claims.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

add_catalog "$HERE/catalog" ch14-factory
set_service kro enabled
set_service agent-platform-api enabled '{"maxAgentsPerTeam": 3, "guardrails": true}'
commit_and_push "platform: AgentClaim platform API (kro) with guardrails"
refresh_apps
wait_app "${CH14_HUB}-kro" 600
wait_app "${CH14_HUB}-agent-platform-api" 900
kubectl get rgd agentclaim
kubectl get crd agentclaims.kro.run -o jsonpath='{.spec.versions[0].schema.openAPIV3Schema.properties.spec.properties}' | yq -p json -o yaml '.' | head -30
