#!/usr/bin/env bash
# Installs the Flux Operator with its Web UI on one cluster.
# Usage: install-operator.sh kind-dev|kind-prod
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=${1:?context}
DIR="$(cd "$(dirname "$0")" && pwd)"
say "Flux Operator $FLUX_OPERATOR_VERSION with Web UI on $CTX"
helm --kube-context "$CTX" upgrade --install flux-operator \
  oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator --version "$FLUX_OPERATOR_VERSION" \
  --namespace flux-system --create-namespace -f "$DIR/manifests/flux-operator-values.yaml" --wait >/dev/null
kubectl --context "$CTX" apply -f "$DIR/manifests/flux-web-access.yaml" >/dev/null
info "ok"
