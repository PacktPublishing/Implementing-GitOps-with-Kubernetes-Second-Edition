#!/usr/bin/env bash
# Demo 4: the source hydrator. Change a Helm value (DRY) and see the rendered
# manifest (WET) that Argo CD commits to environments/dev before it syncs.
source "$(dirname "$0")/../00-lab/lib.sh"
MSG=${1:-"dev: hydrated at $(date +%H:%M:%S)"}
WORK="$CH15_DIR/.work/argocd-demo-hydrated"

before=$(git ls-remote "$GITEA_LOCAL/$GITEA_USER/argocd-demo.git" refs/heads/environments/dev | cut -c1-7)
say "Commit to main (DRY): ui.message = '$MSG'"
git_change argocd-demo "hydrator demo: $MSG" setyaml environments/dev-values.yaml ".ui.message = \"$MSG\""

say "Wait for the hydrator to commit the rendered manifests to environments/dev"
for _ in $(seq 1 40); do
  after=$(git ls-remote "$GITEA_LOCAL/$GITEA_USER/argocd-demo.git" refs/heads/environments/dev | cut -c1-7)
  [[ "$after" != "$before" ]] && break; sleep 3
done
rm -rf "$WORK"; git clone -q -b environments/dev "$GITEA_LOCAL/$GITEA_USER/argocd-demo.git" "$WORK"
git -C "$WORK" log --oneline -3
say "The diff a reviewer sees: rendered Kubernetes objects, not template parameters"
git -C "$WORK" diff HEAD~1 HEAD -- hydrated/podinfo-dev/manifest.yaml | sed -n '1,40p'
info "Browse it: $GITEA_LOCAL/$GITEA_USER/argocd-demo/src/branch/environments/dev/hydrated/podinfo-dev"
