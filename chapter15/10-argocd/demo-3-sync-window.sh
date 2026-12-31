#!/usr/bin/env bash
# Demo 3: sync windows. A deny window on prod, committed to Git, holds back
# the prod part of a rollout while dev goes ahead. Run with "off" to remove it.
source "$(dirname "$0")/../00-lab/lib.sh"

if [[ "${1:-on}" == "off" ]]; then
  say "Commit: remove the change freeze for prod"
  git_change argocd-demo "team-a: end change freeze" setyaml bootstrap/project-team-a.yaml '.spec.syncWindows = []'
  info "The ApplicationSet now continues the rollout to prod."
  exit 0
fi

say "Commit: change freeze for podinfo-prod (deny window: a 1h window starts every minute, so it holds until removed from Git)"
git_change argocd-demo "team-a: change freeze on prod" setyaml bootstrap/project-team-a.yaml \
  '.spec.syncWindows = [{"kind":"deny","schedule":"* * * * *","duration":"1h","applications":["podinfo-prod"],"manualSync":false}]'
info "waiting until the root application has applied the window ..."
for _ in $(seq 1 30); do
  [[ $(kubectl --context "$HUB" -n argocd get appproject team-a -o jsonpath='{.spec.syncWindows[*].kind}' 2>/dev/null) == deny ]] && break; sleep 3
done

V=$(date +%H%M)   # a new version number for every run
say "Now roll out version $V"
bump() {
  for e in dev prod; do sed -i.bak -E "s/version [0-9]+/version $V/" "apps/podinfo/overlays/$e/kustomization.yaml"; rm "apps/podinfo/overlays/$e/kustomization.yaml.bak"; done
}
git_change argocd-demo "podinfo: version $V on all environments" bump
info "waiting until dev runs version $V ..."
for _ in $(seq 1 90); do
  kubectl --context "$DEV" -n podinfo-argocd get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[0].value}' | grep -q "version $V" &&
    [[ $(kubectl --context "$HUB" -n argocd get applications.argoproj.io podinfo-dev -o jsonpath='{.status.health.status}') == Healthy ]] && break
  sleep 2
done
sleep 20
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null
say "dev went ahead, prod is held by the window"
for c in "$DEV" "$PROD"; do
  printf '    %-10s %s\n' "$c" "$(kubectl --context "$c" -n podinfo-argocd get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[0].value}')"
done
argocd app get podinfo-prod --grpc-web | grep -E 'SyncWindow|Sync Status'
info "Run './demo-3-sync-window.sh off' to end the freeze; prod then follows."
