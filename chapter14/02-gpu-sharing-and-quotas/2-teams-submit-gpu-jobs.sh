#!/usr/bin/env bash
# Application teams: a LocalQueue each, and research submits three one-GPU jobs.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

copy_into_repo "$HERE/teams/legal" teams/legal
copy_into_repo "$HERE/teams/research" teams/research
commit_and_push "teams legal and research: GPU queues and batch jobs" --no-generate
refresh_apps
for _ in $(seq 1 30); do kubectl get application team-research -n argocd >/dev/null 2>&1 && break; sleep 5; done
wait_synced team-legal
wait_synced team-research
sleep 20
echo; echo "Kueue view - quota decides admission:"
kubectl get workloads -n research -o custom-columns='WORKLOAD:.metadata.name,QUEUE:.spec.queueName,ADMITTED:.status.conditions[?(@.type=="Admitted")].status,REASON:.status.conditions[?(@.type=="QuotaReserved")].reason'
echo; echo "Scheduler view - capacity decides placement:"
kubectl get pods -n research -o custom-columns='POD:.metadata.name,PHASE:.status.phase,REASON:.status.conditions[?(@.type=="PodScheduled")].reason'
echo; kubectl get clusterqueue team-research -o jsonpath='{range .status.flavorsUsage[0].resources[?(@.name=="nvidia.com/gpu")]}GPU usage team-research: total={.total} borrowed={.borrowed}{"\n"}{end}'
