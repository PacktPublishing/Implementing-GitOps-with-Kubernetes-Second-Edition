#!/usr/bin/env bash
# Demo 2: one add-on profile for the fleet, values per cluster from labels,
# and drift detection from the hub.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
msg() { kubectl --context "$1" -n podinfo-sveltos get deploy podinfo -o jsonpath='{.spec.replicas} replica(s), {.spec.template.spec.containers[0].env[?(@.name=="PODINFO_UI_MESSAGE")].value}' 2>/dev/null; }

say "Apply fleet-podinfo: one profile, values filled per cluster"
kubectl --context "$HUB" apply -f "$DIR/manifests/fleet-podinfo.yaml" >/dev/null
for c in "$DEV" "$PROD"; do
  for _ in $(seq 1 60); do kubectl --context "$c" -n podinfo-sveltos get deploy podinfo >/dev/null 2>&1 && break; sleep 3; done
  printf '    %-10s %s\n' "$c" "$(msg "$c")"
done
info "Sveltos keeps a real Helm release:"
helm --kube-context "$DEV" list -n podinfo-sveltos | sed 's/^/    /'

say "Wait until drift detection has recorded the deployed state of prod"
for _ in $(seq 1 60); do
  [[ -n $(kubectl --context "$HUB" -n fleet get resourcesummary fleet-podinfo-sveltos-prod -o jsonpath='{.status.helmResourceHashes[*].hash}' 2>/dev/null) ]] && break; sleep 3
done
sleep 20
info "ok"

say "Drift: someone changes the configuration of podinfo on prod by hand"
kubectl --context "$PROD" -n podinfo-sveltos set env deploy/podinfo PODINFO_UI_MESSAGE="changed by hand at $(date +%T)" >/dev/null
printf '    %-10s %s\n' "$PROD" "$(msg "$PROD")"
info "The drift-detection-manager (running on the hub, agentless mode) reports it; Sveltos re-applies:"
for _ in $(seq 1 60); do
  [[ $(msg "$PROD") != *"changed by hand"* ]] && break; sleep 3
done
printf '    %-10s %s\n' "$PROD" "$(msg "$PROD")"
info "In this test a change of spec.replicas alone was not reverted; a change of the pod template was."
