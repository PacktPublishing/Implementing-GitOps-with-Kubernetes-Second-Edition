#!/usr/bin/env bash
# Shows which model each stage declares in Git, its health, and the result of the last
# evaluation gate (the PostSync hook of the stage's last sync).
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
printf '%-8s %-14s %-10s %-10s %s\n' STAGE MODEL DIGEST HEALTH "LAST EVALUATION"
for st in dev staging prod; do
  env="$CH14_PLATFORM_REPO/teams/ml-$st/model.env"
  [[ -f "$env" ]] || continue
  model=$(grep ^MODEL= "$env" | cut -d= -f2); digest=$(grep ^MODEL_DIGEST= "$env" | cut -d= -f2)
  health=$(kubectl get application "team-ml-$st" -n argocd -o jsonpath='{.status.health.status}' 2>/dev/null)
  printf '%-8s %-14s %-10s %-10s %s\n' "$st" "$model" "${digest:0:8}" "${health:-?}" "$(eval_result "$st")"
done
