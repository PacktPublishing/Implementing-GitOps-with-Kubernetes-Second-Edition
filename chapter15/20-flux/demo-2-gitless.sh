#!/usr/bin/env bash
# Demo 2 (prod): Gitless GitOps. A change goes through Git on the CI side, CI
# pushes an OCI artifact, and prod pulls it from the registry by digest.
# prod has no GitRepository and no Git credential.
source "$(dirname "$0")/../00-lab/lib.sh"
REL=${1:-$(date +%H%M)}

say "prod has no Git source at all"
kubectl --context "$PROD" get gitrepositories.source.toolkit.fluxcd.io -A 2>&1 | sed 's/^/    /'
kubectl --context "$PROD" -n flux-system get ocirepository

say "Commit in Git (CI side): prod release $REL"
change() {
  yq -i "(select(.kind == \"HelmRelease\") | .spec.values.ui.message) = \"prod: Gitless, desired state pulled from the registry, release $REL\"" clusters/prod/podinfo.yaml
}
git_change flux-demo "prod: release $REL" change

say "CI publishes the artifact"
"$(dirname "$0")/ci-publish.sh"
flux --context "$PROD" reconcile source oci flux-system >/dev/null 2>&1 || true

say "prod pulls it"
sleep 3
for _ in $(seq 1 60); do
  cur=$(kubectl --context "$PROD" -n podinfo-flux get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="PODINFO_UI_MESSAGE")].value}')
  [[ "$cur" == *"release $REL" ]] && break; sleep 3
done
kubectl --context "$PROD" -n flux-system get ocirepository flux-system \
  -o custom-columns=SOURCE:.spec.url,DIGEST:.status.artifact.digest,ORIGIN:.status.artifact.metadata.org\\.opencontainers\\.image\\.revision
info "deployed message: $cur"
info "The artifact carries the Git revision it was built from (origin), so an audit can trace it back."
