#!/usr/bin/env bash
# Creates the spoke cluster for example 6 (ch11-spoke) with its own Prometheus and Grafana,
# and registers both clusters in the hub's Argo CD with the label shop=enabled:
#   hub     = the cluster Argo CD runs in (https://kubernetes.default.svc)
#   spoke-1 = ch11-spoke (https://ch11-spoke-control-plane:6443 inside the Docker network "kind")
source "$(dirname "$0")/lib.sh"
need docker kind kubectl helm yq
require_hub

say "Cluster $SPOKE_NAME"
if cluster_up "$SPOKE_NAME"; then
  info "exists"
  kind export kubeconfig --name "$SPOKE_NAME" --kubeconfig "$KUBECONFIG" >/dev/null 2>&1
else
  kind create cluster --name "$SPOKE_NAME" --image "$KIND_NODE_IMAGE" --config "$LAB_DIR/kind/ch11-spoke.yaml" --kubeconfig "$KUBECONFIG"
fi

say "kube-prometheus-stack on $SPOKE_NAME (Prometheus and Grafana, no Alertmanager)"
helm --kube-context "$SPOKE" upgrade --install kube-prometheus-stack kube-prometheus-stack \
  --repo https://prometheus-community.github.io/helm-charts --version "$KPS_CHART_VERSION" \
  -n "$KPS_NS" --create-namespace -f "$LAB_DIR/values/kube-prometheus-stack-spoke.yaml" \
  --set grafana.adminPassword="$GRAFANA_PASS" --wait --timeout 10m >/dev/null
ok "Grafana on the spoke: $SPOKE_GRAFANA_URL"

say "Register hub and spoke-1 in Argo CD (cluster secrets with label shop=enabled)"
kc="$WORK/spoke-internal.kubeconfig"
kind get kubeconfig --internal --name "$SPOKE_NAME" >"$kc"
chmod 600 "$kc"
ca=$(yq '.clusters[0].cluster.certificate-authority-data' "$kc")
crt=$(yq '.users[0].user.client-certificate-data' "$kc")
key=$(yq '.users[0].user.client-key-data' "$kc")
server=$(yq '.clusters[0].cluster.server' "$kc")
k apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: cluster-hub
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    shop: enabled
stringData:
  name: hub
  server: https://kubernetes.default.svc
  config: '{"tlsClientConfig":{"insecure":false}}'
---
apiVersion: v1
kind: Secret
metadata:
  name: cluster-spoke-1
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    shop: enabled
stringData:
  name: spoke-1
  server: $server
  config: '{"tlsClientConfig":{"caData":"$ca","certData":"$crt","keyData":"$key"}}'
YAML
ok "hub -> https://kubernetes.default.svc, spoke-1 -> $server"
