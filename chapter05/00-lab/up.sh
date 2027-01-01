#!/usr/bin/env bash
# Creates the chapter 5 lab: kind clusters ch05 and ch05-prod, a Gitea container
# (ch05-gitea), a registry container (ch05-registry) with the lab image simple-webapp,
# and Argo CD on ch05. Idempotent: re-running it is safe.
source "$(dirname "$0")/lib.sh"
need docker; need kind; need kubectl; need helm; need git; need curl; need yq
load_credentials

docker network inspect kind >/dev/null 2>&1 || docker network create kind >/dev/null

say "Clusters $CLUSTER and $CLUSTER_PROD (Kubernetes ${KIND_NODE_IMAGE##*:})"
for c in "$CLUSTER" "$CLUSTER_PROD"; do
  if kind get clusters 2>/dev/null | grep -qx "$c"; then info "$c exists"; else kind_create "$LAB_DIR/kind/$c.yaml"; fi
done

say "Image registry $REGISTRY_CONTAINER ($REGISTRY, from the nodes http://$REGISTRY_CONTAINER:5000)"
docker inspect "$REGISTRY_CONTAINER" >/dev/null 2>&1 ||
  docker run -d --restart=unless-stopped --name "$REGISTRY_CONTAINER" --network kind \
    -p "127.0.0.1:$REGISTRY_PORT:5000" "$REGISTRY_IMAGE" >/dev/null
# containerd on every node: pull localhost:18550/... from the registry container.
for c in "$CLUSTER" "$CLUSTER_PROD"; do
  for n in $(kind get nodes --name "$c"); do
    docker exec -i "$n" sh -c "mkdir -p /etc/containerd/certs.d/$REGISTRY && cat > /etc/containerd/certs.d/$REGISTRY/hosts.toml" <<TOML
[host."http://$REGISTRY_CONTAINER:5000"]
  capabilities = ["pull", "resolve"]
TOML
  done
done
for _ in $(seq 1 30); do curl -fs "http://127.0.0.1:$REGISTRY_PORT/v2/" >/dev/null 2>&1 && break; sleep 1; done

say "Build the lab image simple-webapp (tags: $SIMPLE_WEBAPP_TAGS)"
for t in $SIMPLE_WEBAPP_TAGS; do
  docker build -q --build-arg BASE_IMAGE="$PYTHON_IMAGE" --build-arg VERSION="$t" \
    -t "$WEBAPP_IMAGE:$t" "$LAB_DIR/simple-webapp" >/dev/null
  docker push -q "$WEBAPP_IMAGE:$t" >/dev/null
  info "$WEBAPP_IMAGE:$t"
done
# A node pulls one tag through containerd: proves the hosts.toml mapping.
for c in "$CLUSTER" "$CLUSTER_PROD"; do
  docker exec "$c-control-plane" crictl pull "$WEBAPP_IMAGE:${SIMPLE_WEBAPP_TAGS%% *}" >/dev/null ||
    die "node $c-control-plane cannot pull from $REGISTRY (clusters from before the registry: run 00-lab/down.sh, then up.sh)"
done
ok "pushed to $REGISTRY_CONTAINER; both clusters can pull it"

say "Git server Gitea ($GITEA_LOCAL, from the clusters $GITEA_INTERNAL)"
if ! docker inspect "$GITEA_CONTAINER" >/dev/null 2>&1; then
  docker run -d --restart=unless-stopped --name "$GITEA_CONTAINER" --network kind \
    -p "127.0.0.1:$GITEA_PORT:3000" \
    -e GITEA__security__INSTALL_LOCK=true \
    -e GITEA__server__ROOT_URL="$GITEA_LOCAL/" \
    -e GITEA__server__HTTP_PORT=3000 \
    -e GITEA__database__DB_TYPE=sqlite3 \
    -e GITEA__service__DISABLE_REGISTRATION=true \
    -e GITEA__repository__DEFAULT_BRANCH=main \
    "$GITEA_IMAGE" >/dev/null
fi
for _ in $(seq 1 60); do curl -fs "$GITEA_LOCAL/api/healthz" >/dev/null 2>&1 && break; sleep 2; done
docker exec -u git "$GITEA_CONTAINER" gitea admin user list 2>/dev/null | grep -q " $GITEA_USER " ||
  docker exec -u git "$GITEA_CONTAINER" gitea admin user create --admin --username "$GITEA_USER" \
    --password "$GITEA_PASS" --email gitops@example.com --must-change-password=false >/dev/null
ok "user $GITEA_USER (password in .work/credentials.env)"

say "Argo CD (chart argo-cd $ARGOCD_CHART_VERSION, release argocd, namespace argocd)"
# The same chart and release name as the service catalog's system/argocd, so
# Argo CD can later manage itself without a conflict.
yq '.["argo-cd"]' "$LAB_DIR/overlay/$EX_CATALOG/cluster/in-cluster/system/argocd/values.yaml" >"$WORK/argocd-values.yaml"
helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm \
  --version "$ARGOCD_CHART_VERSION" --kube-context "$CTX" -n argocd --create-namespace \
  -f "$WORK/argocd-values.yaml" --wait --timeout 10m >/dev/null
ok "Argo CD running"

say "Register the clusters in Argo CD (cluster secrets with labels)"
# in-cluster: the cluster Argo CD runs in. The secret only adds labels for the generators.
k apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: cluster-in-cluster
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    env: dev
    core-basic: enabled
    security-basic: enabled
stringData:
  name: in-cluster
  server: https://kubernetes.default.svc
  config: '{"tlsClientConfig":{"insecure":false}}'
YAML
info "in-cluster    env=dev core-basic=enabled security-basic=enabled"
# ch05-prod: reached over the Docker network with the kind admin certificate.
kc=$(kind get kubeconfig --internal --name "$CLUSTER_PROD")
ca=$(echo "$kc" | yq '.clusters[0].cluster.certificate-authority-data')
crt=$(echo "$kc" | yq '.users[0].user.client-certificate-data')
key=$(echo "$kc" | yq '.users[0].user.client-key-data')
k apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: cluster-ch05-prod
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    env: prod
stringData:
  name: ch05-prod
  server: https://$CLUSTER_PROD-control-plane:6443
  config: '{"tlsClientConfig":{"caData":"$ca","certData":"$crt","keyData":"$key"}}'
YAML
info "ch05-prod     env=prod (no core-basic: the service catalog skips it)"

say "Push the chapter 5 content to Gitea"
push_book

say "Check: can a pod reach Gitea by name?"
k delete pod nettest --ignore-not-found >/dev/null
k run nettest --restart=Never --image="$CURL_IMAGE" -- \
  curl -fsS -o /dev/null -w 'gitea %{http_code}\n' "$GITEA_INTERNAL/api/healthz" >/dev/null
k wait pod nettest --for=jsonpath='{.status.phase}'=Succeeded --timeout=180s >/dev/null
k logs nettest | sed 's/^/    /'
k delete pod nettest >/dev/null

pw=$(k -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
grep -q '^ARGOCD_PASS=' "$WORK/credentials.env" || echo "ARGOCD_PASS=$pw" >>"$WORK/credentials.env"
say "Lab is ready"
info "contexts:  $CTX  $CTX_PROD"
info "Argo CD:   $ARGOCD_URL  (admin / password in .work/credentials.env)"
info "Gitea:     $GITEA_LOCAL  ($GITEA_USER / password in .work/credentials.env)"
