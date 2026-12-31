#!/usr/bin/env bash
# kind-dev: Flux Operator + FluxInstance that syncs clusters/dev from Git.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
"$DIR/install-operator.sh" "$DEV"

say "Git repository flux-demo and the pull secret"
push_repo "$DIR/repo" flux-demo
kubectl --context "$DEV" -n flux-system create secret generic flux-system \
  --from-literal=username="$GITEA_USER" --from-literal=password="$GITEA_PASS" \
  --dry-run=client -o yaml | kubectl --context "$DEV" apply -f - >/dev/null

say "FluxInstance (03-fluxinstance.yaml): Flux $FLUX_VERSION, sync from Git"
kubectl --context "$DEV" apply -f "$CH15_DIR/03-fluxinstance.yaml" >/dev/null
wait_for "$DEV" flux-system fluxinstance/flux condition=Ready 600s >/dev/null
wait_for "$DEV" flux-system kustomization/flux-system condition=Ready 300s >/dev/null
wait_for "$DEV" flux-system helmrelease/podinfo condition=Ready 300s >/dev/null
kubectl --context "$DEV" -n flux-system get fluxinstance,gitrepository,ocirepository,artifactgenerator,externalartifact,helmrelease
info "Flux Web UI of dev: http://127.0.0.1:9080"
