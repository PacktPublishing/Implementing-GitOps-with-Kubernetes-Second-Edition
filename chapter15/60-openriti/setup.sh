#!/usr/bin/env bash
# kind-openriti: OpenRiti control plane + data plane on one kind cluster, and
# Flux (OpenRiti's default GitOps module) syncing the platform repository from Gitea.
# Takes about 8-12 minutes on the first run (image pulls). Idempotent.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
CTX=kind-openriti
CP=openchoreo-control-plane
DP=openchoreo-data-plane
k() { kubectl --context "$CTX" "$@"; }
h() { helm --kube-context "$CTX" "$@"; }

say "Cluster openriti (on the Docker network kind, next to Gitea)"
if kind get clusters 2>/dev/null | grep -qx openriti; then info "exists"
else
  prev=$(kubectl config current-context 2>/dev/null || true)
  kind create cluster --config "$DIR/kind.yaml"
  [[ -n $prev ]] && kubectl config use-context "$prev" >/dev/null   # kind switches the context; keep yours
fi

say "Prerequisites: Gateway API, cert-manager, External Secrets, kgateway, OpenBao"
k apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${OPENRITI_GATEWAY_API}/standard-install.yaml" >/dev/null
h upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager --version "$OPENRITI_CERT_MANAGER" \
  -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 300s >/dev/null
h upgrade --install external-secrets oci://ghcr.io/external-secrets/charts/external-secrets --version "$OPENRITI_ESO" \
  -n external-secrets --create-namespace --set installCRDs=true --wait --timeout 300s >/dev/null
h upgrade --install kgateway-crds oci://cr.kgateway.dev/kgateway-dev/charts/kgateway-crds --version "$OPENRITI_KGATEWAY" \
  -n "$CP" --create-namespace >/dev/null
h upgrade --install kgateway oci://cr.kgateway.dev/kgateway-dev/charts/kgateway --version "$OPENRITI_KGATEWAY" \
  -n "$CP" --create-namespace >/dev/null
h upgrade --install openbao oci://ghcr.io/openbao/charts/openbao --version "$OPENRITI_OPENBAO" \
  -n openbao --create-namespace -f "$DIR/manifests/values-openbao.yaml" --wait --timeout 300s >/dev/null
k apply -f "$DIR/manifests/secret-store.yaml" >/dev/null
info "ok"

say "CoreDNS: *.openchoreo.localhost -> the control plane gateway (what k3d's coredns-custom does)"
if ! k -n kube-system get cm coredns -o jsonpath='{.data.Corefile}' | grep -q openchoreo; then
  k -n kube-system get cm coredns -o jsonpath='{.data.Corefile}' | awk -v gw="gateway-default.$CP.svc.cluster.local" '
    /^ *kubernetes cluster.local/ { ind=$0; sub(/kubernetes.*/, "", ind)
      print ind "rewrite stop {"; print ind "  name regex (.+\\.)?openchoreo\\.localhost " gw; print ind "  answer auto"; print ind "}" }
    { print }' > /tmp/Corefile.$$
  k -n kube-system create cm coredns --from-file=Corefile=/tmp/Corefile.$$ --dry-run=client -o yaml | k apply -f - >/dev/null
  rm -f /tmp/Corefile.$$
  k -n kube-system rollout restart deploy coredns >/dev/null
fi
info "ok"

say "Control plane: ThunderID (identity), the OpenRiti controllers, API, MCP server and portal"
h upgrade --install thunder oci://ghcr.io/thunder-id/helm-charts/thunderid --version "$OPENRITI_THUNDER" \
  -n thunder --create-namespace -f "$DIR/manifests/values-thunder.yaml" >/dev/null
k -n thunder wait --for=condition=available --timeout=600s deployment -l app.kubernetes.io/name=thunderid >/dev/null
k apply -f "$DIR/manifests/backstage-secrets.yaml" >/dev/null
k -n "$CP" wait --for=condition=Ready externalsecret/backstage-secrets --timeout=180s >/dev/null
h upgrade --install openchoreo-control-plane oci://ghcr.io/openchoreo/helm-charts/openchoreo-control-plane \
  --version "$OPENRITI_VERSION" -n "$CP" --create-namespace -f "$DIR/manifests/values-cp.yaml" >/dev/null
k -n "$CP" wait --for=condition=available --timeout=600s deployment --all >/dev/null
k -n "$CP" wait --for=condition=Ready certificate/cluster-gateway-ca --timeout=180s >/dev/null
CA=$(k -n "$CP" get secret cluster-gateway-ca -o jsonpath='{.data.ca\.crt}' | base64 -d)
info "ok"

say "Data plane: the cluster agent connects outbound to the control plane's cluster gateway"
k create ns "$DP" --dry-run=client -o yaml | k apply -f - >/dev/null
k -n "$DP" create configmap cluster-gateway-ca --from-literal=ca.crt="$CA" --dry-run=client -o yaml | k apply -f - >/dev/null
h upgrade --install openchoreo-data-plane oci://ghcr.io/openchoreo/helm-charts/openchoreo-data-plane \
  --version "$OPENRITI_VERSION" -n "$DP" -f "$DIR/manifests/values-dp.yaml" >/dev/null
k -n "$DP" wait --for=condition=Ready certificate/cluster-agent-dataplane-tls --timeout=180s >/dev/null
AGENT_CA=$(k -n "$DP" get secret cluster-agent-tls -o jsonpath='{.data.ca\.crt}' | base64 -d)
AGENT_CA="$AGENT_CA" yq '.spec.clusterAgent.clientCA.value = strenv(AGENT_CA)' "$DIR/manifests/clusterdataplane.yaml" | k apply -f - >/dev/null
k -n "$DP" wait --for=condition=available --timeout=600s deployment --all >/dev/null
info "ClusterDataPlane default registered"

say "Flux, OpenRiti's default GitOps module"
h upgrade --install flux-operator oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator \
  --version "$FLUX_OPERATOR_VERSION" -n flux-system --create-namespace --wait >/dev/null
k apply -f "$DIR/manifests/fluxinstance.yaml" >/dev/null
k -n flux-system wait fluxinstance/flux --for=condition=Ready --timeout=600s >/dev/null
k -n flux-system create secret generic gitea --from-literal=username="$GITEA_USER" \
  --from-literal=password="$GITEA_PASS" --dry-run=client -o yaml | k apply -f - >/dev/null
info "ok"

say "Git: platform API and developer API in one repository (openriti-platform)"
push_repo "$DIR/repo" openriti-platform    # a re-run resets the repository to this content
k apply -f "$DIR/repo/flux/" >/dev/null
source "$DIR/flux-sync.sh"
synced "$CTX"
k -n flux-system get kustomizations
k get environments,deploymentpipelines,projects,components -n default

info ""
info "Next: ./forward.sh (in a second terminal), then ./demo-1-planes.sh"
