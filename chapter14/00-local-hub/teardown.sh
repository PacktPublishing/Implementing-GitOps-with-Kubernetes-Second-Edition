#!/usr/bin/env bash
# Removes everything the examples created: the kind cluster, Gitea, and the local platform repository.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"

kind delete cluster --name "$CH14_HUB" || true
# cloud-provider-kind runs one container per LoadBalancer. They survive the cluster, and a new
# cluster with the same name would never get a LoadBalancer IP while they exist.
stale=$(docker ps -aq --filter "label=io.x-k8s.cloud-provider-kind.cluster=$CH14_HUB")
[[ -n "$stale" ]] && docker rm -f $stale >/dev/null
docker rm -f "$CH14_GITEA_NAME" >/dev/null 2>&1 || true
rm -rf "$CH14_ROOT/.work"
ok "removed cluster $CH14_HUB, Gitea, and $CH14_ROOT/.work"
