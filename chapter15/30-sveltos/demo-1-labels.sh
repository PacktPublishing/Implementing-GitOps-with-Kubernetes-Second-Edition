#!/usr/bin/env bash
# Demo 1: label-driven fleet matching. The profile selects env=prod. Change a
# label on the hub and the cluster gets, or loses, the baseline. Nothing per
# cluster is written anywhere.
source "$(dirname "$0")/../00-lab/lib.sh"
show() {
  for c in "$DEV" "$PROD"; do
    printf '    %-10s platform-baseline: %s\n' "$c" \
      "$(kubectl --context "$c" get ns platform-baseline -o jsonpath='{.metadata.labels.baseline\.example\.io/profile}' 2>/dev/null || echo '-')"
  done
}
waitns() { # ctx present|absent
  for _ in $(seq 1 40); do
    if kubectl --context "$1" get ns platform-baseline >/dev/null 2>&1; then [[ $2 == present ]] && return; else [[ $2 == absent ]] && return; fi
    sleep 3
  done
}

say "Apply 05-clusterprofile.yaml (prod-baseline selects env=prod)"
kubectl --context "$HUB" apply -f "$CH15_DIR/05-clusterprofile.yaml" >/dev/null
waitns "$PROD" present; show

say "Label dev as env=prod: dev gets the baseline"
kubectl --context "$HUB" -n fleet label sveltoscluster dev env=prod --overwrite >/dev/null
waitns "$DEV" present; show
kubectl --context "$HUB" get clustersummaries -A -o custom-columns=CLUSTER:.spec.clusterName,PROFILE:.metadata.ownerReferences[0].name 2>/dev/null | sed 's/^/    /'

say "Label dev back to env=dev: Sveltos withdraws the baseline"
kubectl --context "$HUB" -n fleet label sveltoscluster dev env=dev --overwrite >/dev/null
waitns "$DEV" absent; show
