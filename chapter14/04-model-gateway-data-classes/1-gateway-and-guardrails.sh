#!/usr/bin/env bash
# Platform team: agentgateway with one listener per data class, Kyverno, and the
# network guardrail for confidential namespaces.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

add_catalog "$HERE/catalog" ch14-gateway
set_service agentgateway enabled '{"publicProvider": "onprem"}'
set_service kyverno enabled            # from kubara's general catalog
set_service ai-guardrails enabled '{"kagentPolicies": false}'
commit_and_push "platform: model gateway with data-class listeners, kyverno guardrails"
refresh_apps
wait_app "${CH14_HUB}-kyverno" 900
wait_app "${CH14_HUB}-agentgateway" 900
wait_app "${CH14_HUB}-ai-guardrails" 600
kubectl get gateway,httproute,agentgatewaybackend -n agentgateway
