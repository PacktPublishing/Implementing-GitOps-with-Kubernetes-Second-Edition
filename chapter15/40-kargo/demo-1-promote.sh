#!/usr/bin/env bash
# Demo 1: Freight moves through dev and prod, with gates in front of prod.
# Usage: demo-1-promote.sh           newest Freight: dev automatically, then a pull request for prod
#        demo-1-promote.sh 6.9.4     a new image appears; the same way again
#        demo-1-promote.sh approve   merge the open pull request: prod gets the version
#        demo-1-promote.sh reject    close the open pull request: the promotion fails, prod stays
# Approving and rejecting also work in the Gitea UI (Merge / Close), which is the point.
source "$(dirname "$0")/../00-lab/lib.sh"
need kargo
API="$GITEA_LOCAL/api/v1/repos/$GITEA_USER/kargo-demo"
gitea() { curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' "$@"; }
image() { kubectl --context "$1" -n podinfo-kargo get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || echo -; }
wait_image() { for _ in $(seq 1 80); do [[ $(image "$1") == *":$2" ]] && return 0; sleep 3; done; return 1; }
show() { printf '    %-10s %s\n    %-10s %s\n' "$DEV" "$(image "$DEV")" "$PROD" "$(image "$PROD")"; }
open_pr() { gitea "$API/pulls?state=open&base=stage/prod" | jq -r 'sort_by(.number) | last // empty | "\(.number) \(.title)"'; }
last_prod_promotion() {
  kubectl --context "$HUB" -n kargo-demo get promotions -o json |
    jq -r '[.items[] | select(.spec.stage == "prod")] | sort_by(.metadata.creationTimestamp) | last // empty |
      "\(.metadata.name) \(.status.phase // "Pending") \(.status.message // "" | .[0:120])"'
}
kargo login http://127.0.0.1:8081 --admin --password admin --insecure-skip-tls-verify >/dev/null

case "${1:-}" in
  approve)
    read -r pr title <<<"$(open_pr)"
    [[ -n ${pr:-} ]] || { echo "no open pull request against stage/prod"; exit 1; }
    tag=${title##* podinfo }; tag=${tag%% *}
    say "Approve: merge pull request #$pr ($title)"
    gitea -X POST "$API/pulls/$pr/merge" -d '{"Do":"merge","merge_message_field":"Approved: '"$title"'"}' >/dev/null
    info "Kargo sees the merge (git-wait-for-pr) and tells Argo CD to sync the merge commit ..."
    wait_image "$PROD" "$tag" || true
    show
    info "promotion: $(last_prod_promotion)"
    exit 0 ;;
  reject)
    read -r pr title <<<"$(open_pr)"
    [[ -n ${pr:-} ]] || { echo "no open pull request against stage/prod"; exit 1; }
    say "Reject: close pull request #$pr ($title) without merging"
    gitea -X PATCH "$API/pulls/$pr" -d '{"state":"closed"}' >/dev/null
    for _ in $(seq 1 30); do [[ $(last_prod_promotion | awk '{print $2}') == Failed ]] && break; sleep 3; done
    info "promotion: $(last_prod_promotion)"
    show
    info "prod keeps its version. Nothing reached the cluster."
    exit 0 ;;
esac

if [[ -n ${1:-} ]]; then
  say "A new image is released: let the Warehouse see podinfo up to $1"
  kubectl --context "$HUB" -n kargo-demo patch warehouse podinfo --type json \
    -p "[{\"op\":\"replace\",\"path\":\"/spec/subscriptions/0/image/constraint\",\"value\":\">=6.9.0 <=$1\"}]" >/dev/null
  kargo refresh warehouse --project kargo-demo podinfo >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do
    kubectl --context "$HUB" -n kargo-demo get freight -o json | jq -e --arg t "$1" '.items[] | select(.images[0].tag == $t)' >/dev/null && break; sleep 3
  done
fi
# the newest Freight the Warehouse has found
read -r freight TAG <<<"$(kubectl --context "$HUB" -n kargo-demo get freight -o json |
  jq -r '.items | sort_by(.images[0].tag | split(".") | map(tonumber)) | last // empty | "\(.metadata.name) \(.images[0].tag)"')"
[[ -n ${freight:-} ]] || { echo "no Freight yet; run ./setup.sh"; exit 1; }

say "Freight podinfo $TAG: dev gets it automatically (auto-promotion, no click)"
wait_image "$DEV" "$TAG" || { echo "dev did not get $TAG; check the Kargo UI"; exit 1; }
show

say "Promote podinfo $TAG to prod right away"
err=$(mktemp)
if kargo promote --project kargo-demo --freight "$freight" --stage prod >/dev/null 2>"$err"; then
  info "accepted (the Freight has been in dev for at least a minute already)"
else
  sed 's/^/    /' "$err"
  info "refused: prod accepts Freight only after it ran in dev for 1 minute (requiredSoakTime)."
  say "Wait for the soak time, then promote again"
  for _ in $(seq 1 30); do
    sleep 10
    kargo promote --project kargo-demo --freight "$freight" --stage prod >/dev/null 2>&1 && break
  done
fi
rm -f "$err"

say "The promotion renders prod, pushes a branch and opens a pull request in Gitea"
for _ in $(seq 1 40); do [[ -n $(open_pr) ]] && break; sleep 3; done
read -r pr title <<<"$(open_pr)"
[[ -n ${pr:-} ]] || { echo "no pull request appeared; promotion: $(last_prod_promotion)"; exit 1; }
info "#$pr $title"
info "$GITEA_LOCAL/$GITEA_USER/kargo-demo/pulls/$pr/files"
info "the rendered change a reviewer sees:"
gitea "$API/pulls/$pr.diff" | grep -E '^[-+] ' | grep -E 'image:|replicas:|value:' | head -8 | sed 's/^/      /'
info "promotion: $(last_prod_promotion)"
show
info "prod waits for a decision. Merge or close the pull request in Gitea, or run:"
info "  $0 approve     or     $0 reject"
