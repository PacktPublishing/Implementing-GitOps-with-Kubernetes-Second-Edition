#!/usr/bin/env bash
# Example 5: OpenTelemetry Collector, Operator and Tempo from a kubara catalog, plus an
# auto-instrumented demo app.
#   ./run.sh            validate, install, deploy the app, verify traces and metrics
#   ./run.sh validate   only the offline checks (no cluster needed): YAML, helm template, kubara generate
#   ./run.sh collector-cr  after ./run.sh: the collector as OpenTelemetryCollector resource with explicit image and RBAC
#
# kubara is not required. On the lab cluster the three umbrella charts from my-catalog are installed
# with Helm, with the same release names and namespaces kubara would use (= the service name).
source "$(dirname "$0")/../00-lab/lib.sh"
EX=example-5-add-otel-to-gitops-workflow
HERE="$CH11_DIR/$EX"
BUILD="$WORK/example-5"
CHARTS="opentelemetry-collector opentelemetry-operator tempo"

validate() {
  say "Catalog files parse as YAML"
  local f n=0
  for f in $(find "$HERE/my-catalog" "$HERE/platform-configs" -name '*.yaml' -not -path '*/templates/*'); do
    yq -e 'true' "$f" >/dev/null || die "YAML error in ${f#$CH11_DIR/}"; n=$((n + 1))
  done
  ok "$n files"

  say "Umbrella charts: helm dependency build and helm template (copied to .work/example-5)"
  rm -rf "$BUILD"; mkdir -p "$BUILD"
  cp -R "$HERE/my-catalog/platform-components/helm/." "$BUILD/"
  for c in $CHARTS; do
    helm dependency build "$BUILD/$c" >/dev/null
    helm template "$c" "$BUILD/$c" -n "$c" >"$BUILD/$c.rendered.yaml"
    ok "$c ($(yq '.dependencies[0].name + " " + .dependencies[0].version' "$BUILD/$c/Chart.yaml")): $(grep -c '^kind:' "$BUILD/$c.rendered.yaml") objects"
  done
  # The chart renders the current component names: otlp/tempo becomes otlp_grpc/tempo, k8sattributes k8s_attributes.
  yq 'select(.kind == "ConfigMap" and .metadata.name == "opentelemetry-collector") | .data.relay' \
    "$BUILD/opentelemetry-collector.rendered.yaml" >"$BUILD/collector-relay.yaml"
  yq -e '(.service.pipelines.traces.exporters[0] | test("tempo")) and .service.pipelines.metrics.exporters[0] == "prometheusremotewrite"' \
    "$BUILD/collector-relay.yaml" >/dev/null || die "unexpected collector pipelines (see .work/example-5/collector-relay.yaml)"
  ok "collector pipelines: traces -> $(yq '.service.pipelines.traces.exporters[0]' "$BUILD/collector-relay.yaml"), metrics -> prometheusremotewrite"

  say "values-otel.yaml merges into kube-prometheus-stack values"
  yq '.["kube-prometheus-stack"]' "$HERE/platform-configs/hub/helm/kube-prometheus-stack/values-otel.yaml" >"$BUILD/values-otel.flat.yaml"
  ok "Grafana data sources: $(yq -r '[.grafana.additionalDataSources[].name] | join(", ")' "$BUILD/values-otel.flat.yaml"); remote write receiver: $(yq '.prometheus.prometheusSpec.enableRemoteWriteReceiver' "$BUILD/values-otel.flat.yaml")"

  if command -v kubara >/dev/null 2>&1; then
    say "kubara generate --helm --catalog ./my-catalog (in .work/example-5/kubara; also pulls kubara's default OCI catalog, needs internet)"
    mkdir -p "$BUILD/kubara"
    ( cd "$BUILD/kubara"
      export KUBARA_UPDATE_CHECK=0
      [[ -f config.yaml ]] || kubara init --local --renovate=false </dev/null >/dev/null 2>&1
      yq -i '.spec.hub.services.opentelemetry-collector.status = "enabled" |
             .spec.hub.services.opentelemetry-operator.status = "enabled" |
             .spec.hub.services.tempo.status = "enabled"' config.yaml
      kubara generate --helm --catalog "$HERE/my-catalog" </dev/null >generate.log 2>&1 || { tail -20 generate.log; exit 1; }
    ) || die "kubara generate failed (log: .work/example-5/kubara/generate.log)"
    for c in $CHARTS; do
      [[ -d "$BUILD/kubara/platform-components/helm/$c" ]] || die "kubara did not generate $c"
    done
    grep -q 'opentelemetry-collector' "$BUILD/kubara/platform-configs/"*/helm/argo-cd/values.generated.yaml ||
      die "kubara did not add the services to the Argo CD values"
    ok "kubara $(kubara --version 2>/dev/null | awk '{print $NF}') generated the three charts and added them to the Argo CD ApplicationSet values"
  else
    info "kubara not installed: skipped kubara generate (optional)"
  fi
}

