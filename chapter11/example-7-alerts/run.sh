#!/usr/bin/env bash
# Example 7: alert rules for the GitOps engine (Argo CD), checked with promtool and delivered by Argo CD.
#   ./run.sh          promtool check, deploy, verify the rules and their metrics, trigger ArgoAppDegraded (pending), clean up
#   ./run.sh check    only promtool (needs Docker, no cluster)
source "$(dirname "$0")/../00-lab/lib.sh"
EX=example-7-alerts
HERE="$CH11_DIR/$EX"

check() {
  say "promtool check rules (the PrometheusRule's spec is a normal rule file)"
  yq '.spec' "$HERE/rules-examples.yaml" >"$WORK/argocd-rules.yaml"
  docker run --rm --name ch11-promtool -v "$WORK:/work:ro" --entrypoint promtool "$PROMETHEUS_IMAGE" \
    check rules /work/argocd-rules.yaml | sed 's/^/    /'
}

deploy_verify() {
  require_hub
  say "Commit rules-examples.yaml, let Argo CD deploy it"
  publish "$EX"
  argo_application ch11-example-7 "$EX" "$KPS_NS" "rules-examples.yaml"
  wait_argo_app ch11-example-7
  retry 180 "rule groups argocd-applications and argocd-operations loaded" \
    bash -c "curl -fsS $PROM_URL/api/v1/rules | jq -e '[.data.groups[].name] | (index(\"argocd-applications\") != null and index(\"argocd-operations\") != null)'"
  # Prometheus 3 reports "unknown" until a rule was evaluated once (every 30 s in the lab).
  retry 120 "rules evaluated" bash -c "[[ \$(curl -fsS '$PROM_URL/api/v1/rules?type=alert' | jq -r '[.data.groups[].rules[] | select(.name==\"ArgoCDComponentDown\") | .state][0]') != unknown ]]"
  ok "Prometheus loaded both groups:"
  curl -fsS "$PROM_URL/api/v1/rules?type=alert" |
    jq -r '.data.groups[] | select(.name | startswith("argocd-")) | .rules[] | "      \(.name): \(.state)"'

  say "The metrics the rules use exist in this Argo CD version"
  local sel
  for sel in 'argocd_app_info{autosync_enabled="true"}' 'argocd_app_sync_total' 'up{job=~".*argocd.*"}' \
             'argocd_cluster_connection_status' \
             'workqueue_depth{job=~".*argocd.*", name=~"app_reconciliation_queue|app_operation_processing_queue"}' \
             'argocd_app_reconcile_bucket' 'argocd_notifications_deliveries_total'; do
    if prom_has "$sel"; then info "found:   $sel"; else info "missing: $sel"; fi
  done
  info "argocd_notifications_deliveries_total only exists after a notification was sent (none are configured in the lab)"

  say "Trigger: an Application that turns Degraded (local/broken-app.yaml)"
  publish "$EX/local" ch11-lab/broken-app
  argo_application ch11-broken-demo ch11-lab/broken-app broken-demo
  retry 300 "ArgoAppDegraded pending or firing" bash -c "[[ \$(curl -fsS '$PROM_URL/api/v1/rules?type=alert' | jq -r '[.data.groups[].rules[] | select(.name==\"ArgoAppDegraded\") | .state][0]') =~ ^(pending|firing)$ ]]"
  ok "ArgoAppDegraded is $(alert_state ArgoAppDegraded) for ch11-broken-demo (it fires after 'for: 10m')"
  if [[ "${KEEP_BROKEN:-0}" != "1" ]]; then
    k -n argocd delete application ch11-broken-demo --wait=false >/dev/null
    k delete namespace broken-demo --wait=false >/dev/null 2>&1 || true
    info "removed ch11-broken-demo (KEEP_BROKEN=1 keeps it, to watch the alert fire)"
  fi
}

case "${1:-all}" in
  check) check ;;
  all) check; deploy_verify ;;
  *) die "usage: $0 [check]" ;;
esac
