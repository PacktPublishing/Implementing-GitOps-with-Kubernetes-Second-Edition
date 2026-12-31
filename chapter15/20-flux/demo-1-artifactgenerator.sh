#!/usr/bin/env bash
# Demo 1 (dev): the ArtifactGenerator composes a new artifact from two sources.
# Change a value in Git; Flux builds a new artifact revision and upgrades the
# Helm release. The chart itself is never copied into Git.
source "$(dirname "$0")/../00-lab/lib.sh"
MSG=${1:-"dev: values changed at $(date +%H:%M:%S)"}

say "Before"
kubectl --context "$DEV" -n flux-system get artifactgenerator,externalartifact
helm --kube-context "$DEV" history podinfo -n podinfo-flux --max 3

before=$(helm --kube-context "$DEV" status podinfo -n podinfo-flux -o json | jq .version)
say "Commit: values-dev.yaml ui.message = '$MSG'"
git_change flux-demo "podinfo dev: $MSG" setyaml values/podinfo/values-dev.yaml ".ui.message = \"$MSG\""
flux --context "$DEV" reconcile source git flux-system >/dev/null 2>&1 || true

say "Flux reacts: Git revision -> new ExternalArtifact -> Helm upgrade"
for _ in $(seq 1 60); do
  cur=$(kubectl --context "$DEV" -n podinfo-flux get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="PODINFO_UI_MESSAGE")].value}')
  [[ "$cur" == "$MSG" ]] && break; sleep 3
done
for _ in $(seq 1 60); do   # wait until helm-controller has finished the upgrade
  st=$(helm --kube-context "$DEV" status podinfo -n podinfo-flux -o json)
  [[ $(jq .version <<<"$st") -gt $before && $(jq -r .info.status <<<"$st") == deployed ]] && break; sleep 2
done
kubectl --context "$DEV" -n flux-system get externalartifact podinfo-composite \
  -o custom-columns=ARTIFACT:.metadata.name,REVISION:.status.artifact.revision,CHART:.status.artifact.metadata.org\\.opencontainers\\.image\\.revision
helm --kube-context "$DEV" history podinfo -n podinfo-flux --max 3
info "deployed message: $cur"
