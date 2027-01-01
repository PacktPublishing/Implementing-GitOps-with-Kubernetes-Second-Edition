#!/usr/bin/env bash
# Creates the kind cluster ch02-examples for examples 10 and 20, plus the
# namespace gitops-kubernetes that both manifests use. Idempotent.
# The kubeconfig goes to .work/kind.kubeconfig; ~/.kube/config is not changed.
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
need docker kind kubectl

mkdir -p "$WORK_DIR"
if cluster_exists "$CLUSTER"; then
  info "kind cluster $CLUSTER exists, reusing it"
  kind export kubeconfig --name "$CLUSTER" --kubeconfig "$KCFG" >/dev/null 2>&1
else
  say "kind create cluster --name $CLUSTER"
  kind create cluster --name "$CLUSTER" --image "$KIND_NODE_IMAGE" --kubeconfig "$KCFG" --wait 120s
fi
k wait node --all --for=condition=Ready --timeout=120s >/dev/null

say "kubectl create namespace $NS"
k create namespace "$NS" --dry-run=client -o yaml | k apply -f - >/dev/null
ok "cluster $CLUSTER is ready (context $CTX in $KCFG)"
info "use it with: kubectl --kubeconfig $KCFG --context $CTX get pods -n $NS"
