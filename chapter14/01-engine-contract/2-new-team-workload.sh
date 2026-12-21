#!/usr/bin/env bash
# Change 2: a team (or an agent) adds a workload. It writes a folder under teams/,
# never runs kubectl apply. The team-onboarding ApplicationSet picks the folder up.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

copy_into_repo "$HERE/teams/payments" teams/payments
commit_and_push "team payments: first workload" --no-generate
refresh_apps
for _ in $(seq 1 30); do kubectl get application team-payments -n argocd >/dev/null 2>&1 && break; sleep 5; done
wait_app team-payments
kubectl get deploy,cm -n payments
