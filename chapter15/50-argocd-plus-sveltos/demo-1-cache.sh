#!/usr/bin/env bash
# Demo 1: what Argo CD holds versus what Sveltos delivers.
source "$(dirname "$0")/../00-lab/lib.sh"
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null

say "Argo CD manages Sveltos itself: version and settings come from Git"
argocd app get sveltos --grpc-web | grep -E "Target|Sync Status|Health Status"

say "What Argo CD holds for the fleet add-on: the profile"
argocd app resources sveltos-profiles --grpc-web | sed 's/^/    /'

say "What Sveltos delivered from that one object"
for _ in $(seq 1 60); do kubectl --context "$PROD" -n observability get deploy kube-state-metrics >/dev/null 2>&1 && break; sleep 3; done
for c in "$DEV" "$PROD"; do
  n=$(kubectl --context "$c" get all,sa,clusterrole,clusterrolebinding -A -l app.kubernetes.io/instance=kube-state-metrics -o name 2>/dev/null | wc -l | tr -d ' ')
  printf '    %-10s %s objects of kube-state-metrics, helm release: %s\n' "$c" "$n" \
    "$(helm --kube-context "$c" list -n observability -q)"
done
info "Argo CD caches one ClusterProfile on the hub, not every add-on object of every cluster."
info "Every change still starts as a commit, and every object has one owner."

say "Change through Git: two replicas of kube-state-metrics on every cluster"
git_change argocd-plus-sveltos "fleet-observability: 2 replicas" \
  sed -i.bak 's/replicas: 1/replicas: 2/' profiles/fleet-observability.yaml
rm -f "$CH15_DIR/.work/argocd-plus-sveltos/profiles/fleet-observability.yaml.bak"
for _ in $(seq 1 60); do
  [[ $(kubectl --context "$PROD" -n observability get deploy kube-state-metrics -o jsonpath='{.spec.replicas}') == 2 ]] && break; sleep 3
done
for c in "$DEV" "$PROD"; do
  printf '    %-10s replicas: %s\n' "$c" "$(kubectl --context "$c" -n observability get deploy kube-state-metrics -o jsonpath='{.spec.replicas}')"
done
info "Path: Git -> Argo CD (ClusterProfile on the hub) -> Sveltos (Helm upgrade on each cluster)"
