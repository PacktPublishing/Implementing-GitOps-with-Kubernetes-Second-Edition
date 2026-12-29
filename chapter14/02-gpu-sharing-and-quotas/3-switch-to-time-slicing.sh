#!/usr/bin/env bash
# Platform team: one line in config.yaml switches the sharing mode. One physical GPU
# is now advertised four times, and the pod that waited for capacity gets scheduled.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub

set_service gpu-simulator enabled '{"gpusPerNode": 1, "sharingMode": "time-slicing", "replicas": 4}'
commit_and_push "platform: time-slicing on the GPU nodes (4 replicas)"
refresh_apps
for _ in $(seq 1 30); do
  [[ "$(kubectl get nodes -o jsonpath='{.items[0].status.capacity.nvidia\.com/gpu}')" == "4" ]] && break; sleep 10; refresh_apps
done
kubectl get nodes -o custom-columns='NODE:.metadata.name,GPUS:.status.capacity.nvidia\.com/gpu,SHARING:.metadata.labels.nvidia\.com/gpu\.sharing-strategy'
sleep 15
echo; kubectl get pods -n research -o custom-columns='POD:.metadata.name,PHASE:.status.phase,NODE:.spec.nodeName'
echo; kubectl get workloads -n research -o custom-columns='WORKLOAD:.metadata.name,ADMITTED:.status.conditions[?(@.type=="Admitted")].status'
warn "Time-slicing gives no memory or fault isolation. The quota still caps research at 2 GPUs (1 own + 1 borrowed)."
