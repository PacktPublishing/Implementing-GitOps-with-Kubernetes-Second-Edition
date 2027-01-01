#!/usr/bin/env bash
# Example 1: external observability. A Probe and a PrometheusRule, delivered by Argo CD from Git.
# The Probe has two targets: https://example.com answers (needs internet),
# https://broken.example.invalid fails by design (.invalid never resolves, RFC 6761).
# A second, lab-only Probe (local/probe-internal.yaml) checks a Service inside the cluster.
source "$(dirname "$0")/../00-lab/lib.sh"
require_hub
EX=example-1-blackbox-exporter

say "Commit probe.yaml and probe-alert.yaml, let Argo CD deploy them"
publish "$EX"
argo_application ch11-example-1 "$EX" "$KPS_NS" "{probe.yaml,probe-alert.yaml}"
wait_argo_app ch11-example-1
pause "Probe and PrometheusRule are in the cluster"

say "Prometheus loaded the rule group blackbox-probes"
retry 180 "rule group blackbox-probes loaded" rule_loaded blackbox-probes
# Prometheus 3 reports "unknown" until a rule was evaluated once.
retry 120 "rules evaluated" bash -c "[[ \$(curl -fsS '$PROM_URL/api/v1/rules?type=alert' | jq -r '[.data.groups[].rules[] | select(.name==\"EndpointSlow\") | .state][0]') != unknown ]]"
for a in EndpointDown EndpointSlow EndpointCertExpiringSoon; do info "$a: $(alert_state "$a")"; done

say "The Probe produces probe_* metrics with job=\"blackbox-http\" and instance=<target>"
OK_T=https://example.com
BAD_T=https://broken.example.invalid
retry 240 "probe_success{job=\"blackbox-http\"} has both targets" bash -c "[[ \$(curl -fsS --get '$PROM_URL/api/v1/query' --data-urlencode 'query=count(probe_success{job=\"blackbox-http\"})' | jq -r '.data.result[0].value[1] // 0') == 2 ]]"
prom_query 'probe_success{job="blackbox-http"}' | jq -r '.[] | "    probe_success{instance=\"\(.metric.instance)\"} = \(.value[1])"'

OK_SEL="job=\"blackbox-http\",instance=\"$OK_T\""
info "Working target $OK_T:"
dur=$(prom_value "probe_duration_seconds{$OK_SEL}")
info "  probe_duration_seconds = $dur"
days=$(prom_value "(probe_ssl_earliest_cert_expiry{$OK_SEL} - time()) / 86400")
[[ -n "$days" ]] && info "  TLS certificate expires in ${days%%.*} days"
ok_val=$(prom_value "probe_success{$OK_SEL}")
if [[ "$ok_val" == "1" ]]; then
  ok "probe_success{instance=\"$OK_T\"} = 1: no EndpointDown for this target"
else
  info "probe_success{instance=\"$OK_T\"} = 0: no internet access from the cluster, or the site is down."
fi

info "Broken target $BAD_T (fails by design):"
retry 120 "probe_success{instance=\"$BAD_T\"} == 0" prom_has "probe_success{job=\"blackbox-http\",instance=\"$BAD_T\"} == 0"
ok "probe_success{instance=\"$BAD_T\"} = 0: the name does not resolve"
retry 180 "EndpointDown pending or firing for $BAD_T" bash -c "curl -fsS '$PROM_URL/api/v1/alerts' | jq -e --arg i '$BAD_T' '[.data.alerts[] | select(.labels.alertname==\"EndpointDown\" and .labels.instance==\$i)] | length > 0' >/dev/null"
ok "EndpointDown is $(alert_state EndpointDown) for $BAD_T; it fires after 5 minutes. That is the alert working as intended."
info "Probe details: kubectl --context $HUB -n $KPS_NS port-forward svc/kube-prometheus-stack-prometheus-blackbox-exporter 18690:9115"
info "  then http://127.0.0.1:18690/probe?target=$BAD_T&module=http_2xx&debug=true"

say "Lab check without internet: probe a Service inside the cluster (local/probe-internal.yaml)"
k apply -f "$CH11_DIR/$EX/local/probe-internal.yaml" >/dev/null
retry 240 "probe_success{job=\"blackbox-http-internal\"} == 1" prom_has 'probe_success{job="blackbox-http-internal"} == 1'
ok "probe_success{job=\"blackbox-http-internal\"} = 1: Probe -> Blackbox Exporter -> Prometheus works"
info "Look at it: $PROM_URL/alerts and $PROM_URL/query?g0.expr=probe_success"
