#!/usr/bin/env bash
# Example 2: an availability SLO as PrometheusRule (multi-window, multi-burn-rate).
#   ./run.sh           deploy rule (Argo CD) and shop (Helm), break the shop, wait for the fast-burn alert, repair
#   ./run.sh deploy    only deploy the rule, the shop and the Ingress
#   ./run.sh break     scale the frontend to 0 and wait until ShopErrorBudgetBurnFast fires (about 7 minutes)
#   ./run.sh restore   scale the frontend back to 1
#   WAIT_SLOW=1 ./run.sh break   also wait for ShopErrorBudgetBurnSlow (about 26 minutes)
#   ./run.sh gate      the error budget as a gate before promotion to prod (promotion-gate/run.sh, no shop needed)
source "$(dirname "$0")/../00-lab/lib.sh"
require_hub
EX=example-2-demo-shop
HERE="$CH11_DIR/$EX"
SLI_TOTAL='sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes"}[5m]))'

deploy() {
  say "Commit the PrometheusRule, let Argo CD deploy it into namespace shop"
  publish "$EX"
  argo_application ch11-example-2 "$EX" shop "otel-demo-shop-prometheusrule.yaml"
  wait_argo_app ch11-example-2
  retry 180 "rule group shop-slo-recording loaded" rule_loaded shop-slo-recording
  ok "Prometheus loaded shop-slo-recording and shop-slo-alerts"

  say "Install the shop with Helm, not GitOps (it is scaled to zero on purpose later)"
  info "values: otel-demo-shop-helm-values.yaml (book) + local/values-local.yaml (lab: smaller, load via Traefik)"
  helm --kube-context "$HUB" upgrade --install otel-demo opentelemetry-demo \
    --repo https://open-telemetry.github.io/opentelemetry-helm-charts --version "$OTEL_DEMO_CHART_VERSION" \
    --namespace shop --create-namespace \
    --values "$HERE/otel-demo-shop-helm-values.yaml" --values "$HERE/local/values-local.yaml" \
    --wait --timeout 20m >/dev/null
  ok "otel-demo $OTEL_DEMO_CHART_VERSION: $(k -n shop get deploy --no-headers | wc -l | tr -d ' ') Deployments ready"

  say "Expose the shop through Traefik (otel-demo-shop-service.yaml without TLS and host for kind)"
  yq 'select(.kind=="Ingress") |= (del(.metadata.annotations) | del(.spec.tls) | del(.spec.rules[0].host))' \
    "$HERE/otel-demo-shop-service.yaml" | k apply -f - >/dev/null
  retry 120 "shop answers on http://127.0.0.1:$SHOP_PORT" curl -fsS -o /dev/null "http://127.0.0.1:$SHOP_PORT/"
  ok "shop: http://127.0.0.1:$SHOP_PORT/"

  say "Traefik counts the requests; the recording rules turn them into the SLI"
  retry 600 "traefik_service_requests_total for shop-shop-80@kubernetes" prom_has "$SLI_TOTAL > 0"
  info "requests/s through Traefik: $(prom_value "$SLI_TOTAL")"
  # "or vector(0)" in the rule: without any 5xx the ratio is 0, not empty.
  retry 120 "slo:sli_error:ratio_rate5m has a value" prom_has 'slo:sli_error:ratio_rate5m{service="shop"}'
  info "error ratio 5m (healthy shop): $(prom_value 'slo:sli_error:ratio_rate5m{service="shop"}')"
  info "objective: $(prom_value 'slo:objective:ratio{service="shop"}'), error budget: $(prom_value 'slo:error_budget:ratio{service="shop"}')"
}

break_shop() {
  say "Outage: kubectl -n shop scale deploy frontend --replicas=0"
  k -n shop scale deploy frontend --replicas=0 >/dev/null
  local start; start=$(date +%s)
  info "Fast burn needs the 5m and 1h ratios above 7.2 % plus 2 minutes 'for': about 6-7 minutes"
  until [[ "$(alert_state ShopErrorBudgetBurnFast)" == "firing" ]]; do
    (( $(date +%s) - start > 1200 )) && die "ShopErrorBudgetBurnFast did not fire within 20 minutes"
    printf '    %3ss  ratio5m=%-8s ratio1h=%-8s fast=%-8s slow=%s\n' "$(( $(date +%s) - start ))" \
      "$(prom_value 'slo:sli_error:ratio_rate5m{service="shop"}' | cut -c1-6)" \
      "$(prom_value 'slo:sli_error:ratio_rate1h{service="shop"}' | cut -c1-6)" \
      "$(alert_state ShopErrorBudgetBurnFast)" "$(alert_state ShopErrorBudgetBurnSlow)"
    sleep 30
  done
  ok "ShopErrorBudgetBurnFast is firing after $(( $(date +%s) - start ))s (ShopErrorBudgetBurnSlow: $(alert_state ShopErrorBudgetBurnSlow))"
  if [[ "${WAIT_SLOW:-0}" == "1" ]]; then
    until [[ "$(alert_state ShopErrorBudgetBurnSlow)" == "firing" ]]; do
      (( $(date +%s) - start > 2400 )) && die "ShopErrorBudgetBurnSlow did not fire within 40 minutes"
      sleep 60
    done
    ok "ShopErrorBudgetBurnSlow is firing after $(( $(date +%s) - start ))s"
  fi
  info "Look at it: $PROM_URL/alerts and Alertmanager http://127.0.0.1:$ALERTMANAGER_PORT"
}

restore() {
  say "Repair: scale the frontend back to 1"
  k -n shop scale deploy frontend --replicas=1 >/dev/null
  k -n shop rollout status deploy frontend --timeout=300s >/dev/null
  ok "frontend is back. The alerts resolve once the 5m and 1h ratios drop below the thresholds"
}

case "${1:-all}" in
  deploy) deploy ;;
  break) break_shop ;;
  restore) restore ;;
  gate) exec "$HERE/promotion-gate/run.sh" ;;
  all) deploy; pause "shop is healthy"; break_shop; pause "alert is firing"; restore ;;
  *) die "usage: $0 [deploy|break|restore|gate]" ;;
esac
