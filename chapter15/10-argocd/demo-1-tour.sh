#!/usr/bin/env bash
# Demo 1: the engine with a face, and the price of the hub.
source "$(dirname "$0")/../00-lab/lib.sh"
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null

say "One ApplicationSet generated one Application per registered cluster"
argocd app list --grpc-web -o wide
pause "open http://127.0.0.1:8080 and click podinfo-prod: the resource tree goes from Application to pod"

say "The resource tree, as the UI shows it (Application -> Deployment -> ReplicaSet -> Pod)"
argocd app get podinfo-prod -o tree --grpc-web | sed -n '/KIND\/NAME/,$p'

say "The price of the hub: it holds credentials for every spoke"
argocd cluster list --grpc-web
kubectl --context "$HUB" -n argocd get secrets -l argocd.argoproj.io/secret-type=cluster
info "Each secret contains a client certificate with cluster-admin rights on the spoke."
info "The application controller caches every object of every application in memory:"
kubectl --context "$HUB" -n argocd top pod -l app.kubernetes.io/name=argocd-application-controller 2>/dev/null ||
  info "(install metrics-server to see memory; the load test in the chapter measured this at scale)"
