#!/usr/bin/env bash
# Simulates a bad change in production: the commit declares a digest that the served model
# does not have (what happens when someone re-tags a model upstream). The evaluation gate
# fails, the application turns Degraded, and the fix is a plain `git revert`.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

env="$CH14_PLATFORM_REPO/teams/ml-prod/model.env"
sed -i.bak "s|^MODEL_DIGEST=.*|MODEL_DIGEST=0000000000000000000000000000000000000000000000000000000000000000|" "$env" && rm -f "$env.bak"
commit_and_push "ml-prod: bump model digest (broken on purpose)" --no-generate
refresh_apps
log "waiting for the evaluation to fail"
for _ in $(seq 1 60); do
  [[ "$(eval_result prod)" == FAIL* ]] && break
  sleep 10
done
kubectl logs -n ml-prod job/evaluate --tail=5 || true
"$HERE/status.sh"

log "rollback: git revert"
( cd "$CH14_PLATFORM_REPO"
  git -c user.name="ch14 reader" -c user.email="reader@example.local" revert --no-edit HEAD >/dev/null
  git push -q "$CH14_REPO_URL_PUSH" HEAD:main 2>&1 | { grep -v '^remote:' || true; } )
refresh_apps
sleep 20
wait_app team-ml-prod 600
"$HERE/status.sh"
