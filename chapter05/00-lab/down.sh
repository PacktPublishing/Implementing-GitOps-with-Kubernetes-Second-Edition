#!/usr/bin/env bash
# Deletes the chapter 5 lab: kind clusters ch05 and ch05-prod, the ch05-* containers
# (Gitea, registry), the local simple-webapp images and .work/. Touches nothing else.
source "$(dirname "$0")/lib.sh"
before=$(kubectl config current-context 2>/dev/null || true)
for c in "$CLUSTER" "$CLUSTER_PROD"; do
  if kind get clusters 2>/dev/null | grep -qx "$c"; then kind delete cluster --name "$c"; fi
done
for c in $(docker ps -a --format '{{.Names}}' | grep '^ch05-' | grep -v -- '-control-plane$' || true); do
  docker rm -f "$c" >/dev/null && info "removed container $c"
done
for t in $SIMPLE_WEBAPP_TAGS; do docker image rm "$WEBAPP_IMAGE:$t" >/dev/null 2>&1 || true; done
rm -rf "$WORK"
if [ -n "$before" ] && kubectl config get-contexts -o name 2>/dev/null | grep -qx "$before"; then
  kubectl config use-context "$before" >/dev/null
fi
say "Lab removed"
