#!/usr/bin/env bash
# Chapter 15, "Sveltos: install the hub, register the clusters".
# Install Sveltos on the hub, then register dev and prod with a kubeconfig.
# Registration creates a SveltosCluster; from there, labels drive everything.
source "$(dirname "$0")/00-lab/lib.sh"
need sveltosctl

"$CH15_DIR/30-sveltos/install.sh"

say "Register dev and prod (sveltosctl talks to the hub; the kubeconfigs point at the spokes)"
hubkc=$(mktemp); kind get kubeconfig --name hub > "$hubkc"
kubectl --context "$HUB" create namespace fleet --dry-run=client -o yaml | kubectl --context "$HUB" apply -f - >/dev/null
for c in dev prod; do
  kc=$(mktemp); internal_kubeconfig "$c" > "$kc"
  KUBECONFIG="$hubkc" sveltosctl register cluster --namespace=fleet --cluster="$c" \
    --kubeconfig="$kc" --labels="env=$c,region=eu" 2>/dev/null; echo
  rm -f "$kc"
  info "registered $c with labels env=$c,region=eu"
done
rm -f "$hubkc"
sleep 5
kubectl --context "$HUB" get sveltosclusters -A --show-labels
