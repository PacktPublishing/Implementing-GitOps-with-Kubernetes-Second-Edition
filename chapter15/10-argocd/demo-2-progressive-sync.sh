#!/usr/bin/env bash
# Demo 2: progressive sync. One commit changes dev and prod; the ApplicationSet
# controller syncs dev first and moves on to prod only when dev is Healthy.
source "$(dirname "$0")/../00-lab/lib.sh"
V=${1:-2}

say "Commit: podinfo message 'version $V' for dev and prod"
change() {
  for e in dev prod; do
    sed -i.bak -E "s/version [0-9]+/version $V/" "apps/podinfo/overlays/$e/kustomization.yaml" && rm "apps/podinfo/overlays/$e/kustomization.yaml.bak"
  done
}
git_change argocd-demo "podinfo: version $V on all environments" change

say "Watch the order (Ctrl-C to stop): dev syncs first, prod waits for a Healthy dev"
last=""
for _ in $(seq 1 120); do
  line=$(kubectl --context "$HUB" -n argocd get applications.argoproj.io podinfo-dev podinfo-prod \
    -o jsonpath='{range .items[*]}{.metadata.name}={.status.sync.status}/{.status.health.status}  {end}')
  step=$(kubectl --context "$HUB" -n argocd get applicationsets.argoproj.io podinfo \
    -o jsonpath='{range .status.applicationStatus[*]}{.application}:step{.step}:{.status}  {end}')
  [[ "$line$step" != "$last" ]] && printf '    %s  %s| %s\n' "$(date +%T)" "$line" "$step"
  last="$line$step"
  if [[ $line == *"podinfo-dev=Synced/Healthy"*"podinfo-prod=Synced/Healthy"* ]] &&
     kubectl --context "$PROD" -n podinfo-argocd get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[0].value}' | grep -q "version $V"; then
    break
  fi
  sleep 2
done
say "Result on the clusters"
for c in "$DEV" "$PROD"; do
  printf '    %-10s %s\n' "$c" "$(kubectl --context "$c" -n podinfo-argocd get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[0].value}')"
done
