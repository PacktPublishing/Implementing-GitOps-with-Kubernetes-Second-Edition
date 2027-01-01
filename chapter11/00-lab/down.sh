#!/usr/bin/env bash
# Deletes the chapter 11 lab: the kind clusters ch11 and ch11-spoke, the container ch11-gitea,
# and .work/ (kubeconfig, generated credentials, Git clone). Touches nothing else.
source "$(dirname "$0")/lib.sh"
for c in "$HUB_NAME" "$SPOKE_NAME"; do
  if cluster_up "$c"; then kind delete cluster --name "$c" --kubeconfig "$KUBECONFIG"; fi
done
for n in "$GITEA_NAME" ch11-promtool; do docker rm -f "$n" >/dev/null 2>&1 || true; done
rm -rf "$WORK"
say "Lab removed"