install() {
  require_hub
  say "cert-manager $CERT_MANAGER_VERSION (the Operator's admission webhook needs it; kubara deploys it by default)"
  helm --kube-context "$HUB" upgrade --install cert-manager cert-manager --repo https://charts.jetstack.io \
    --version "$CERT_MANAGER_VERSION" -n cert-manager --create-namespace --set crds.enabled=true --wait --timeout 10m >/dev/null
  ok "cert-manager"

  say "Install the umbrella charts (release and namespace = service name, as kubara does)"
  helm --kube-context "$HUB" upgrade --install tempo "$BUILD/tempo" -n tempo --create-namespace \
    -f "$HERE/local/values-tempo-local.yaml" --wait --timeout 10m >/dev/null
  ok "tempo"
  helm --kube-context "$HUB" upgrade --install opentelemetry-operator "$BUILD/opentelemetry-operator" \
    -n opentelemetry-operator --create-namespace --wait --timeout 10m >/dev/null
  ok "opentelemetry-operator"
  helm --kube-context "$HUB" upgrade --install opentelemetry-collector "$BUILD/opentelemetry-collector" \
    -n opentelemetry-collector --create-namespace -f "$HERE/local/values-collector-local.yaml" --wait --timeout 10m >/dev/null
  ok "opentelemetry-collector"

  say "kube-prometheus-stack: values-otel.yaml (remote write receiver, Tempo data source)"
  helm --kube-context "$HUB" upgrade kube-prometheus-stack kube-prometheus-stack \
    --repo https://prometheus-community.github.io/helm-charts --version "$KPS_CHART_VERSION" -n "$KPS_NS" \
    --reuse-values -f "$BUILD/values-otel.flat.yaml" --wait --timeout 10m >/dev/null
  ok "Prometheus accepts remote write; Grafana has the data source Tempo"
}

app() {
  require_hub
  say "Demo app: kubectl apply -f otel-demo.yaml (Instrumentation, hello, loadgen)"
  k apply -f "$HERE/otel-demo.yaml" >/dev/null
  k -n otel-demo rollout status deploy/hello --timeout=300s >/dev/null
  local init
  init=$(k -n otel-demo get pod -l app=hello -o jsonpath='{.items[0].spec.initContainers[*].name}')
  if [[ "$init" != *opentelemetry-auto-instrumentation-nodejs* ]]; then
    info "pod started before the Instrumentation existed; restarting it"
    k -n otel-demo rollout restart deploy/hello >/dev/null
    k -n otel-demo rollout status deploy/hello --timeout=300s >/dev/null
    init=$(k -n otel-demo get pod -l app=hello -o jsonpath='{.items[0].spec.initContainers[*].name}')
  fi
  [[ "$init" == *opentelemetry-auto-instrumentation-nodejs* ]] || die "no auto-instrumentation init container"
  ok "the Operator added the init container: $init"
}

tempo_has_traces() {
  curl -fsS -u "admin:$GRAFANA_PASS" --get "$GRAFANA_URL/api/datasources/proxy/uid/tempo/api/search" \
    --data-urlencode 'q={ resource.service.name = "hello" }' --data-urlencode 'limit=5' |
    jq -e '(.traces | length) > 0' >/dev/null
}

verify() {
  require_hub
  say "Traces: Grafana -> data source Tempo -> { resource.service.name = \"hello\" }"
  retry 300 "Tempo returns traces for service hello" tempo_has_traces
  curl -fsS -u "admin:$GRAFANA_PASS" --get "$GRAFANA_URL/api/datasources/proxy/uid/tempo/api/search" \
    --data-urlencode 'q={ resource.service.name = "hello" }' --data-urlencode 'limit=3' |
    jq -r '.traces[] | "    trace \(.traceID)  \(.rootTraceName)  \(.durationMs // 0) ms"'
  ok "traces arrive in Tempo through the Collector"

  say "Metrics: Collector -> Prometheus remote write"
  retry 300 "metrics of service hello in Prometheus" prom_has 'count({job=~".*hello"})'
  info "series from hello: $(prom_value 'count({job=~".*hello"})'), e.g. $(prom_query 'topk(1, {job=~".*hello"})' | jq -r '.[0].metric.__name__')"
  ok "metrics arrive in Prometheus"
  info "Grafana Explore: $GRAFANA_URL/explore (data source Tempo)"
  info "Collector logs: kubectl --context $HUB -n opentelemetry-collector logs deploy/opentelemetry-collector --tail=50"
}

