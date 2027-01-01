#!/usr/bin/env bash
# Creates the chapter 11 lab on one kind cluster (ch11):
#   Gitea (container ch11-gitea) as Git server, kube-prometheus-stack, Blackbox Exporter,
#   Traefik and Argo CD. Idempotent: run it again to repair a half-finished setup.
# The spoke cluster for example 6 is created by 00-lab/spoke-up.sh.
source "$(dirname "$0")/lib.sh"
need docker kind kubectl helm git curl jq yq

docker network inspect kind >/dev/null 2>&1 || docker network create kind >/dev/null

say "Cluster $HUB_NAME (kubeconfig: .work/kubeconfig, your ~/.kube/config is not changed)"
if cluster_up "$HUB_NAME"; then
  info "exists"
  kind export kubeconfig --name "$HUB_NAME" --kubeconfig "$KUBECONFIG" >/dev/null 2>&1
else
  kind create cluster --name "$HUB_NAME" --image "$KIND_NODE_IMAGE" --config "$LAB_DIR/kind/ch11.yaml" --kubeconfig "$KUBECONFIG"
fi

say "Git server $GITEA_NAME ($GITEA_LOCAL, in-cluster $GITEA_INTERNAL)"
if ! docker inspect "$GITEA_NAME" >/dev/null 2>&1; then
  docker run -d --restart=unless-stopped --name "$GITEA_NAME" --network kind -p "127.0.0.1:$GITEA_PORT:3000" \
    -e GITEA__security__INSTALL_LOCK=true \
    -e GITEA__server__ROOT_URL="$GITEA_LOCAL/" \
    -e GITEA__server__HTTP_PORT=3000 \
    -e GITEA__database__DB_TYPE=sqlite3 \
    -e GITEA__service__DISABLE_REGISTRATION=true \
    -e GITEA__repository__DEFAULT_BRANCH=main \
    "$GITEA_IMAGE" >/dev/null
fi
docker start "$GITEA_NAME" >/dev/null
retry 120 "Gitea healthy" curl -fs "$GITEA_LOCAL/api/healthz"
docker exec -u git "$GITEA_NAME" gitea admin user list 2>/dev/null | grep -q " $GITEA_USER " ||
  docker exec -u git "$GITEA_NAME" gitea admin user create --admin --username "$GITEA_USER" \
    --password "$GITEA_PASS" --email ch11@example.com --must-change-password=false >/dev/null
ensure_repo
info "user $GITEA_USER, password in .work/credentials.env; repository $GITEA_LOCAL/$GITEA_USER/$GITOPS_REPO"

helm_install() { # <context> <release> <namespace> <repo url> <chart> <version> <values file> [extra args]
  local ctx=$1 rel=$2 ns=$3 repo=$4 chart=$5 ver=$6 vals=$7; shift 7
  info "$rel ($chart $ver) in $ns"
  helm --kube-context "$ctx" upgrade --install "$rel" "$chart" --repo "$repo" --version "$ver" \
    -n "$ns" --create-namespace -f "$vals" --wait --timeout 10m "$@" >/dev/null
}

say "Helm releases on $HUB_NAME"
helm_install "$HUB" kube-prometheus-stack "$KPS_NS" https://prometheus-community.github.io/helm-charts \
  kube-prometheus-stack "$KPS_CHART_VERSION" "$LAB_DIR/values/kube-prometheus-stack.yaml" \
  --set grafana.adminPassword="$GRAFANA_PASS"
helm_install "$HUB" blackbox-exporter "$KPS_NS" https://prometheus-community.github.io/helm-charts \
  prometheus-blackbox-exporter "$BLACKBOX_CHART_VERSION" "$LAB_DIR/values/blackbox-exporter.yaml"
helm_install "$HUB" traefik traefik https://traefik.github.io/charts \
  traefik "$TRAEFIK_CHART_VERSION" "$LAB_DIR/values/traefik.yaml"
helm_install "$HUB" argocd argocd https://argoproj.github.io/argo-helm \
  argo-cd "$ARGOCD_CHART_VERSION" "$LAB_DIR/values/argo-cd.yaml"

say "Argo CD project hub-dev (the project name the chapter's ApplicationSet uses)"
k apply -f "$LAB_DIR/apps/project-hub-dev.yaml" >/dev/null
k -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d >"$WORK/argocd-admin-password"
chmod 600 "$WORK/argocd-admin-password"
ok "Argo CD admin password in .work/argocd-admin-password"

say "Check: Prometheus answers and Argo CD reaches Gitea"
retry 180 "Prometheus ready" curl -fs "$PROM_URL/-/ready"
ok "Prometheus $PROM_URL"
k -n argocd exec deploy/argocd-repo-server -- git ls-remote "$REPO_URL_INTERNAL" HEAD >/dev/null
ok "argocd-repo-server can read $REPO_URL_INTERNAL"

say "Lab is ready"
info "Grafana:    $GRAFANA_URL      admin / see .work/credentials.env (GRAFANA_PASS)"
info "Prometheus: $PROM_URL"
info "Argo CD:    http://127.0.0.1:$ARGOCD_PORT      admin / see .work/argocd-admin-password"
info "Gitea:      $GITEA_LOCAL      $GITEA_USER / see .work/credentials.env (GITEA_PASS)"
info "kubectl:    export KUBECONFIG=$KUBECONFIG; kubectl --context $HUB get pods -A"
