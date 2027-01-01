#!/usr/bin/env bash
# Example 4: a Grafana dashboard as code, delivered by Argo CD.
#   Variant A: configmap.yaml (JSON embedded in the ConfigMap)
#   Variant B: dashboards/ (Kustomize configMapGenerator builds the same ConfigMap from the .json file)
# Both create the ConfigMap argocd-operational-dashboard, so the script runs them one after the other.
source "$(dirname "$0")/../00-lab/lib.sh"
require_hub
EX=example-4-export-grafana-dashboard
TITLE="ArgoCD / Operational / Overview"

UID_=argo-cd-operational-overview-kask

provisioned_from() { # <file>: the dashboard exists, sits in folder "Argo CD", and was loaded from this file
  curl -fsS -u "admin:$GRAFANA_PASS" "$GRAFANA_URL/api/dashboards/uid/$UID_" |
    jq -e --arg f "Argo CD/$1" '.meta.provisionedExternalId == $f and .meta.folderTitle == "Argo CD"' >/dev/null
}

check_grafana() { # <variant> <file name in the ConfigMap>
  retry 240 "Grafana loaded \"$TITLE\" from $2 into folder \"Argo CD\"" provisioned_from "$2"
  ok "$1: the Grafana sidecar loaded $2 into folder \"Argo CD\": $GRAFANA_URL/d/$UID_"
}

say "Commit the example, let Argo CD deploy variant A (configmap.yaml)"
publish "$EX"
argo_application ch11-example-4 "$EX" "$KPS_NS" "configmap.yaml"
wait_argo_app ch11-example-4
k -n "$KPS_NS" get configmap argocd-operational-dashboard -o jsonpath='{.metadata.labels.grafana_dashboard} {.metadata.annotations.grafana_folder}{"\n"}' | sed 's/^/    label grafana_dashboard=, folder: /'
check_grafana "variant A" argocd-operational-overview.json
pause "variant A done"

say "Switch the Application to variant B (dashboards/, Kustomize generator)"
info "kustomize build preview: $(kubectl kustomize "$CH11_DIR/$EX/dashboards" | yq -r '.kind + "/" + .metadata.name + " keys: " + (.data | keys | join(","))')"
argo_application ch11-example-4 "$EX/dashboards" "$KPS_NS"
retry 120 "Application uses dashboards/" bash -c "[[ \$(kubectl --context $HUB -n argocd get application ch11-example-4 -o jsonpath='{.status.sync.revision}{.status.sourceType}') == *Kustomize ]]"
wait_argo_app ch11-example-4
k -n "$KPS_NS" get configmap argocd-operational-dashboard -o jsonpath='{.data}' | jq -r 'keys[]' | sed 's/^/    ConfigMap key: /'
check_grafana "variant B" argocd-operational.json

say "The dashboard has data: Argo CD metrics are scraped"
retry 180 "argocd_app_info in Prometheus" prom_has 'argocd_app_info'
info "Applications Argo CD reports: $(prom_query 'argocd_app_info' | jq -r '[.[].metric.name] | join(", ")')"
