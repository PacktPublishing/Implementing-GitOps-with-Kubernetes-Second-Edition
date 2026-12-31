#!/usr/bin/env bash
# Plays CI for prod: takes clusters/prod from Git at the current commit and
# pushes it as an OCI artifact to the registry, tagged "latest".
# prod pulls the artifact; it never talks to Git.
source "$(dirname "$0")/../00-lab/lib.sh"
need flux
WORK="$CH15_DIR/.work/flux-demo-ci"
clone_repo flux-demo "$WORK"
sha=$(git -C "$WORK" rev-parse HEAD)
say "CI: push clusters/prod at ${sha:0:7} as oci://$REGISTRY_LOCAL/flux-demo/prod"
flux push artifact "oci://$REGISTRY_LOCAL/flux-demo/prod:${sha:0:7}" \
  --path="$WORK/clusters/prod" \
  --source="$GITEA_INTERNAL/$GITEA_USER/flux-demo.git" \
  --revision="main@sha1:$sha" \
  --insecure-registry --reproducible
flux tag artifact "oci://$REGISTRY_LOCAL/flux-demo/prod:${sha:0:7}" --tag latest
