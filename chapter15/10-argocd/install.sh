#!/usr/bin/env bash
# Installs Argo CD on the hub, with the source hydrator and progressive syncs
# switched on, local accounts for the RBAC demo, and the UI on 127.0.0.1:8080.
source "$(dirname "$0")/../00-lab/lib.sh"
need argocd
DIR="$(cd "$(dirname "$0")" && pwd)"

say "Argo CD $ARGOCD_VERSION on $HUB (manifest with source hydrator)"
kubectl --context "$HUB" create namespace argocd --dry-run=client -o yaml | kubectl --context "$HUB" apply -f - >/dev/null
kubectl --context "$HUB" -n argocd apply --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install-with-hydrator.yaml" >/dev/null

say "Configuration: fast polling, progressive syncs, local accounts, RBAC"
kubectl --context "$HUB" -n argocd apply --server-side --force-conflicts -f "$DIR/manifests/argocd-config.yaml" >/dev/null
# Fixed passwords for the lab: admin/chapter15, alice/alice-demo
ADMIN_HASH=$(argocd account bcrypt --password chapter15)
ALICE_HASH=$(argocd account bcrypt --password alice-demo)
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
kubectl --context "$HUB" -n argocd patch secret argocd-secret --type merge -p "{\"stringData\":{
  \"admin.password\":\"$ADMIN_HASH\",\"admin.passwordMtime\":\"$NOW\",
  \"accounts.alice.password\":\"$ALICE_HASH\",\"accounts.alice.passwordMtime\":\"$NOW\"}}" >/dev/null
kubectl --context "$HUB" -n argocd patch svc argocd-server --type merge \
  -p '{"spec":{"type":"NodePort","ports":[{"name":"http","port":80,"targetPort":8080,"nodePort":30080},{"name":"https","port":443,"targetPort":8080,"nodePort":30443}]}}' >/dev/null

kubectl --context "$HUB" -n argocd rollout restart deploy argocd-server argocd-applicationset-controller argocd-repo-server >/dev/null
kubectl --context "$HUB" -n argocd rollout restart statefulset argocd-application-controller >/dev/null
for d in argocd-server argocd-repo-server argocd-applicationset-controller argocd-commit-server argocd-redis; do
  kubectl --context "$HUB" -n argocd rollout status deploy "$d" --timeout=300s >/dev/null
done
kubectl --context "$HUB" -n argocd rollout status statefulset argocd-application-controller --timeout=300s >/dev/null

say "Git repository argocd-demo, with a pull and a push (repository-write) credential"
push_repo "$DIR/repo" argocd-demo
kubectl --context "$HUB" -n argocd apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: repo-argocd-demo
  namespace: argocd
  labels: { argocd.argoproj.io/secret-type: repository }
stringData: { type: git, url: "$GITEA_INTERNAL/$GITEA_USER/argocd-demo.git", username: "$GITEA_USER", password: "$GITEA_PASS" }
---
apiVersion: v1
kind: Secret
metadata:
  name: repo-write-argocd-demo
  namespace: argocd
  labels: { argocd.argoproj.io/secret-type: repository-write }
stringData: { type: git, url: "$GITEA_INTERNAL/$GITEA_USER/argocd-demo.git", username: "$GITEA_USER", password: "$GITEA_PASS" }
YAML

say "Argo CD is ready"
info "UI:    http://127.0.0.1:8080   admin / chapter15   (alice / alice-demo for the RBAC demo)"
info "CLI:   argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15"
