#!/usr/bin/env bash
# Two teams, two data classes. legal is confidential, docs is public.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

# legal already exists from example 02; add the client next to its GPU queue.
cp "$HERE/teams/legal/llm-client.yaml" "$CH14_PLATFORM_REPO/teams/legal/llm-client.yaml"
cp "$CH14_ROOT/02-gpu-sharing-and-quotas/teams/legal/team.yaml" "$CH14_PLATFORM_REPO/teams/legal/team.yaml"
copy_into_repo "$HERE/teams/docs" teams/docs
commit_and_push "teams legal (confidential) and docs (public): llm clients" --no-generate
refresh_apps
for _ in $(seq 1 30); do kubectl get application team-docs -n argocd >/dev/null 2>&1 && break; sleep 5; done
wait_app team-legal 300
wait_app team-docs 300
kubectl get ns legal docs -L data-class
kubectl get networkpolicy -A
"$HERE/3-test-routing.sh"
