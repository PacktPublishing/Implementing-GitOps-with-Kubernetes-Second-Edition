#!/usr/bin/env bash
# Teams declare agents as files: an AI SRE agent (internal), a contract review agent
# (confidential), and a campaign writer (public). A broken checkout service gives the SRE
# agent something to do. The new teams sre and marketing also need a WorkerPool: one
# platform commit adds them to agent-pools.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

copy_into_repo "$HERE/teams/sre" teams/sre
copy_into_repo "$HERE/teams/marketing" teams/marketing
cp "$HERE/teams/legal/contract-review-agent.yaml" "$CH14_PLATFORM_REPO/teams/legal/"
cp "$HERE/teams/payments/checkout-broken.yaml" "$CH14_PLATFORM_REPO/teams/payments/"
commit_and_push "teams: ai-sre, contract-review, and campaign-writer agents, broken checkout service" --no-generate
refresh_apps
for _ in $(seq 1 30); do kubectl get namespace sre marketing >/dev/null 2>&1 && break; sleep 5; done

set_service agent-pools enabled '{"teams": ["legal", "docs", "sre", "marketing"], "replicas": 1}'
commit_and_push "platform: worker pools for teams sre and marketing"
refresh_apps
wait_app "${CH14_HUB}-agent-pools" 600
wait_synced team-sre 600
wait_synced team-legal 300
wait_synced team-marketing 300
log "waiting for the agents to compile and their first actor revision to be ready"
kubectl wait --for=condition=Ready agent/ai-sre -n sre --timeout=900s || true
kubectl wait --for=condition=Ready agent/contract-review -n legal --timeout=600s || true
kubectl wait --for=condition=Ready agent/campaign-writer -n marketing --timeout=600s || true
echo; kubectl get agents -A
echo; kubectl get workerpools -A
echo; kubectl get pods -n sre
