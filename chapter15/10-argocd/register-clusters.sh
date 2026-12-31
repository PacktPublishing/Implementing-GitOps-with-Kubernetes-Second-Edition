#!/usr/bin/env bash
# Registers dev and prod with Argo CD as declarative cluster secrets.
# Look at what this means: the hub now holds admin credentials for every spoke.
# That is "the price of the hub" from the chapter.
source "$(dirname "$0")/../00-lab/lib.sh"

for c in dev prod; do
  kc=$(internal_kubeconfig "$c")
  server=$(echo "$kc" | yq '.clusters[0].cluster.server')
  ca=$(echo "$kc" | yq '.clusters[0].cluster.certificate-authority-data')
  cert=$(echo "$kc" | yq '.users[0].user.client-certificate-data')
  key=$(echo "$kc" | yq '.users[0].user.client-key-data')
  kubectl --context "$HUB" -n argocd apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: cluster-$c
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    chapter15/managed-by: argocd
    env: $c
stringData:
  name: $c
  server: $server
  config: |
    {"tlsClientConfig": {"caData": "$ca", "certData": "$cert", "keyData": "$key"}}
YAML
  info "registered $c ($server) with label env=$c"
done
