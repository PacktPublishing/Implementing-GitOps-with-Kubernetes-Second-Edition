#!/usr/bin/env bash
# Creates the lab: three kind clusters (hub, dev, prod), a Git server (Gitea)
# and an OCI registry, all on the Docker network "kind".
source "$(dirname "$0")/lib.sh"
need docker; need kind; need kubectl; need helm; need git; need curl

docker network inspect kind >/dev/null 2>&1 || docker network create kind >/dev/null

say "Clusters"
for c in hub dev prod; do
  if kind get clusters 2>/dev/null | grep -qx "$c"; then info "$c exists"; else kind create cluster --config "$LAB_DIR/kind/$c.yaml"; fi
done

say "OCI registry (localhost:5001, in-cluster kind-registry:5000)"
docker inspect kind-registry >/dev/null 2>&1 ||
  docker run -d --restart=always --name kind-registry --network kind -p 127.0.0.1:5001:5000 "$REGISTRY_IMAGE" >/dev/null
info "ok"

say "Git server (http://127.0.0.1:3000, in-cluster http://gitea:3000)"
if ! docker inspect gitea >/dev/null 2>&1; then
  docker run -d --restart=always --name gitea --network kind -p 127.0.0.1:3000:3000 \
    -e GITEA__security__INSTALL_LOCK=true \
    -e GITEA__server__ROOT_URL=http://127.0.0.1:3000/ \
    -e GITEA__server__HTTP_PORT=3000 \
    -e GITEA__database__DB_TYPE=sqlite3 \
    -e GITEA__service__DISABLE_REGISTRATION=true \
    -e GITEA__repository__DEFAULT_BRANCH=main \
    -e GITEA__webhook__ALLOWED_HOST_LIST='*' \
    "$GITEA_IMAGE" >/dev/null
fi
for _ in $(seq 1 60); do curl -fs "$GITEA_LOCAL/api/healthz" >/dev/null 2>&1 && break; sleep 2; done
docker exec -u git gitea gitea admin user list 2>/dev/null | grep -q " $GITEA_USER " ||
  docker exec -u git gitea gitea admin user create --admin --username "$GITEA_USER" \
    --password "$GITEA_PASS" --email gitops@example.com --must-change-password=false >/dev/null
info "user $GITEA_USER / $GITEA_PASS"

say "Check: can a pod in dev reach Gitea and the registry by name?"
kubectl --context "$DEV" delete pod nettest --ignore-not-found >/dev/null
kubectl --context "$DEV" run nettest --restart=Never --image=curlimages/curl:8.11.1 -- \
  sh -c "curl -fsS -o /dev/null -w 'gitea %{http_code}\n' http://gitea:3000/api/healthz && curl -fsS -o /dev/null -w 'registry %{http_code}\n' http://kind-registry:5000/v2/" >/dev/null
kubectl --context "$DEV" wait pod nettest --for=jsonpath='{.status.phase}'=Succeeded --timeout=120s >/dev/null
kubectl --context "$DEV" logs nettest | sed 's/^/    /'
kubectl --context "$DEV" delete pod nettest >/dev/null

say "Lab is ready"
info "contexts:  $HUB  $DEV  $PROD"
info "Gitea:     $GITEA_LOCAL  ($GITEA_USER / $GITEA_PASS)"
info "Registry:  $REGISTRY_LOCAL"
