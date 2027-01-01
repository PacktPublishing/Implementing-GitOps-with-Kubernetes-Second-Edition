#!/usr/bin/env bash
# Virtual service catalog (vKSC): steps 3 and 4 of the vCluster section. Needs part 60.
#   ./run.sh           register vcluster-team-a in the host Argo CD (labels env=vdev, core-basic,
#                      security-basic); the ApplicationSet vksc-cert-manager deploys cert-manager into it
#   ./run.sh argocd    step 4 (optional): add the label argocd=enabled; vksc-argocd deploys an Argo CD into it
#   ./run.sh clean     delete the vKSC ApplicationSets, their Applications, what they created inside
#                      vcluster-team-a, and the cluster registration
# See README.md in this folder for the guide.
source "$(dirname "$0")/../../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_VCLUSTER/vksc"
VC=vcluster-team-a
SECRET=cluster-$VC
# In-cluster address of the vCluster API. Argo CD runs in the same host cluster, and the
# vCluster certificate is valid for <name>.<namespace> (not for <name>.<namespace>.svc).
SERVER=https://$VC.$VC:443

vc() { vcluster connect "$VC" -n "$VC" --context "$CTX" --background-proxy=false -s -- "$@"; }

if [ "${1:-}" = "clean" ]; then
  for a in vksc-argocd vksc-cert-manager; do
    k -n argocd delete applicationset "$a" --cascade=foreground --wait=true --ignore-not-found
  done
  if k -n "$VC" get statefulset "$VC" >/dev/null 2>&1 && command -v vcluster >/dev/null 2>&1; then
    vc kubectl delete ns cert-manager argocd --ignore-not-found --wait=false >/dev/null 2>&1 || true
    vc kubectl delete crd -l app.kubernetes.io/instance=cert-manager --ignore-not-found >/dev/null 2>&1 || true
    vc kubectl delete crd -l app.kubernetes.io/part-of=argocd --ignore-not-found >/dev/null 2>&1 || true
  fi
  k -n argocd delete secret "$SECRET" --ignore-not-found
  exit 0
fi

need vcluster
k -n "$VC" get secret "vc-$VC" >/dev/null 2>&1 || die "$VC is not running: run ./run-all.sh 60 first"
push_book >/dev/null

say "Register $VC in the host Argo CD as a cluster with labels (the declarative form of 'argocd cluster add')"
# The vCluster chart stores an admin kubeconfig in the host Secret vc-<name>. The lab turns it
# into an Argo CD cluster Secret. The credentials are generated, so they are not in Git.
ca=$(k -n "$VC" get secret "vc-$VC" -o jsonpath='{.data.certificate-authority}')
crt=$(k -n "$VC" get secret "vc-$VC" -o jsonpath='{.data.client-certificate}')
key=$(k -n "$VC" get secret "vc-$VC" -o jsonpath='{.data.client-key}')
[ -n "$ca" ] && [ -n "$crt" ] && [ -n "$key" ] || die "Secret vc-$VC has no certificate-authority/client-certificate/client-key"
labels="env=vdev core-basic=enabled security-basic=enabled"
[ "${1:-}" = "argocd" ] && labels="$labels argocd=enabled"
# shellcheck disable=SC2086
k -n argocd create secret generic "$SECRET" \
  --from-literal=name="$VC" --from-literal=server="$SERVER" \
  --from-literal=config="{\"tlsClientConfig\":{\"caData\":\"$ca\",\"certData\":\"$crt\",\"keyData\":\"$key\"}}" \
  --dry-run=client -o yaml |
  yq '.metadata.labels."argocd.argoproj.io/secret-type" = "cluster"' | k apply -f - >/dev/null
# Labels are set separately, so "./run.sh" after "./run.sh argocd" removes argocd=enabled again.
[ "${1:-}" = "argocd" ] || k -n argocd label secret "$SECRET" argocd- >/dev/null 2>&1 || true
# shellcheck disable=SC2086
k -n argocd label secret "$SECRET" $labels --overwrite >/dev/null
k -n argocd get secret -l argocd.argoproj.io/secret-type=cluster \
  -o custom-columns='SECRET:.metadata.name,ENV:.metadata.labels.env,CORE-BASIC:.metadata.labels.core-basic,SECURITY-BASIC:.metadata.labels.security-basic,ARGOCD:.metadata.labels.argocd' | sed 's/^/    /'
info "env=vdev: the catalog ApplicationSets (env=dev/prod) ignore the vCluster; the vKSC ApplicationSets select it"

say "Step 3: the vKSC ApplicationSet vksc-cert-manager deploys the catalog's cert-manager chart into $VC"
apply_local "$HERE/cert-manager-applicationset.yaml"
wait_exists -n argocd applications.argoproj.io "$VC-cert-manager"
wait_app "$VC-cert-manager" argocd 900

if [ "${1:-}" = "argocd" ]; then
  say "Step 4 (optional): an Argo CD inside $VC, deployed by the host Argo CD (label argocd=enabled)"
  apply_local "$HERE/argocd-applicationset.yaml"
  wait_exists -n argocd applications.argoproj.io "$VC-argocd"
  wait_app "$VC-argocd" argocd 900
  info "inside $VC: $(vc kubectl -n argocd get deploy -o name | sed 's#.*/##' | tr '\n' ' ')"
  info "team access: vcluster connect $VC -n $VC -- kubectl -n argocd port-forward svc/argocd-server 8080:80"
else
  k -n argocd delete applicationset vksc-argocd --cascade=foreground --wait=true --ignore-not-found >/dev/null
fi

say "CRDs are per virtual cluster (no CRD version conflicts between teams)"
info "cert-manager CRDs in $VC: $(vc kubectl get crd -o name | grep -c 'cert-manager.io' || true)"
info "cert-manager CRDs in vcluster-team-b: $(vcluster connect vcluster-team-b -n vcluster-team-b --context "$CTX" --background-proxy=false -s -- kubectl get crd -o name | grep -c 'cert-manager.io' || true)"
info "cert-manager pods inside $VC: $(vc kubectl -n cert-manager get pods --no-headers | awk '{print $1"="$3}' | tr '\n' ' ')"
info "the same pods on the host (synced into namespace $VC): $(k -n "$VC" get pods -o name | grep -c cert-manager || true)"
ok "$VC is a labelled Argo CD cluster; the virtual service catalog deploys into it"
