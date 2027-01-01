#!/usr/bin/env bash
# Example 20: the chapter's Docker and manual-delivery steps with the Flask app in Docker_Hello_World/.
#   1. docker build/run version 1.0 (the app as checked in): /, /name/<name>, /<name>
#   2. "Local development": uncomment the /datetime route (in a copy under .work/), build/run 2.0
#   3. "Deploying to the cluster": kind load the 2.0 image (instead of a registry push) and apply
#      first-cd-pipeline-deployment.yaml with the image name swapped in, then curl it
# Needs 00 (cluster ch02-examples) for step 3. Idempotent.
#   ./run.sh          everything
#   ./run.sh docker   only steps 1 and 2 (no cluster needed)
#   ./run.sh delete   remove the Deployment, Service and the local containers
#
# The manifest's image is a placeholder (yourusername/hello-world-py-app:2.0): the book has readers
# push their own image. This script never pushes; it uses `kind load docker-image` instead.
source "$(cd "$(dirname "$0")/.." && pwd)/00-lab/lib.sh"
need docker kind kubectl curl
APP_DIR="$CH02_DIR/Docker_Hello_World"
APP_DIR_V2="$WORK_DIR/hello-world-py-app-2.0"
MANIFEST="$APP_DIR/first-cd-pipeline-deployment.yaml"
PLACEHOLDER_IMAGE=yourusername/hello-world-py-app:2.0
RUN_NAME=ch02-hello-world-py-app

render() { sed "s#image: $PLACEHOLDER_IMAGE#image: $APP_IMAGE#" "$MANIFEST"; }
get() { curl -fsS "http://127.0.0.1:$1$2"; }

if [[ "${1:-}" == "delete" ]]; then
  docker rm -f "$RUN_NAME" >/dev/null 2>&1 || true
  if cluster_exists "$CLUSTER"; then render | k delete -f - --ignore-not-found; fi
  exit 0
fi

grep -q "image: $PLACEHOLDER_IMAGE" "$MANIFEST" || die "$MANIFEST no longer uses $PLACEHOLDER_IMAGE; update PLACEHOLDER_IMAGE"

run_local() { # <image>
  docker rm -f "$RUN_NAME" >/dev/null 2>&1 || true
  docker run -d --name "$RUN_NAME" -p "127.0.0.1:$PORT_FLASK_DOCKER:8080" "$1" >/dev/null
  for _ in $(seq 1 20); do curl -fs "http://127.0.0.1:$PORT_FLASK_DOCKER/" >/dev/null 2>&1 && break; sleep 1; done
}

say "1. docker build -t $APP_IMAGE_V1 Docker_Hello_World/   (book: hello-world-py-app:1.0)"
docker build -q -t "$APP_IMAGE_V1" -f "$APP_DIR/dockerfile" "$APP_DIR" >/dev/null
docker image inspect "$APP_IMAGE_V1" --format '    user={{.Config.User}} exposed={{json .Config.ExposedPorts}} cmd={{json .Config.Cmd}}'
run_local "$APP_IMAGE_V1"
printf '    GET /             -> %s\n' "$(get "$PORT_FLASK_DOCKER" /)"
printf '    GET /name/GitOps  -> %s\n' "$(get "$PORT_FLASK_DOCKER" /name/GitOps)"
printf '    GET /GitOps       -> %s   (book: curl localhost:8080/[YOUR_NAME_HERE])\n' "$(get "$PORT_FLASK_DOCKER" /GitOps)"
printf '    GET /datetime     -> %s   (no /datetime route yet, so /<name> answers)\n' "$(get "$PORT_FLASK_DOCKER" /datetime)"
printf '    runs as           -> %s\n' "$(docker exec "$RUN_NAME" id -un)"
[[ "$(get "$PORT_FLASK_DOCKER" /)" == "Hello, World!" ]] || die "unexpected answer from the 1.0 container"
[[ "$(get "$PORT_FLASK_DOCKER" /GitOps)" == "Hello, GitOps" ]] || die "unexpected answer from /GitOps"

say "2. uncomment the /datetime route (copy in .work/), docker build -t $APP_IMAGE"
rm -rf "$APP_DIR_V2"; mkdir -p "$APP_DIR_V2"; cp "$APP_DIR"/* "$APP_DIR_V2"/
sed -e '/^# from datetime import datetime/,/^#     return now.strftime/ { s/^# //; s/^#$//; }' "$APP_DIR/app.py" >"$APP_DIR_V2/app.py"
grep -q "^@app.route('/datetime')" "$APP_DIR_V2/app.py" || die "could not find the commented /datetime block in Docker_Hello_World/app.py"
diff -u "$APP_DIR/app.py" "$APP_DIR_V2/app.py" | sed -n '/^[-+][^-+]/p' | sed 's/^/    /' || true
docker build -q -t "$APP_IMAGE" -f "$APP_DIR_V2/dockerfile" "$APP_DIR_V2" >/dev/null
docker images --format '    {{.Repository}}:{{.Tag}}  {{.Size}}' ch02-hello-world-py-app
run_local "$APP_IMAGE"
dt=$(get "$PORT_FLASK_DOCKER" /datetime)
printf '    GET /datetime     -> %s\n' "$dt"
[[ "$dt" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]] || die "unexpected answer from /datetime"
docker rm -f "$RUN_NAME" >/dev/null
ok "both image versions work locally (container removed again)"
[[ "${1:-}" == "docker" ]] && exit 0

cluster_exists "$CLUSTER" || die "cluster $CLUSTER missing: run 00-lab/up.sh"
say "3. kind load docker-image $APP_IMAGE --name $CLUSTER   (instead of docker push)"
kind load docker-image "$APP_IMAGE" --name "$CLUSTER"

say "kubectl apply -f first-cd-pipeline-deployment.yaml (image: $PLACEHOLDER_IMAGE -> $APP_IMAGE)"
render | k apply -f -
# A rebuilt image keeps its tag; restart so the pod runs the image that was just loaded.
k -n "$NS" rollout restart deployment/first-cd-pipeline-deployment >/dev/null
k -n "$NS" rollout status deployment/first-cd-pipeline-deployment --timeout=180s
k -n "$NS" get deploy first-cd-pipeline-deployment -o wide
k -n "$NS" get svc first-cd-pipeline-service

say "curl through kubectl port-forward (127.0.0.1:$PORT_FLASK -> service port 80 -> container 8080)"
trap 'stop_port_forward flask' EXIT   # also on failure
port_forward flask "$PORT_FLASK" kubectl --kubeconfig "$KCFG" --context "$CTX" -n "$NS" port-forward --address 127.0.0.1 svc/first-cd-pipeline-service "$PORT_FLASK:80"
a=$(get "$PORT_FLASK" /); b=$(get "$PORT_FLASK" /name/Kubernetes); c=$(get "$PORT_FLASK" /datetime)
stop_port_forward flask
printf '    GET /                 -> %s\n    GET /name/Kubernetes  -> %s\n    GET /datetime         -> %s\n' "$a" "$b" "$c"
[[ "$a" == "Hello, World!" && -n "$c" ]] || die "unexpected answer from first-cd-pipeline-service"

say "the NodePort 30008 from inside the kind node"
printf '    %s\n' "$(node_curl 30008 /datetime)"
ok "your 2.0 image runs in kind and answers through the Service"
