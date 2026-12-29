#!/usr/bin/env bash
# Promotion is a commit that copies the model line from one stage to the next.
# The gate: the source stage must be Healthy, which includes a passed evaluation job.
# Usage: ./3-promote.sh dev staging   |   ./3-promote.sh staging prod
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"
FROM="${1:-dev}"; TO="${2:-staging}"

if dry_run; then
  warn "dry run: no cluster, so the gate (ml-$FROM Healthy, evaluation passed) is not checked"
else
  health=$(kubectl get application "team-ml-$FROM" -n argocd -o jsonpath='{.status.health.status}')
  result=$(eval_result "$FROM")
  [[ "$health" == "Healthy" && "$result" == PASS* ]] || die "gate closed: ml-$FROM is $health, evaluation: $result"
  ok "gate open: ml-$FROM is Healthy and its evaluation passed"
fi

src="$CH14_PLATFORM_REPO/teams/ml-$FROM/model.env" dst="$CH14_PLATFORM_REPO/teams/ml-$TO/model.env"
for k in MODEL MODEL_DIGEST; do
  v=$(grep "^$k=" "$src" | cut -d= -f2)
  sed -i.bak "s|^$k=.*|$k=$v|" "$dst" && rm -f "$dst.bak"
done
commit_and_push "promote contract-llm: $FROM -> $TO ($(grep ^MODEL= "$dst" | cut -d= -f2))" --no-generate
refresh_apps
sleep 20
wait_app "team-ml-$TO" 900
"$HERE/status.sh"
