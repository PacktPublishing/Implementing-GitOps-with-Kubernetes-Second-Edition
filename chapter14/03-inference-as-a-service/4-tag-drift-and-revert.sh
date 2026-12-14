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
# Argo CD retries a failed automated sync (default: 5 times, with backoff), and every retry
# re-runs the failing evaluation against the *broken* commit. While that operation runs,
# Argo CD does not pick up the revert. Stop it, so the next automated sync uses the new commit.
head=$(git -C "$CH14_PLATFORM_REPO" rev-parse HEAD)
for _ in $(seq 1 12); do
  op_rev=$(kubectl get application team-ml-prod -n argocd -o jsonpath='{.status.operationState.operation.sync.revision}')
  [[ "$op_rev" == "$head" ]] && break
  terminate_op team-ml-prod
  sleep 10; refresh_apps
done
wait_app team-ml-prod 600
"$HERE/status.sh"