# The collector as an OpenTelemetryCollector custom resource (collector-cr/), delivered by Argo CD.
# Needs the Operator and Tempo from install(). Lab changes, made in the Git clone before the commit:
# no Loki in the lab (logs pipeline removed), Prometheus without the /prometheus route prefix, 1 replica.
cr_tempo_has() { # <TraceQL>
  curl -fsS -u "admin:$GRAFANA_PASS" --get "$GRAFANA_URL/api/datasources/proxy/uid/tempo/api/search" \
    --data-urlencode "q=$1" --data-urlencode 'limit=5' | jq -e '(.traces | length) > 0' >/dev/null
}
collector_cr() {
  require_hub
  k -n opentelemetry-operator get deploy >/dev/null 2>&1 && k -n tempo get statefulset tempo >/dev/null 2>&1 ||
    die "the Operator and Tempo are not installed: run $EX/run.sh first"
  say "Commit collector-cr/ (OpenTelemetryCollector, ServiceAccount, RBAC), Argo CD applies it"
  publish "$EX/collector-cr"
  repo_lock
  yq -i 'del(.spec.config.service.pipelines.logs) | del(.spec.config.exporters["otlphttp/loki"]) |
         .spec.replicas = 1 |
         .spec.config.exporters.prometheusremotewrite.endpoint = "http://kube-prometheus-stack-prometheus.kube-prometheus-stack.svc:9090/api/v1/write"' \
    "$GITOPS_CLONE/$EX/collector-cr/otel-collector.yaml"
  commit_push "collector-cr: lab endpoints (no Loki, no route prefix)"
  repo_unlock
  argo_application ch11-example-5-collector-cr "$EX/collector-cr" observability
  wait_argo_app ch11-example-5-collector-cr
  retry 300 "Deployment otel-collector ready" k -n observability rollout status deploy/otel-collector --timeout=10s
  ok "collector image: $(k -n observability get deploy otel-collector -o jsonpath='{.spec.template.spec.containers[0].image}'), service account: $(k -n observability get deploy otel-collector -o jsonpath='{.spec.template.spec.serviceAccountName}')"

  say "Send test traces and metrics to otel-collector.observability.svc:4317 (telemetrygen)"
  local img=ghcr.io/open-telemetry/opentelemetry-collector-contrib/telemetrygen:v0.161.0 sig
  for sig in traces metrics; do
    k -n observability delete pod "telemetrygen-$sig" --ignore-not-found >/dev/null
    k -n observability run "telemetrygen-$sig" --image "$img" --restart=Never -- \
      "$sig" --otlp-endpoint otel-collector.observability.svc:4317 --otlp-insecure --service collector-cr-check \
      --duration 60s --rate 2 >/dev/null
  done
  retry 300 "Tempo has traces with cluster=hub and k8s attributes" \
    cr_tempo_has '{ resource.service.name = "collector-cr-check" && resource.cluster = "hub" && resource.k8s.namespace.name = "observability" }'
  ok "traces in Tempo carry cluster=hub (resource processor) and k8s.namespace.name (k8sattributes, RBAC works)"
  retry 300 "metrics with cluster=hub in Prometheus" prom_has 'count({service_name="collector-cr-check", cluster="hub"})'
  ok "metrics in Prometheus: $(prom_query 'topk(1, {service_name="collector-cr-check", cluster="hub"})' | jq -r '.[0].metric | "\(.__name__) cluster=\(.cluster) k8s_pod_name=\(.k8s_pod_name // "-")"')"
  if k -n observability logs deploy/otel-collector --tail=200 | grep -i -E 'forbidden|cannot list' >/dev/null; then
    die "collector logs show RBAC errors: kubectl -n observability logs deploy/otel-collector"
  fi
  ok "no RBAC errors in the collector logs"
  k -n observability delete pod telemetrygen-traces telemetrygen-metrics --ignore-not-found >/dev/null
}

case "${1:-all}" in
  validate) validate ;;
  collector-cr) collector_cr ;;
  all) validate; install; app; verify ;;
  *) die "usage: $0 [validate|collector-cr]" ;;
esac
