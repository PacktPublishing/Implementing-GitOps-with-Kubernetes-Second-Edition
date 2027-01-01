#!/usr/bin/env bash
# Scale with ApplicationSet generators: one ApplicationSet, one Traefik per matching cluster.
#   ./run.sh         create the traefik ApplicationSet; it targets in-cluster (env=dev) and ch05-prod (env=prod)
#   ./run.sh clean   delete the ApplicationSet, its Applications and the traefik namespaces
source "$(dirname "$0")/../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_GENERATORS/traefik-applicationset-example"

if [ "${1:-}" = "clean" ]; then
  k -n argocd delete applicationset traefik --ignore-not-found
  k delete ns traefik --ignore-not-found --wait=false; kp delete ns traefik --ignore-not-found --wait=false
  exit 0
fi

push_book >/dev/null
if k -n argocd get applicationset ingress-traefik >/dev/null 2>&1; then
  # Both ApplicationSets generate in-cluster-traefik and install the same Helm release.
  info "note: removing the service catalog's ApplicationSet ingress-traefik (part 50); this example takes over in-cluster-traefik"
  info "      run the service catalog (./run-all.sh 50) again afterwards: part 60 needs its Traefik (NodePort 30444)"
  k -n argocd delete applicationset ingress-traefik --cascade=foreground --wait=true >/dev/null
fi

say "ApplicationSet traefik: two cluster generators, umbrella chart + per-cluster values (multi-source)"
apply_local "$HERE/traefik-applicationset.yaml"
for c in in-cluster ch05-prod; do wait_exists -n argocd applications.argoproj.io "$c-traefik"; done
for c in in-cluster ch05-prod; do wait_app "$c-traefik" argocd 600; done

say "What each generated Application renders"
for c in in-cluster ch05-prod; do
  printf '    %-11s sources=%s  cpu request=%s\n' "$c" \
    "$(k -n argocd get applications.argoproj.io "$c-traefik" -o json | jq '.spec.sources | length')" \
    "$(kubectl --context "kind-$( [ "$c" = in-cluster ] && echo "$CLUSTER" || echo "$CLUSTER_PROD")" -n traefik get deploy traefik -o jsonpath='{.spec.template.spec.containers[0].resources.requests.cpu}')"
done
info "300m comes from custom/traefik/values.yaml, layered over values.yaml (250m) through \$valuesRepo"
k -n argocd get applications.argoproj.io in-cluster-traefik -o json |
  jq -r '.spec.sources[] | "    source: \(.repoURL | sub(".*/"; "")) path=\(.path // "-") ref=\(.ref // "-")"'
ok "one ApplicationSet, two clusters, two Traefik releases"
info "Label another cluster secret with env=dev or env=prod and the generator adds an Application for it."
