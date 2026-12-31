#!/usr/bin/env bash
# Demo 3: Helm lifecycle. Flux's helm-controller (and Sveltos) keep real Helm
# releases; Argo CD renders with "helm template" and applies the objects itself.
source "$(dirname "$0")/../00-lab/lib.sh"

say "helm list on kind-dev"
helm --kube-context "$DEV" list -A | sed 's/^/    /'
say "podinfo namespaces on kind-dev, and who delivered them"
for ns in podinfo-flux podinfo-argocd podinfo-hydrated podinfo-sveltos; do
  kubectl --context "$DEV" get ns "$ns" >/dev/null 2>&1 || continue
  rel=$(helm --kube-context "$DEV" list -n "$ns" -q 2>/dev/null)
  printf '    %-18s helm release: %s\n' "$ns" "${rel:-none (objects applied directly)}"
done
info "Argo CD's Helm-rendered application in podinfo-hydrated does not appear in helm list;"
info "the Flux release in podinfo-flux does, with history and rollback:"
helm --kube-context "$DEV" history podinfo -n podinfo-flux --max 5 | sed 's/^/    /'
