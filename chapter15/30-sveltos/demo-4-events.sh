#!/usr/bin/env bash
# Demo 4: events that become self-service. A team labels a namespace as a
# tenant; Sveltos deploys quota, defaults and isolation into it.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
# Usage: demo-4-events.sh [namespace]   create and label the namespace (default team-blue)
#        demo-4-events.sh cleanup [ns]   remove the label: the guardrails are withdrawn
if [[ "${1:-}" == "cleanup" ]]; then
  NS=${2:-team-blue}
  say "Remove the label from $NS: the guardrails are withdrawn"
  kubectl --context "$DEV" label namespace "$NS" platform.example.io/tenant- >/dev/null
  for _ in $(seq 1 60); do kubectl --context "$DEV" -n "$NS" get resourcequota tenant-quota >/dev/null 2>&1 || break; sleep 3; done
  kubectl --context "$DEV" -n "$NS" get resourcequota 2>&1 | sed 's/^/    /'
  info "The namespace stays; label it again and the guardrails come back."
  exit 0
fi
NS=${1:-team-blue}

say "Apply the rule once: EventSource + EventTrigger + guardrail template"
kubectl --context "$HUB" apply -f "$DIR/manifests/event-tenant-namespace.yaml" >/dev/null
sleep 10

say "A team creates namespace $NS on dev and marks it as tenant (no ticket)"
kubectl --context "$DEV" create namespace "$NS" --dry-run=client -o yaml | kubectl --context "$DEV" apply -f - >/dev/null
kubectl --context "$DEV" label namespace "$NS" platform.example.io/tenant=true --overwrite >/dev/null
for _ in $(seq 1 60); do kubectl --context "$DEV" -n "$NS" get resourcequota tenant-quota >/dev/null 2>&1 && break; sleep 3; done
kubectl --context "$DEV" -n "$NS" get resourcequota,limitrange,networkpolicy | sed 's/^/    /'
info "Behind it: an EventReport from the agent, and a ClusterProfile created by the event-manager:"
kubectl --context "$HUB" get eventreports -A | sed 's/^/    /'
kubectl --context "$HUB" get clusterprofiles -l eventtrigger.lib.projectsveltos.io/eventtriggername=tenant-guardrails \
  -o jsonpath='{range .items[*]}    generated profile {.metadata.name} for cluster {.metadata.labels.projectsveltos\.io/cluster-name}, namespace {.metadata.labels.eventtrigger\.lib\.projectsveltos\.io/resourcename}{"\n"}{end}'

info "The guardrails stay. Look at them in the dashboard (Events) or on dev; run '$0 cleanup' to withdraw them."
