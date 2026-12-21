#!/usr/bin/env bash
# The ML team declares one model endpoint per stage. Each stage is a folder in Git;
# the team-onboarding ApplicationSet from example 01 delivers them.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

copy_into_repo "$HERE/models" models
for st in dev staging prod; do copy_into_repo "$HERE/teams/ml-$st" "teams/ml-$st"; done
commit_and_push "ml team: contract-llm endpoints for dev, staging, prod" --no-generate
refresh_apps
for st in dev staging prod; do
  for _ in $(seq 1 30); do kubectl get application "team-ml-$st" -n argocd >/dev/null 2>&1 && break; sleep 5; done
done
for st in dev staging prod; do wait_app "team-ml-$st" 900; done
"$HERE/status.sh"
