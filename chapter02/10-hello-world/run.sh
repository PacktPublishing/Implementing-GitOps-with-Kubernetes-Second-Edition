#!/usr/bin/env bash
# Example 10: the chapter's first manifests.
#   - hw-gitops-folks-pod.yaml ("Kubernetes manifest"): a single echo-server Pod
#   - hello-world-deployment.yaml ("Our first deployment"): nginxdemos/hello Deployment + NodePort Service
# Needs 00 (cluster ch02-examples). Idempotent.
#   ./run.sh          apply, wait, curl through a port-forward, stop the port-forward
#   ./run.sh delete   remove the Pod, Deployment and Service again
source "$(cd "$(dirname "$0")/.." && pwd)/00-lab/lib.sh"
need kind kubectl curl
cluster_exists "$CLUSTER" || die "cluster $CLUSTER missing: run 00-lab/up.sh"
MANIFEST="$CH02_DIR/hello-world-deployment.yaml"
POD="$CH02_DIR/hw-gitops-folks-pod.yaml"

if [[ "${1:-}" == "delete" ]]; then
  k delete -f "$POD" -n "$NS" --ignore-not-found; k delete -f "$MANIFEST" --ignore-not-found; exit 0
fi

# The book applies the Pod to the default namespace; here it goes to gitops-kubernetes so
# down.sh / delete clean it up together with the rest.
say "kubectl apply -f hw-gitops-folks-pod.yaml (namespace $NS)"
k apply -n "$NS" -f "$POD"
k -n "$NS" wait --for=condition=Ready pod/hw-gitops-folks --timeout=180s
trap 'stop_port_forward hello' EXIT   # also on failure
# echoserver:2.5 is multi-arch, but on arm64 nodes its nginx/Lua answers every request with a
# "PANIC: ... bad light userdata pointer" and an empty reply (seen on Apple Silicon, Dec 2026).
# The Pod is Running either way, which is all the book's section needs, so the HTTP check only warns.
arch=$(k get node "$CLUSTER-control-plane" -o jsonpath='{.status.nodeInfo.architecture}')
podip=$(k -n "$NS" get pod hw-gitops-folks -o jsonpath='{.status.podIP}')
if out=$(docker exec "$CLUSTER-control-plane" curl -fsS -m 5 "http://$podip:8080/" 2>/dev/null) && [[ "$out" == *'Hostname: hw-gitops-folks'* ]]; then
  echo "$out" | grep -E 'Hostname:|request_uri' | sed 's/^ */    /' | head -3 || true
  ok "the echo server Pod answered"
else
  warn "the Pod is Running, but echoserver:2.5 sent no HTTP answer (node arch: $arch; known to fail on arm64)"
  info "logs: kubectl --kubeconfig $KCFG --context $CTX -n $NS logs hw-gitops-folks"
fi

say "kubectl apply -f hello-world-deployment.yaml"
k apply -f "$MANIFEST"
k -n "$NS" rollout status deployment/hello-world-deployment --timeout=180s
k -n "$NS" get deploy,svc,pods -l app=hello-world -o wide 2>/dev/null || true
k -n "$NS" get svc hello-world-service

say "curl through kubectl port-forward (127.0.0.1:$PORT_HELLO -> service port 80)"
port_forward hello "$PORT_HELLO" kubectl --kubeconfig "$KCFG" --context "$CTX" -n "$NS" port-forward --address 127.0.0.1 svc/hello-world-service "$PORT_HELLO:80"
out=$(curl -fsS "http://127.0.0.1:$PORT_HELLO/")
stop_port_forward hello
echo "$out" | grep -E '<title>|Server&nbsp;address|Server&nbsp;name|server_address|server_name' | sed 's/^ */    /' | head -6 || true
[[ "$out" == *'Hello World'* ]] || die "unexpected response from hello-world-service"
ok "nginxdemos/hello answered with its 'Hello World' page"

say "the NodePort 30007 from inside the kind node (kind does not publish NodePorts to the host)"
node_curl 30007 | grep -o '<title>.*</title>' | sed 's/^/    /'
ok "NodePort 30007 answers too"
