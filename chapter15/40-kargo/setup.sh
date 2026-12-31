#!/usr/bin/env bash
# Kargo on the hub, next to Argo CD from 10-argocd: fleet promotion across
# the clusters dev and prod.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
kubectl --context "$HUB" get ns argocd >/dev/null 2>&1 || { echo "Run ../01-argocd-bootstrap.sh first."; exit 1; }

say "cert-manager $CERT_MANAGER_VERSION (required by Kargo)"
helm --kube-context "$HUB" upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version "$CERT_MANAGER_VERSION" -n cert-manager --create-namespace --set crds.enabled=true --wait >/dev/null

say "Kargo $KARGO_VERSION, UI on http://127.0.0.1:8081 (admin / admin)"
# Password hash and signing key from the Kargo quickstart. Lab only.
helm --kube-context "$HUB" upgrade --install kargo oci://ghcr.io/akuity/kargo-charts/kargo \
  --version "$KARGO_VERSION" -n kargo --create-namespace \
  --set api.service.type=NodePort --set api.service.nodePort=30081 --set api.tls.enabled=false \
  --set api.adminAccount.passwordHash='$pbkdf2-sha256$600000$Fc8fnFyUR9wjfx7Mu0BuEA$IIOU/KwMqEZuFpq0uAGwJTLTgrI0Ep8g7p.XRgId3Ks' \
  --set api.adminAccount.tokenSigningKey=chapter15-lab-signing-key \
  --set externalWebhooksServer.tls.enabled=false \
  --set controller.allowCredentialsOverHTTP=true `# lab Git server without TLS` \
  --wait >/dev/null

say "Git repository kargo-demo, Argo CD applications, Kargo pipeline"
push_repo "$DIR/repo" kargo-demo
kubectl --context "$HUB" apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: repo-kargo-demo
  namespace: argocd
  labels: { argocd.argoproj.io/secret-type: repository }
stringData: { type: git, url: "$GITEA_INTERNAL/$GITEA_USER/kargo-demo.git", username: "$GITEA_USER", password: "$GITEA_PASS" }
YAML
kubectl --context "$HUB" apply -f "$DIR/manifests/argocd-apps.yaml" >/dev/null
# Pull requests need an existing target branch: create stage/prod once (a placeholder manifests.yaml).
if ! git ls-remote --exit-code "$GITEA_LOCAL/$GITEA_USER/kargo-demo.git" refs/heads/stage/prod >/dev/null 2>&1; then
  tmp=$(mktemp -d)
  (cd "$tmp" && git init -q -b stage/prod &&
    printf '# Rendered prod manifests. Kargo replaces this file through pull requests.\n' > manifests.yaml &&
    git -c user.name=Demo -c user.email=demo@example.com add -A &&
    git -c user.name=Demo -c user.email=demo@example.com commit -q -m "stage/prod: target branch for promotion pull requests" &&
    git push -q "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:3000/$GITEA_USER/kargo-demo.git" stage/prod)
  rm -rf "$tmp"
fi
kubectl --context "$HUB" -n kargo-demo delete promotiontask render-and-sync --ignore-not-found >/dev/null 2>&1 || true  # older lab version
yq 'select(.kind == "Project")' "$DIR/manifests/kargo-pipeline.yaml" | kubectl --context "$HUB" apply -f - >/dev/null
for _ in $(seq 1 30); do kubectl --context "$HUB" get ns kargo-demo >/dev/null 2>&1 && break; sleep 2; done
# A Gitea API token for Kargo: pull requests need the API, which refuses the password.
curl -fsS -u "$GITEA_USER:$GITEA_PASS" -X DELETE "$GITEA_LOCAL/api/v1/users/$GITEA_USER/tokens/kargo" >/dev/null 2>&1 || true
TOKEN=$(curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' \
  -d '{"name":"kargo","scopes":["write:repository","read:user"]}' "$GITEA_LOCAL/api/v1/users/$GITEA_USER/tokens" | jq -r .sha1)
kubectl --context "$HUB" -n kargo-demo create secret generic kargo-demo-repo \
  --from-literal=repoURL="$GITEA_INTERNAL/$GITEA_USER/kargo-demo.git" \
  --from-literal=username="$GITEA_USER" --from-literal=password="$TOKEN" \
  --dry-run=client -o yaml | kubectl --context "$HUB" label --local -f - kargo.akuity.io/cred-type=git -o yaml |
  kubectl --context "$HUB" apply -f - >/dev/null
kubectl --context "$HUB" apply -f "$DIR/manifests/kargo-pipeline.yaml" >/dev/null
for _ in $(seq 1 60); do
  n=$(kubectl --context "$HUB" -n kargo-demo get freight -o name 2>/dev/null | wc -l | tr -d ' ')
  [[ $n -gt 0 ]] && break; sleep 3
done
say "Freight discovered by the Warehouse"
kubectl --context "$HUB" -n kargo-demo get freight -o custom-columns=ALIAS:.alias,IMAGE:.images[0].tag,CREATED:.metadata.creationTimestamp
info "Kargo UI: http://127.0.0.1:8081 (admin / admin), project kargo-demo"
