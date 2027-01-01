#!/usr/bin/env bash
# Effective Git repository strategies: environment branches vs folders for environments.
#   ./run.sh         deploy both strategies, then make one change in each and compare
#   ./run.sh clean   delete the two ApplicationSets and their namespaces
source "$(dirname "$0")/../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_STRATEGIES"
ENVS="qa stage prod"

if [ "${1:-}" = "clean" ]; then
  k -n argocd delete applicationset env-branches env-folders --ignore-not-found
  for e in $ENVS; do k delete ns "branches-$e" "folders-$e" --ignore-not-found --wait=false; done
  exit 0
fi

say "Environment branches: one branch per environment in Gitea repository simple-webapp-env-branches"
for e in $ENVS; do
  tmp=$(mktemp -d); mkdir -p "$tmp/simple-webapp"
  cp "$HERE/environment-branches/simple-webapp/$e-deployment.yaml" "$tmp/simple-webapp/deployment.yaml"
  push_dir "$tmp" "$GITEA_USER" simple-webapp-env-branches "$e"
  rm -rf "$tmp"
done
gitea_api PATCH "/repos/$GITEA_USER/simple-webapp-env-branches" '{"default_branch":"prod"}' >/dev/null

say "Folders for environments: overlays/qa, overlays/stage, overlays/prod on main"
info "already in Gitea: $GITEA_LOCAL/$GITEA_USER/$BOOK_REPO/src/branch/main/chapter05/$EX_STRATEGIES/folders-for-environments"
push_book >/dev/null

say "Two ApplicationSets: env-branches (list generator) and env-folders (Git directory generator)"
apply_local "$HERE/argocd"
for e in $ENVS; do wait_exists -n argocd applications.argoproj.io "branches-$e"; wait_exists -n argocd applications.argoproj.io "folders-$e"; done
for e in $ENVS; do wait_app "branches-$e"; wait_app "folders-$e"; done
deploy_table branches-qa branches-stage branches-prod folders-qa folders-stage folders-prod
pause "next: one change per strategy"

say "Change 1 (branches): new image only on branch qa"
git_change "$GITEA_USER/simple-webapp-env-branches" qa "qa: try simple-webapp 1.1.5-new-ui" \
  setyaml simple-webapp/deployment.yaml '.spec.template.spec.containers[0].image = "localhost:18550/simple-webapp:1.1.5-new-ui"'
refresh branches-qa
info "stage and prod keep 1.0.1-stable until someone merges or cherry-picks the commit into their branch"

say "Change 2 (folders): one commit to base/ reaches every environment"
git_change "$GITEA_USER/$BOOK_REPO" main "base: SUBSCRIPTION_TIER gold" \
  setyaml "chapter05/$EX_STRATEGIES/folders-for-environments/base/deployment.yaml" \
  '(.spec.template.spec.containers[0].env[] | select(.name == "SUBSCRIPTION_TIER")).value = "gold"'
for e in $ENVS; do refresh "folders-$e"; done

for _ in $(seq 1 36); do
  q=$(k -n branches-qa get deploy simple-webapp -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
  n=0; for e in $ENVS; do
    v=$(k -n "folders-$e" get deploy "$e-simple-webapp" -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="SUBSCRIPTION_TIER")].value}' 2>/dev/null)
    [ "$v" = "gold" ] && n=$((n + 1))
  done
  [ "$q" = "localhost:18550/simple-webapp:1.1.5-new-ui" ] && [ "$n" = 3 ] && break
  sleep 5
done
[ "$q" = "localhost:18550/simple-webapp:1.1.5-new-ui" ] || die "branches-qa did not pick up the change"
[ "$n" = 3 ] || die "not every folders-* environment picked up the base change ($n/3)"
for e in $ENVS; do wait_app "branches-$e"; wait_app "folders-$e"; done
deploy_table branches-qa branches-stage branches-prod
for e in $ENVS; do
  printf '    folders-%-6s SUBSCRIPTION_TIER=%s\n' "$e" \
    "$(k -n "folders-$e" get deploy "$e-simple-webapp" -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="SUBSCRIPTION_TIER")].value}')"
done
ok "branches: the change stayed on qa. folders: the base change reached qa, stage and prod in one commit"
info "UI: $ARGOCD_URL/applications?search=branches  and  ?search=folders"
info "The next push_book (any run.sh) resets the Gitea copy of the book repository to the files on disk."
