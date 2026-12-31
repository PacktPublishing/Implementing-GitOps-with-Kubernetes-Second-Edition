#!/usr/bin/env bash
# Demo 5: RBAC and SSO as a product. alice is a developer of team-a. She never
# gets kubectl access, yet she can see and sync her team's applications.
source "$(dirname "$0")/../00-lab/lib.sh"
argocd login 127.0.0.1:8080 --plaintext --username alice --password alice-demo --grpc-web >/dev/null

say "alice sees only the applications of team-a (not the root application)"
argocd app list --grpc-web
say "What may she do? (project role team-a:developer, defined in the AppProject in Git)"
for a in "get applications team-a/*" "sync applications team-a/*" "delete applications team-a/*" "get applications default/*"; do
  printf '    %-32s %s\n' "$a" "$(argocd account can-i $a --grpc-web 2>&1 | tail -1)"
done
say "Try to delete podinfo-prod as alice"
argocd app delete podinfo-prod --yes --grpc-web 2>&1 | tail -1 || true
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null
info "These rules are Argo CD's own permission model, independent of Kubernetes RBAC."
info "In production the same roles bind to SSO groups (the AppProject already maps team-a-developers)."
