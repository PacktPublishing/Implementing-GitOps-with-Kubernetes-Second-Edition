#!/usr/bin/env bash
# Chapter 15, "Flux: bootstrap writes to Git first", the classic road.
# flux bootstrap commits the Flux manifests and a GitRepository + Kustomization
# for Flux itself to Git, then installs them. From the first second, Flux is
# managed by Flux.
#
# The book shows "flux bootstrap github". The lab has no GitHub, so this uses
# the generic "flux bootstrap git" against Gitea, on a separate small cluster
# "classic", so it does not interfere with the Flux Operator demo on dev/prod.
# The flux CLI runs in a container on the kind network, because the Git URL
# must be the same for the CLI and for the cluster (http://gitea:3000).
source "$(dirname "$0")/00-lab/lib.sh"

kind get clusters | grep -qx classic || kind create cluster --name classic
REPO=flux-bootstrap

say "An empty repository: $GITEA_LOCAL/$GITEA_USER/$REPO"
curl -fsS -u "$GITEA_USER:$GITEA_PASS" "$GITEA_LOCAL/api/v1/repos/$GITEA_USER/$REPO" >/dev/null 2>&1 ||
  curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' \
    -d "{\"name\":\"$REPO\",\"auto_init\":true,\"default_branch\":\"main\"}" "$GITEA_LOCAL/api/v1/user/repos" >/dev/null

say "flux bootstrap git"
kc=$(mktemp); internal_kubeconfig classic > "$kc"
docker run --rm --network kind -v "$kc:/tmp/kubeconfig:ro" -e KUBECONFIG=/tmp/kubeconfig \
  "ghcr.io/fluxcd/flux-cli:v${FLUX_CLI_VERSION}" bootstrap git \
  --url="$GITEA_INTERNAL/$GITEA_USER/$REPO.git" \
  --username="$GITEA_USER" --password="$GITEA_PASS" --token-auth=true --allow-insecure-http=true \
  --branch=main --path=clusters/classic --silent
rm -f "$kc"

say "What bootstrap wrote to Git before it installed anything"
info "$GITEA_LOCAL/$GITEA_USER/$REPO/src/branch/main/clusters/classic/flux-system"
curl -fsS -u "$GITEA_USER:$GITEA_PASS" "$GITEA_LOCAL/api/v1/repos/$GITEA_USER/$REPO/contents/clusters/classic/flux-system" | jq -r '.[].path' | sed 's/^/    /'
say "Flux manages itself"
kubectl --context kind-classic -n flux-system get gitrepository,kustomization
info "Remove the extra cluster with: kind delete cluster --name classic"
