#!/usr/bin/env bash
# Change 3: a security patch for a platform tool. One version line in the catalog,
# one commit, and every cluster with the service enabled gets the patched version.
# In a real setup, Renovate opens this pull request for you.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
NEW="${1:-6.9.3}"
CHART="$CH14_PLATFORM_REPO/catalogs/ch14-engine-contract/platform-components/helm/hello-service/Chart.yaml"

V="$NEW" yq -i '(.dependencies[] | select(.name == "podinfo")).version = strenv(V) | .version = "0.1.1"' "$CHART"
commit_and_push "security: bump podinfo in hello-service to $NEW"
refresh_apps
log "waiting for the new image"
for _ in $(seq 1 60); do
  img=$(kubectl get deploy -n hello-service -o jsonpath='{.items[0].spec.template.spec.containers[0].image}')
  [[ "$img" == *":$NEW" ]] && break; sleep 10; refresh_apps
done
wait_app "${CH14_HUB}-hello-service"
kubectl get deploy -n hello-service -o custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image
