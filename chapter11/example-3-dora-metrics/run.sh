#!/usr/bin/env bash
# Example 3: DORA metrics from Argo CD. Each action on the test app produces one signal:
#   commit -> sync (deployment frequency), commit time vs. sync time (lead time),
#   broken image -> Degraded (change failure), git revert -> Healthy (failed deployment recovery time).
# Argo CD Notifications posts a record for every deployment and every degradation to a small webhook
# receiver (dora-collector), the glue the chapter describes. The script reads the records back.
source "$(dirname "$0")/../00-lab/lib.sh"
require_hub
EX=example-3-dora-metrics
HERE="$CH11_DIR/$EX"
APP=ch11-dora-demo
FILE="$GITOPS_CLONE/$EX/app/deployment.yaml"

app_field() { k -n argocd get application "$APP" -o jsonpath="$1"; }
health_is() { [[ "$(app_field '{.status.health.status}')" == "$1" ]]; }
# synced_to <revision>: a sync operation for exactly this revision finished successfully.
synced_to() { [[ "$(app_field '{.status.operationState.syncResult.revision}')" == "$1" && "$(app_field '{.status.operationState.phase}')" == "Succeeded" ]]; }
at_head() { [[ "$(app_field '{.status.sync.revision}')" == "$(head_rev)" ]] && health_is Healthy; }
head_rev() { git -C "$GITOPS_CLONE" rev-parse HEAD; }
syncs() { prom_value "sum(argocd_app_sync_total{name=\"$APP\"})"; }
iso_to_epoch() { jq -rn --arg t "$1" '$t | fromdateiso8601'; }
# records: every record the dora-collector received, read through the API server's service proxy.
records() { k get --raw "/api/v1/namespaces/dora-collector/services/dora-collector:8080/proxy/"; }
# has_record <revision> <health>: the collector received a record for this revision with this health.
has_record() { records | jq -e --arg a "$APP" --arg r "$1" --arg h "$2" 'any(.[]; .app == $a and .revision == $r and .health == $h)' >/dev/null; }
record_field() { records | jq -r --arg a "$APP" --arg r "$1" --arg h "$2" --arg f "$3" '[.[] | select(.app == $a and .revision == $r and .health == $h)][0][$f]'; }

say "Deploy the test app and the DORA webhook receiver through Argo CD"
publish "$EX"
argo_application ch11-dora-collector "$EX/dora-collector" dora-collector
wait_argo_app ch11-dora-collector
argo_application "$APP" "$EX/app" dora-demo
wait_argo_app "$APP"
retry 300 "$APP at the pushed revision and Healthy" at_head
retry 180 "argocd_app_sync_total for $APP in Prometheus" prom_has "argocd_app_sync_total{name=\"$APP\"}"
info "argocd_app_sync_total (sum) = $(syncs)"

say "Argo CD Notifications: webhook dora-collector, template app-deployed, trigger on-deployed (argocd-notifications/values.yaml)"
helm --kube-context "$HUB" upgrade argocd argo-cd --repo https://argoproj.github.io/argo-helm \
  --version "$ARGOCD_CHART_VERSION" -n argocd --reuse-values -f "$HERE/argocd-notifications/values.yaml" \
  --wait --timeout 10m >/dev/null
k -n argocd annotate application "$APP" --overwrite \
  notifications.argoproj.io/subscribe.on-deployed.dora-collector="" \
  notifications.argoproj.io/subscribe.on-health-degraded.dora-collector="" >/dev/null
ok "argocd-notifications-cm updated; $APP subscribes to on-deployed and on-health-degraded"

say "1. Deployment frequency and lead time: a normal change"
# A new value on every run, so every run changes the pod template (a re-run must not reuse old ReplicaSets).
version="v2-$(date +%H%M%S)"
yq -i ".spec.template.spec.containers[0].env[0].value = \"$version\"" "$FILE"
commit_push "dora-demo: $version"
rev=$(head_rev); committed=$(git -C "$GITOPS_CLONE" log -1 --format=%ct)
retry 300 "Argo CD synced $rev" synced_to "$rev"
synced=$(iso_to_epoch "$(app_field '{.status.operationState.finishedAt}')")
ok "lead time for changes: $(( synced - committed ))s from commit to finished sync"
retry 120 "dora-collector received app-deployed for $rev" has_record "$rev" Healthy
ok "record from Argo CD Notifications: $(records | jq -c --arg r "$rev" '[.[] | select(.revision == $r)][0] | del(.receivedAt)')"

say "2. Change failure: commit a broken image"
yq -i '.spec.template.spec.containers[0].image = "traefik/whoami:v0.0.0-does-not-exist"' "$FILE"
commit_push "dora-demo: broken image"
broken=$(head_rev)
retry 300 "Argo CD synced $broken" synced_to "$broken"
retry 300 "$APP Degraded" health_is Degraded
degraded_at=$(date +%s)
ok "health after the sync: Degraded (this deployment counts as a failed change)"
retry 120 "dora-collector received app-degraded for $broken" has_record "$broken" Degraded
ok "record: health Degraded for revision $(echo "$broken" | cut -c1-7)"
retry 120 "Prometheus sees health_status=Degraded" prom_has "argocd_app_info{name=\"$APP\", health_status=\"Degraded\"}"
ok "Prometheus: argocd_app_info{name=\"$APP\", health_status=\"Degraded\"} = 1 (example 7 alerts on this)"

say "3. Failed deployment recovery time: git revert"
git -C "$GITOPS_CLONE" revert --no-edit HEAD >/dev/null
git -C "$GITOPS_CLONE" push -q origin HEAD:main
rev=$(head_rev); info "Git: pushed revert ($(git -C "$GITOPS_CLONE" rev-parse --short HEAD))"
retry 300 "$APP Healthy again" health_is Healthy
ok "time to restore: $(( $(date +%s) - degraded_at ))s from Degraded to Healthy (measured by the script)"
retry 120 "dora-collector received app-deployed for the revert" has_record "$rev" Healthy
from=$(iso_to_epoch "$(record_field "$broken" Degraded receivedAt)"); to=$(iso_to_epoch "$(record_field "$rev" Healthy receivedAt)")
ok "time to restore from the records: $(( to - from ))s (Degraded record -> next Healthy deployment record)"

say "Signals in Prometheus (scraped every 30 s, so give it a moment)"
sleep 45
info "argocd_app_sync_total (sum) = $(syncs); Application history entries = $(app_field '{.status.history[*].revision}' | wc -w | tr -d ' ')"
prom_query "sum by (phase) (argocd_app_sync_total{name=\"$APP\"})" | jq -r '.[] | "    phase=\(.metric.phase) count=\(.value[1])"'
freq_query="sum by (name) (increase(argocd_app_sync_total{name=\"$APP\", phase=\"Succeeded\"}[7d]))"
freq=$(prom_value "$freq_query")
info "deployment frequency (the chapter's query, 7d): ${freq:0:5} (compare with the history entries above)"
say "All records the dora-collector received"
records | jq -r '.[] | "    \(.receivedAt)  \(.app)  \(.revision[0:7])  \(.health)"'
info "History in Argo CD: http://127.0.0.1:$ARGOCD_PORT/applications/argocd/$APP?view=tree&resource=&tab=history"
