#!/usr/bin/env bash
# Demo 3: ClusterPromotion. One configuration moves through dev and prod.
# prod starts only after dev is fully deployed and an operator approves.
# Usage: demo-3-cluster-promotion.sh [start|approve|upgrade|status]
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
status() {
  kubectl --context "$HUB" get clusterpromotion podinfo-release \
    -o jsonpath='{range .status.stages[*]}    stage {.name}: {.currentStatusDescription}{"\n"}{end}' 2>/dev/null || true
  for c in "$DEV" "$PROD"; do
    printf '    %-10s %s\n' "$c" "$(helm --kube-context "$c" list -n podinfo-promoted -o json 2>/dev/null | jq -r 'if length > 0 then "\(.[0].chart) \(.[0].status)" else "-" end' 2>/dev/null || echo -)"
  done
}
wait_chart() { # ctx chart
  for _ in $(seq 1 60); do
    [[ $(helm --kube-context "$1" list -n podinfo-promoted -o json 2>/dev/null | jq -r '.[0].chart // ""') == "$2" ]] && return; sleep 3
  done
}

wait_stage() { # name: until all clusters of the stage are provisioned
  for _ in $(seq 1 60); do
    [[ $(kubectl --context "$HUB" get clusterpromotion podinfo-release -o jsonpath="{.status.stages[?(@.name==\"$1\")].clusterCounts.provisioning}") == 0 ]] && return; sleep 3
  done
}

case "${1:-start}" in
  start)
    say "Apply the ClusterPromotion: podinfo 6.9.3, stages dev -> prod (manual approval)"
    kubectl --context "$HUB" apply -f "$DIR/manifests/cluster-promotion.yaml" >/dev/null
    wait_chart "$DEV" podinfo-6.9.3; wait_stage dev; status
    info "dev is done; prod waits for approval. Next: $0 approve" ;;
  approve)
    say "Approve the promotion from dev to prod"
    kubectl --context "$HUB" patch clusterpromotion podinfo-release --type json \
      -p '[{"op":"replace","path":"/spec/stages/0/trigger/manual/approved","value":true}]' >/dev/null
    want=$(kubectl --context "$HUB" get clusterpromotion podinfo-release -o jsonpath='{.spec.profileSpec.helmCharts[0].chartVersion}')
    wait_chart "$PROD" "podinfo-$want"; status
    info "approved resets itself after the promotion (automaticReset)." ;;
  upgrade)
    say "New release: podinfo 6.9.4. It starts again in dev only."
    kubectl --context "$HUB" patch clusterpromotion podinfo-release --type json \
      -p '[{"op":"replace","path":"/spec/profileSpec/helmCharts/0/chartVersion","value":"6.9.4"}]' >/dev/null
    wait_chart "$DEV" podinfo-6.9.4; wait_stage dev; status
    info "prod stays on 6.9.3 until you run: $0 approve" ;;
  status) status ;;
esac
