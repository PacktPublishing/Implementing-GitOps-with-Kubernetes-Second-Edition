#!/usr/bin/env bash
# Deletes everything chapter 2 created: the kind clusters ch02-examples and
# ch02-kubara, the containers ch02-*, the images ch02-hello-world-py-app:1.0/2.0,
# port-forwards started by the scripts, and .work/. Nothing else.
#   ./down.sh            all of it
#   ./down.sh --keep-work  keep .work/ (platform repository, passwords)
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
KEEP_WORK=0; [[ "${1:-}" == "--keep-work" ]] && KEEP_WORK=1

for f in "$WORK_DIR"/pf-*.pid; do
  [[ -f "$f" ]] || continue
  n=$(basename "$f" .pid); stop_port_forward "${n#pf-}"; info "stopped port-forward ${n#pf-}"
done
for c in "$CLUSTER" "$KUBARA_CLUSTER"; do
  if cluster_exists "$c"; then
    say "kind delete cluster --name $c"
    kind delete cluster --name "$c" --kubeconfig "$WORK_DIR/delete.kubeconfig"
  fi
done
rm -f "$WORK_DIR/delete.kubeconfig"
for c in $(docker ps -a --format '{{.Names}}' | grep '^ch02' || true); do
  say "docker rm -f $c"; docker rm -f "$c" >/dev/null
done
for i in "$APP_IMAGE_V1" "$APP_IMAGE"; do docker image rm "$i" >/dev/null 2>&1 && info "removed image $i" || true; done
if (( ! KEEP_WORK )); then rm -rf "$WORK_DIR"; info "removed .work/"; fi
ok "chapter 2 lab removed"
