#!/usr/bin/env bash
# The kubara reference pattern: Argo CD installs Sveltos from Git, together
# with the Sveltos profiles; Sveltos manages the add-ons on the fleet.
# Requires 01-argocd-bootstrap.sh. Works with or without 04-sveltos-register.sh:
# if Sveltos was installed with Helm, Argo CD takes it over.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
kubectl --context "$HUB" get ns argocd >/dev/null 2>&1 || { echo "Run ../01-argocd-bootstrap.sh first."; exit 1; }

say "Git repository argocd-plus-sveltos"
push_repo "$DIR/repo" argocd-plus-sveltos
kubectl --context "$HUB" apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: repo-argocd-plus-sveltos
  namespace: argocd
  labels: { argocd.argoproj.io/secret-type: repository }
stringData: { type: git, url: "$GITEA_INTERNAL/$GITEA_USER/argocd-plus-sveltos.git", username: "$GITEA_USER", password: "$GITEA_PASS" }
YAML

if helm --kube-context "$HUB" status projectsveltos -n projectsveltos >/dev/null 2>&1; then
  say "Sveltos was installed with Helm: hand it over to Argo CD"
  info "Deleting only Helm's release records; the Sveltos objects stay and Argo CD adopts them."
  kubectl --context "$HUB" -n projectsveltos delete secret -l owner=helm,name=projectsveltos >/dev/null
fi

say "One Application by hand (platform), everything else from Git"
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null
argocd app create platform --repo "$GITEA_INTERNAL/$GITEA_USER/argocd-plus-sveltos.git" --path bootstrap \
  --dest-server https://kubernetes.default.svc --dest-namespace argocd \
  --sync-policy automated --self-heal --upsert --grpc-web >/dev/null
for a in platform sveltos sveltos-profiles; do
  for _ in $(seq 1 60); do argocd app get "$a" --grpc-web >/dev/null 2>&1 && break; sleep 3; done
  argocd app wait "$a" --health --sync --timeout 600 --grpc-web >/dev/null
done
argocd app list --grpc-web | grep -E "NAME|platform|sveltos"

if ! kubectl --context "$HUB" get sveltosclusters -n fleet dev >/dev/null 2>&1; then
  say "Register dev and prod with Sveltos"
  hubkc=$(mktemp); kind get kubeconfig --name hub > "$hubkc"
  kubectl --context "$HUB" create namespace fleet --dry-run=client -o yaml | kubectl --context "$HUB" apply -f - >/dev/null
  for c in dev prod; do
    kc=$(mktemp); internal_kubeconfig "$c" > "$kc"
    KUBECONFIG="$hubkc" sveltosctl register cluster --namespace=fleet --cluster="$c" --kubeconfig="$kc" --labels="env=$c,region=eu" >/dev/null 2>&1
    rm -f "$kc"
  done
  rm -f "$hubkc"
fi
