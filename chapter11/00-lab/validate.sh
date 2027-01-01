#!/usr/bin/env bash
# Offline checks for every example. Needs Docker (for promtool), kubectl, helm, yq, jq; no cluster.
#   promtool check rules      examples 1, 2, 7 (the PrometheusRule spec is a rule file)
#   promtool test rules       example 2 (tests/slo-rules.test.yaml)
#   kubectl kustomize         examples 4 and 6
#   JSON parse                the dashboards
#   YAML parse                all YAML files outside Helm templates
#   example-5 run.sh validate helm template of the umbrella charts, kubara generate
source "$(dirname "$0")/lib.sh"
need docker kubectl helm yq jq

say "YAML parses"
n=0
for f in $(find "$CH11_DIR" -name '*.yaml' -not -path '*/templates/*' -not -path '*/.work/*' -not -path '*/ci/*'); do
  yq -e 'true' "$f" >/dev/null 2>&1 || die "YAML error in ${f#$CH11_DIR/}"; n=$((n + 1))
done
ok "$n YAML files"

say "promtool check rules"
mkdir -p "$WORK/rules"
for f in example-1-blackbox-exporter/probe-alert.yaml example-2-demo-shop/otel-demo-shop-prometheusrule.yaml example-7-alerts/rules-examples.yaml; do
  yq '.spec' "$CH11_DIR/$f" >"$WORK/rules/$(basename "$f")"
done
docker run --rm --name ch11-promtool -v "$WORK/rules:/rules:ro" --entrypoint promtool "$PROMETHEUS_IMAGE" \
  check rules /rules/probe-alert.yaml /rules/otel-demo-shop-prometheusrule.yaml /rules/rules-examples.yaml | sed 's/^/    /'

say "promtool test rules (SLO rules of example 2: healthy = 0, no traffic = empty, outage = both burn alerts)"
cp "$CH11_DIR/example-2-demo-shop/tests/slo-rules.test.yaml" "$WORK/rules/"
docker run --rm --name ch11-promtool -v "$WORK/rules:/rules:ro" -w /rules --entrypoint promtool "$PROMETHEUS_IMAGE" \
  test rules slo-rules.test.yaml | sed 's/^/    /'

say "Kustomize builds and dashboard JSON"
for d in example-4-export-grafana-dashboard/dashboards example-6-grafana-dashboard-hub-and-spoke-1/astronomy-shop-observability; do
  kubectl kustomize "$CH11_DIR/$d" | yq -e '.kind == "ConfigMap" and .metadata.labels.grafana_dashboard == "1"' >/dev/null
  ok "$d -> ConfigMap with label grafana_dashboard=1"
done
for f in $(find "$CH11_DIR" -name '*.json' -not -path '*/.work/*'); do jq -e . "$f" >/dev/null || die "JSON error in $f"; done
yq '.data[]' "$CH11_DIR/example-4-export-grafana-dashboard/configmap.yaml" | jq -e '.title' >/dev/null
ok "dashboard JSON parses (also the JSON embedded in example-4 configmap.yaml)"

"$CH11_DIR/example-5-add-otel-to-gitops-workflow/run.sh" validate
say "Offline validation passed"
