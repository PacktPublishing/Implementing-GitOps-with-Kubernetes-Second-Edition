#!/usr/bin/env bash
# Building a service catalog: umbrella charts + per-cluster values, selected by cluster labels.
#   ./run.sh            deploy the four catalog ApplicationSets (argocd, cert-manager, external-dns, ingress-traefik)
#   ./run.sh validate   render every catalog chart with helm (no cluster needed)
#   ./run.sh clean      delete the catalog ApplicationSets (Argo CD itself keeps running)
#
# Local changes against the book, merged only into the Gitea copy (00-lab/overlay/):
#   cluster/in-cluster/system/argocd/values.yaml     lab Argo CD settings, no Ingress (no DNS, no Let's Encrypt)
#   cluster/in-cluster/networking/traefik/values.yaml NodePort 30444 instead of LoadBalancer, smaller requests
#   cluster/in-cluster/dns/external-dns/values.yaml   in-memory DNS provider instead of a real one
source "$(dirname "$0")/../00-lab/lib.sh"
HERE="$CH05_DIR/$EX_CATALOG"
APPSETS="argocd cert-manager external-dns ingress-traefik"   # ApplicationSet names
APPS="argocd cert-manager external-dns traefik"              # generated Applications: in-cluster-<app>

if [ "${1:-}" = "validate" ]; then
  need helm; need yq
  tmp=$(mktemp -d)
  for c in system/argocd security/cert-manager dns/external-dns networking/traefik optimization/vcluster security/external-secrets security/kyverno; do
    name=$(basename "$c"); cp -R "$HERE/$c" "$tmp/$name"
    helm dependency build "$tmp/$name" >/dev/null 2>&1 || die "$c: helm dependency build failed"
    extra=""; [ -f "$HERE/cluster/in-cluster/$c/values.yaml" ] && extra="-f $HERE/cluster/in-cluster/$c/values.yaml"
    # shellcheck disable=SC2086
    n=$(helm template "$name" "$tmp/$name" -n "$name" -f "$tmp/$name/values.yaml" $extra | grep -c '^kind:') ||
      die "$c: helm template failed"
    printf '    \033[1;32mok\033[0m %-26s %3s objects (%s)\n' "$c" "$n" "$(yq '.dependencies[0].name + " " + .dependencies[0].version' "$tmp/$name/Chart.yaml")"
  done
  for t in a b; do
    n=$(helm template "vcluster-team-$t" "$tmp/vcluster" -n "vcluster-team-$t" -f "$tmp/vcluster/values.yaml" \
      -f "$HERE/cluster/vcluster-team-$t/optimization/vcluster/values.yaml" | grep -c '^kind:')
    printf '    \033[1;32mok\033[0m %-26s %3s objects\n' "vcluster-team-$t values" "$n"
  done
  kubectl kustomize "$HERE/kustomize/dns/external-dns-secrets" >/dev/null && printf '    \033[1;32mok\033[0m %s\n' "kustomize/dns/external-dns-secrets"
  rm -rf "$tmp"
  exit 0
fi

require_lab
if [ "${1:-}" = "clean" ]; then
  # The argocd Application manages Argo CD itself: delete the ApplicationSets without
  # cascading, so Argo CD and the add-ons keep running.
  for a in $APPSETS; do k -n argocd delete applicationset "$a" --cascade=orphan --ignore-not-found; done
  exit 0
fi

push_book >/dev/null
say "Cluster labels decide what a cluster gets"
k -n argocd get secret -l argocd.argoproj.io/secret-type=cluster \
  -o custom-columns='SECRET:.metadata.name,ENV:.metadata.labels.env,CORE-BASIC:.metadata.labels.core-basic,SECURITY-BASIC:.metadata.labels.security-basic' | sed 's/^/    /'
info "every catalog entry needs core-basic=enabled; cert-manager also security-basic=enabled. ch05-prod has neither."

say "Catalog ApplicationSets (book files in applicationsets/)"
if k -n argocd get applicationset traefik >/dev/null 2>&1; then
  # Both ApplicationSets generate in-cluster-traefik and install the same Helm release.
  info "note: removing the ApplicationSet traefik of the generators example (part 30); ingress-traefik takes over in-cluster-traefik"
  k -n argocd delete applicationset traefik --cascade=foreground --wait=true >/dev/null
  kp delete ns traefik --ignore-not-found --wait=false >/dev/null
fi
apply_local "$HERE/applicationsets"
for a in $APPS; do wait_exists -n argocd applications.argoproj.io "in-cluster-$a"; done
for a in $APPS; do wait_app "in-cluster-$a" argocd 900; done
k -n argocd get applications.argoproj.io ch05-prod-argocd >/dev/null 2>&1 && die "ch05-prod got a catalog app, check the labels"

say "What runs now"
for ns in argocd cert-manager external-dns traefik; do
  printf '    %-13s %s pods Running\n' "$ns" "$(k -n "$ns" get pods --no-headers --field-selector=status.phase=Running 2>/dev/null | wc -l | tr -d ' ')"
done
info "Argo CD now manages itself: in-cluster-argocd owns the argocd-server Deployment ($(k -n argocd get deploy argocd-server -o jsonpath='{.spec.replicas}') replicas from system/argocd/values.yaml)"
info "external-dns (in-memory provider): $(k -n external-dns logs deploy/external-dns --tail=200 2>/dev/null | grep -m1 -oE 'provider[^ ]*|inmemory' || echo 'see kubectl logs')"
info "Traefik websecure NodePort: $(k -n traefik get svc traefik -o jsonpath='{.spec.ports[?(@.name=="websecure")].nodePort}') -> https://127.0.0.1:18543"
ok "service catalog deployed to in-cluster; ch05-prod got nothing (labels)"
info "Not run: Let's Encrypt ClusterIssuer (letsencrypt: false), the Argo CD Ingress, real DNS records. See README.md."
