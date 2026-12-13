#!/usr/bin/env bash
# Platform team: GPU capacity (simulated), Kueue, and per-team GPU quotas - all through Git.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

add_catalog "$HERE/catalog" ch14-gpu
set_service gpu-simulator enabled '{"gpusPerNode": 1, "sharingMode": "exclusive"}'
set_service kueue enabled
commit_and_push "platform: kueue and simulated GPUs (exclusive mode)"
# values-*.yaml files are picked up by the generated ApplicationSet - this is where platform config lives.
copy_into_repo "$HERE/platform-configs/values-quotas.yaml" "platform-configs/$CH14_HUB/helm/kueue/values-quotas.yaml"
commit_and_push "platform: GPU quotas for teams legal and research" --no-generate
refresh_apps
wait_app "${CH14_HUB}-gpu-simulator"
wait_app "${CH14_HUB}-kueue" 900
echo; kubectl get nodes -o custom-columns='NODE:.metadata.name,GPUS:.status.capacity.nvidia\.com/gpu,CLASS:.metadata.labels.gpu-class,SHARING:.metadata.labels.nvidia\.com/gpu\.sharing-strategy'
echo; kubectl get resourceflavors,clusterqueues
