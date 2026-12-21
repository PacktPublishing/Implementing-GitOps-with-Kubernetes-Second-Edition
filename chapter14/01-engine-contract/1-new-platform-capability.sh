#!/usr/bin/env bash
# Change 1: the platform team adds capabilities. A catalog entry plus `status: enabled`
# in config.yaml is all it takes; kubara renders the values, Argo CD rolls them out.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

add_catalog "$HERE/catalog" ch14-engine-contract
set_service team-onboarding enabled
set_service hello-service enabled
commit_and_push "platform: add team onboarding and hello-service from the ch14 catalog"
refresh_apps
wait_app "${CH14_HUB}-team-onboarding"
wait_app "${CH14_HUB}-hello-service"
kubectl get deploy -n hello-service -o custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image
