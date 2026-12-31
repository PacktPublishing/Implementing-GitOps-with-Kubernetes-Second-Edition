#!/usr/bin/env bash
# Chapter 15, "Argo CD: install, then point it at Git".
# Argo CD starts empty. We install it, register the spokes, and create one
# Application by hand. That root Application points at bootstrap/ in Git,
# which holds every other object (App of Apps).
source "$(dirname "$0")/00-lab/lib.sh"

"$CH15_DIR/10-argocd/install.sh"          # 1. install Argo CD on the hub
"$CH15_DIR/10-argocd/register-clusters.sh" # 2. register dev and prod as cluster secrets

say "3. Create the root Application by hand, the only object not in Git"
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null
argocd app create root \
  --repo "$GITEA_INTERNAL/$GITEA_USER/argocd-demo.git" \
  --path bootstrap --directory-recurse \
  --dest-server https://kubernetes.default.svc --dest-namespace argocd \
  --sync-policy automated --self-heal --auto-prune \
  --upsert --grpc-web
argocd app wait root --health --timeout 300 --grpc-web >/dev/null

say "From here on, Git drives everything"
argocd app list --grpc-web
info "Open http://127.0.0.1:8080 (admin / chapter15) and continue with 10-argocd/README.md"
