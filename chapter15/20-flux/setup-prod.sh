#!/usr/bin/env bash
# kind-prod: Flux Operator + FluxInstance that syncs from an OCI artifact.
# The chart is mirrored into the local registry first, as you would carry it
# into an isolated network.
source "$(dirname "$0")/../00-lab/lib.sh"
need flux
DIR="$(cd "$(dirname "$0")" && pwd)"
"$DIR/install-operator.sh" "$PROD"

say "Mirror the podinfo chart into the local registry (the registry inside the air gap)"
tmp=$(mktemp -d)
for v in 6.9.3 6.9.4; do
  helm pull oci://ghcr.io/stefanprodan/charts/podinfo --version "$v" -d "$tmp" >/dev/null 2>&1
  helm push "$tmp/podinfo-$v.tgz" "oci://$REGISTRY_LOCAL/charts" --plain-http >/dev/null 2>&1
  info "mirrored podinfo $v -> oci://$REGISTRY_INTERNAL/charts/podinfo:$v"
done
rm -rf "$tmp"

"$DIR/ci-publish.sh"

say "FluxInstance for prod: sync from OCI, no Git"
kubectl --context "$PROD" apply -f "$DIR/manifests/fluxinstance-prod.yaml" >/dev/null
wait_for "$PROD" flux-system fluxinstance/flux condition=Ready 600s >/dev/null
wait_for "$PROD" flux-system kustomization/flux-system condition=Ready 300s >/dev/null
wait_for "$PROD" flux-system helmrelease/podinfo condition=Ready 300s >/dev/null
kubectl --context "$PROD" -n flux-system get fluxinstance,ocirepository,helmrelease
info "Flux Web UI of prod: http://127.0.0.1:9081"
