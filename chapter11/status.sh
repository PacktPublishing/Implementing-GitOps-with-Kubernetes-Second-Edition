#!/usr/bin/env bash
# Shows which parts of the chapter 11 lab are set up, so a person or an agent knows where to resume.
#   ./status.sh          table
#   ./status.sh --json   one JSON object per part
# Changes nothing.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
export KUBECONFIG="$PWD/.work/kubeconfig"
k() { kubectl --context kind-ch11 "$@" 2>/dev/null; }
PROM=http://127.0.0.1:18603
pv() { curl -fsS -m 5 --get "$PROM/api/v1/query" --data-urlencode "query=$1" 2>/dev/null | jq -r '.data.result[0].value[1] // empty' 2>/dev/null; }
app() { k -n argocd get application "$1" -o jsonpath='{.status.sync.status}/{.status.health.status}'; }
next=""

row() { # <part> <state done|todo> <detail> <next command>
  if (( JSON )); then
    printf '{"part":"%s","state":"%s","detail":"%s","next":"%s"}\n' "$1" "$2" "$3" "$4"
  else
    printf '%-44s %-5s %s\n' "$1" "$2" "$3"
  fi
  [[ "$2" == "done" || -n "$next" ]] || next="$4"
}

(( JSON )) || printf '%-44s %-5s %s\n' PART STATE DETAIL

hub=$(kind get clusters 2>/dev/null | grep -cx ch11); gitea=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -cx ch11-gitea)
argo=$(k -n argocd get deploy argocd-server -o jsonpath='{.status.readyReplicas}')
if [[ $hub == 1 && $gitea == 1 && ${argo:-0} -ge 1 ]]; then row 00-lab done "cluster ch11, ch11-gitea, Argo CD, kube-prometheus-stack" "00-lab/up.sh"
else row 00-lab todo "cluster $hub/1, gitea $gitea/1, argocd ready ${argo:-0}" "00-lab/up.sh"; fi

a=$(app ch11-example-1)
p=$(curl -fsS -m 5 --get "$PROM/api/v1/query" --data-urlencode 'query=probe_success{job="blackbox-http"}' 2>/dev/null |
  jq -r '[.data.result[] | "\(.metric.instance | sub("^https?://"; ""))=\(.value[1])"] | join(" ") | select(. != "")' 2>/dev/null)
if [[ $a == Synced/Healthy ]]; then row example-1-blackbox-exporter done "app $a, probe_success ${p:-none}" "example-1-blackbox-exporter/run.sh"
else row example-1-blackbox-exporter todo "app ${a:-missing}" "example-1-blackbox-exporter/run.sh"; fi

fe=$(k -n shop get deploy frontend -o jsonpath='{.spec.replicas}'); r=$(pv 'slo:sli_error:ratio_rate5m{service="shop"}')
if [[ -n $fe && -n $r ]]; then row example-2-demo-shop done "frontend replicas=$fe, error ratio 5m=${r:0:6}" "example-2-demo-shop/run.sh break"
else row example-2-demo-shop todo "shop $([[ -n $fe ]] && echo installed || echo "not installed"), SLI ${r:-none}" "example-2-demo-shop/run.sh"; fi

a=$(app ch11-gate-prod)
if [[ $a == Synced/Healthy ]]; then row example-2-demo-shop/promotion-gate done "app ch11-gate-prod $a" "example-2-demo-shop/promotion-gate/run.sh"
else row example-2-demo-shop/promotion-gate todo "app ${a:-missing}" "example-2-demo-shop/promotion-gate/run.sh"; fi

a=$(app ch11-dora-demo)
if [[ $a == Synced/Healthy ]]; then row example-3-dora-metrics done "app ch11-dora-demo $a" "example-3-dora-metrics/run.sh"
else row example-3-dora-metrics todo "app ${a:-missing}" "example-3-dora-metrics/run.sh"; fi

a=$(app ch11-example-4)
if [[ $a == Synced/Healthy ]]; then row example-4-export-grafana-dashboard done "app $a" "example-4-export-grafana-dashboard/run.sh"
else row example-4-export-grafana-dashboard todo "app ${a:-missing}" "example-4-export-grafana-dashboard/run.sh"; fi

init=$(k -n otel-demo get pod -l app=hello -o jsonpath='{.items[0].spec.initContainers[*].name}')
if [[ $init == *auto-instrumentation* ]]; then row example-5-add-otel-to-gitops-workflow done "hello is auto-instrumented; Tempo and Collector installed" "example-5-add-otel-to-gitops-workflow/run.sh"
else row example-5-add-otel-to-gitops-workflow todo "otel-demo app not instrumented yet" "example-5-add-otel-to-gitops-workflow/run.sh"; fi
a=$(app ch11-example-5-collector-cr)
if [[ $a == Synced/Healthy ]]; then row "example-5-... collector-cr" done "app $a" "example-5-add-otel-to-gitops-workflow/run.sh collector-cr"
else row "example-5-... collector-cr" todo "app ${a:-missing} (after example 5)" "example-5-add-otel-to-gitops-workflow/run.sh collector-cr"; fi

h=$(app shop-observability-hub); s=$(app shop-observability-spoke-1)
if [[ $h == Synced/Healthy && $s == Synced/Healthy ]]; then row example-6-grafana-dashboard-hub-and-spoke-1 done "hub $h, spoke-1 $s" "example-6-grafana-dashboard-hub-and-spoke-1/run.sh"
else row example-6-grafana-dashboard-hub-and-spoke-1 todo "hub ${h:-missing}, spoke-1 ${s:-missing} (creates cluster ch11-spoke)" "example-6-grafana-dashboard-hub-and-spoke-1/run.sh"; fi

a=$(app ch11-example-7)
if [[ $a == Synced/Healthy ]]; then row example-7-alerts done "app $a" "example-7-alerts/run.sh"
else row example-7-alerts todo "app ${a:-missing}" "example-7-alerts/run.sh"; fi

(( JSON )) || { echo; echo "next: ${next:-everything is set up; run any example again, or 00-lab/down.sh to clean up (ask first)}"; }
exit 0
