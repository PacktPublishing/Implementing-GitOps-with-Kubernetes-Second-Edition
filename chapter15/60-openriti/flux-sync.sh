# Sourced by setup.sh and demo-3: wait until Flux has applied the current Git commit
# and the greeter's development binding points to its newest release.
# shellcheck shell=bash
synced() { # synced <context>
  local ctx=$1 head ks i
  head=$(curl -fsS "$GITEA_LOCAL/api/v1/repos/$GITEA_USER/openriti-platform/branches/main" | jq -r .commit.id)
  kubectl --context "$ctx" -n flux-system annotate --overwrite gitrepository/openriti-platform \
    reconcile.fluxcd.io/requestedAt="$(date +%s)" >/dev/null
  for ks in platform-shared namespaces platform projects; do
    for i in $(seq 1 60); do
      [[ $(kubectl --context "$ctx" -n flux-system get kustomization "$ks" -o jsonpath='{.status.lastAppliedRevision}') == *"$head" ]] && break
      (( i % 10 == 0 )) && kubectl --context "$ctx" -n flux-system annotate --overwrite kustomization/"$ks" \
        reconcile.fluxcd.io/requestedAt="$(date +%s)" >/dev/null
      sleep 2
    done
  done
  # the controllers cut a release that contains the Workload from Git, and move the development binding to it
  local rel bind want have
  want=$(kubectl --context "$ctx" -n default get workload greeter-workload -o json 2>/dev/null | jq -cS .spec.container)
  for i in $(seq 1 90); do
    rel=$(kubectl --context "$ctx" -n default get component greeter -o jsonpath='{.status.latestRelease.name}' 2>/dev/null)
    have=$(kubectl --context "$ctx" -n default get componentrelease "$rel" -o json 2>/dev/null | jq -cS .spec.workload.container)
    bind=$(kubectl --context "$ctx" -n default get releasebinding greeter-development -o jsonpath='{.spec.releaseName}' 2>/dev/null)
    [[ -n $rel && $have == "$want" && $rel == "$bind" ]] && break
    sleep 2
  done
}
