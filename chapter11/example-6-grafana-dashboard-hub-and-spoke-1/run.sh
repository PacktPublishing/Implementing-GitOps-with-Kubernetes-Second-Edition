#!/usr/bin/env bash
# Example 6: one ApplicationSet delivers the shop dashboard to every cluster with the label shop=enabled
# (here: hub and spoke-1, two kind clusters). Each cluster's Grafana loads it into the folder "Shop".
source "$(dirname "$0")/../00-lab/lib.sh"
require_hub
EX=example-6-grafana-dashboard-hub-and-spoke-1
SRC="$EX/astronomy-shop-observability"

"$LAB_DIR/spoke-up.sh"

say "Commit the dashboard folder, apply the ApplicationSet (repoURL and path point to the lab Gitea)"
publish "$SRC"
yq ".spec.template.spec.source.repoURL = \"$REPO_URL_INTERNAL\" |
    .spec.template.spec.source.path = \"$SRC\"" "$CH11_DIR/$SRC/shop-observability.yaml" | k apply -f - >/dev/null
info "ApplicationSet shop-observability: book values except repoURL=$REPO_URL_INTERNAL path=$SRC"
retry 180 "two Applications generated" bash -c "[[ \$(kubectl --context $HUB -n argocd get applications -o name | grep -c shop-observability-) == 2 ]]"
wait_argo_app shop-observability-hub
wait_argo_app shop-observability-spoke-1

in_shop_folder() { # <grafana url>
  curl -fsS -u "admin:$GRAFANA_PASS" --get "$1/api/search" --data-urlencode "query=Astronomy Shop" |
    jq -e 'map(select(.title == "Astronomy Shop - Overview" and .folderTitle == "Shop")) | length == 1' >/dev/null
}
say "Both Grafanas show \"Astronomy Shop - Overview\" in the folder Shop"
retry 240 "hub Grafana has the dashboard" in_shop_folder "$GRAFANA_URL"
ok "hub:     $GRAFANA_URL/d/shop-overview"
retry 240 "spoke Grafana has the dashboard" in_shop_folder "$SPOKE_GRAFANA_URL"
ok "spoke-1: $SPOKE_GRAFANA_URL/d/shop-overview"
info "Argo CD: http://127.0.0.1:$ARGOCD_PORT/applications?search=shop-observability"
