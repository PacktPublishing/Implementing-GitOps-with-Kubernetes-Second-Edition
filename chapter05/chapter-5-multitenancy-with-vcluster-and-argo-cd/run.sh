#!/usr/bin/env bash
# Multitenancy with vCluster and Argo CD: one virtual cluster per team, delivered by Argo CD.
#   ./run.sh         deploy vcluster-team-a and vcluster-team-b, use them, test the TLS passthrough
#   ./run.sh clean   delete the vKSC (vksc/run.sh clean), both vClusters and their namespaces
#
# Needs the Traefik CRDs (IngressRouteTCP). The TLS passthrough test needs the service
# catalog's Traefik (websecure NodePort 30444 = https://127.0.0.1:18543): run the
# service catalog first (./run-all.sh 50).
source "$(dirname "$0")/../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_VCLUSTER"
TEAMS="a b"

if [ "${1:-}" = "clean" ]; then
  "$HERE/vksc/run.sh" clean   # first the vKSC, so Argo CD does not keep a cluster that is gone
  for t in $TEAMS; do
    k -n argocd delete applications.argoproj.io "vcluster-team-$t" --ignore-not-found
    k delete ns "vcluster-team-$t" --ignore-not-found --wait=false
  done
  exit 0
fi
need vcluster
k get crd ingressroutetcps.traefik.io >/dev/null 2>&1 || die "Traefik CRDs missing: run ./run-all.sh 30 or 50 first"

push_book >/dev/null
say "Two Applications (book files dev-team-a/ and dev-team-b/): wrapper chart optimization/vcluster + team values"
for t in $TEAMS; do apply_local "$HERE/dev-team-$t/vcluster-application.yaml"; done
for t in $TEAMS; do wait_app "vcluster-team-$t" argocd 900; done
for t in $TEAMS; do k -n "vcluster-team-$t" get statefulset,ingressroutetcp,resourcequota,limitrange -o name | sed "s/^/    vcluster-team-$t: /"; done

say "Inside vcluster-team-a: a namespace and a pod; the host sees only the synced pod"
# --background-proxy=false: no extra Docker container; the CLI port-forwards for this one command.
vc() { vcluster connect "vcluster-team-$1" -n "vcluster-team-$1" --context "$CTX" --background-proxy=false -s -- "${@:2}"; }
vc a kubectl get ns team-a-app >/dev/null 2>&1 || vc a kubectl create namespace team-a-app >/dev/null
vc a kubectl -n team-a-app get deploy hello >/dev/null 2>&1 ||
  vc a kubectl -n team-a-app create deployment hello --image=localhost:18550/simple-webapp:1.0.1-stable >/dev/null
vc a kubectl -n team-a-app rollout status deploy/hello --timeout=300s >/dev/null
info "vcluster-team-a namespaces: $(vc a kubectl get ns -o name | sed 's#namespace/##' | tr '\n' ' ')"
info "vcluster-team-b namespaces: $(vc b kubectl get ns -o name | sed 's#namespace/##' | tr '\n' ' ')"
info "host namespace vcluster-team-a pods: $(k -n vcluster-team-a get pods -o name | sed 's#pod/##' | tr '\n' ' ')"
info "the host has no namespace team-a-app: $(k get ns team-a-app >/dev/null 2>&1 && echo 'it does (unexpected)' || echo 'correct')"

say "TLS passthrough through Traefik (IngressRouteTCP, HostSNI vcluster-a.example.com)"
port=$(k -n traefik get svc traefik -o jsonpath='{.spec.ports[?(@.name=="websecure")].nodePort}' 2>/dev/null || true)
if [ "$port" != "30444" ]; then
  info "skipped: Traefik websecure is not on NodePort 30444 (run the service catalog, ./run-all.sh 50, then this again)"
else
  mkdir -p "$WORK/vcluster"
  (cd "$WORK/vcluster" && PRINT_ONLY=1 "$HERE/bonus/connect_vcluster_fleet.sh" "$CTX" | sed 's/^/    bonus script: /')
  (cd "$WORK/vcluster" && "$HERE/bonus/connect_vcluster_fleet.sh" "$CTX" "$WORK/vcluster/kubeconfigs" >/dev/null)
  for t in $TEAMS; do
    # vcluster-$t.example.com does not resolve in the lab: send the request to 127.0.0.1:18543
    # and keep the host name for SNI, which is what Traefik routes on.
    v=$(kubectl --kubeconfig "$WORK/vcluster/kubeconfigs/vcluster-team-$t.yaml" --context "vcluster-team-$t" \
      --server https://127.0.0.1:18543 --tls-server-name "vcluster-$t.example.com" version -o json 2>/dev/null | jq -r .serverVersion.gitVersion)
    ok "vcluster-$t.example.com via Traefik passthrough answers: Kubernetes $v (certificate valid for the extra SAN)"
  done
fi
ok "two teams, two virtual clusters, delivered by Argo CD"
