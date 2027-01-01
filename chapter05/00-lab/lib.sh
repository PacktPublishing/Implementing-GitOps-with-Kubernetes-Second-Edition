# Shared helpers for the chapter 5 lab. Source it, do not run it.
# shellcheck shell=bash
# Works with macOS Bash 3.2: no mapfile, no associative arrays, no ${var,,}.

set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CH05_DIR="$(cd "$LAB_DIR/.." && pwd)"
WORK="$CH05_DIR/.work"
# shellcheck source=versions.env
source "$LAB_DIR/versions.env"
export PATH="$WORK/bin:$PATH"

# Folder names of the examples (kept as in the book repository).
EX_STRATEGIES=chapter-5-effective-git-repository-strategies
EX_APPOFAPPS=chapter-5-the-app-of-apps-approach
EX_GENERATORS=chapter-5-scale-with-applicationset-generators
EX_NATIVE=chapter-5-native-multitenancy-with-argo-cd
EX_VCLUSTER=chapter-5-multitenancy-with-vcluster-and-argo-cd
EX_CATALOG=chapter-5-building-a-service-catalog-for-kubernetes

# Clusters. Every kubectl call names its context; the current context is never changed.
CLUSTER=ch05
CLUSTER_PROD=ch05-prod
CTX=kind-$CLUSTER
CTX_PROD=kind-$CLUSTER_PROD
k()  { kubectl --context "$CTX" "$@"; }
kp() { kubectl --context "$CTX_PROD" "$@"; }

# Git server: Gitea container on the Docker network "kind".
#   from the laptop:  http://127.0.0.1:18530
#   from a cluster:   http://ch05-gitea:3000
GITEA_CONTAINER=ch05-gitea
GITEA_PORT=18530
GITEA_LOCAL=http://127.0.0.1:$GITEA_PORT
GITEA_INTERNAL=http://ch05-gitea:3000
GITEA_USER=gitops
ARGOCD_URL=http://127.0.0.1:18580

# Image registry: registry container on the Docker network "kind". The example manifests use
# localhost:18550/simple-webapp:<tag>. The laptop pushes to that address; containerd on the kind
# nodes maps it to http://ch05-registry:5000 (hosts.toml, written by up.sh).
REGISTRY_CONTAINER=ch05-registry
REGISTRY_PORT=18550
REGISTRY=localhost:$REGISTRY_PORT
WEBAPP_IMAGE=$REGISTRY/simple-webapp

# The example manifests point at GitHub (and, for the tenants, at Azure DevOps).
# The lab pushes the same content to Gitea and rewrites only the URLs on the way
# to the cluster (localize). The example files contain no lab settings.
BOOK_REPO=Implementing-GitOps-with-Kubernetes-Second-Edition
GITHUB_URL=https://github.com/PacktPublishing/$BOOK_REPO.git
LOCAL_BOOK_URL=$GITEA_INTERNAL/$GITEA_USER/$BOOK_REPO.git

say()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    \033[1;32mok\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "missing tool: $1 (see ./doctor.sh)"; }
pause() { if [ "${DEMO_PAUSE:-0}" = "1" ]; then read -r -p "    [enter] $* " _; fi; }

# Generated lab credentials live in .work/credentials.env (git-ignored).
load_credentials() {
  mkdir -p "$WORK"
  if [ ! -f "$WORK/credentials.env" ]; then
    {
      echo "GITEA_PASS=ch05-$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 16)"
      echo "TEAM_A_PASS=team-a-$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 16)"
    } >"$WORK/credentials.env"
    chmod 600 "$WORK/credentials.env"
  fi
  grep -q '^TEAM_B_PASS=' "$WORK/credentials.env" ||
    echo "TEAM_B_PASS=team-b-$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 16)" >>"$WORK/credentials.env"
  # shellcheck disable=SC1091
  source "$WORK/credentials.env"
}

# Fails early if the lab is not up.
require_lab() {
  kind get clusters 2>/dev/null | grep -qx "$CLUSTER" || die "cluster $CLUSTER missing: run 00-lab/up.sh"
  docker inspect "$GITEA_CONTAINER" >/dev/null 2>&1 || die "container $GITEA_CONTAINER missing: run 00-lab/up.sh"
  k -n argocd get deploy argocd-server >/dev/null 2>&1 || die "Argo CD missing: run 00-lab/up.sh"
  load_credentials
}

# kind create cluster switches the current context. Keep the user's context.
kind_create() { # <config file>
  local before
  before=$(kubectl config current-context 2>/dev/null || true)
  kind create cluster --image "$KIND_NODE_IMAGE" --config "$1"
  if [ -n "$before" ]; then kubectl config use-context "$before" >/dev/null; fi
}

# localize: rewrites the GitHub and Azure DevOps URLs of the book to the lab Gitea.
localize() {
  sed -e "s#$GITHUB_URL#$LOCAL_BOOK_URL#g" \
      -e "s#https://dev.azure.com/ORGA-X/\\([^/]*\\)/_git/#$GITEA_INTERNAL/\\1/#g"
}

# apply_local <file|dir>...: apply book manifests with the URLs localized.
apply_local() {
  local f
  for f in "$@"; do
    if [ -d "$f" ]; then
      awk 'FNR==1 && NR>1 {print "---"} {print}' "$f"/*.yaml
    else
      cat "$f"
    fi | localize | k apply -f -
  done
}

gitea_api() { # <method> <path> [json]
  local m=$1 p=$2
  if [ $# -ge 3 ]; then
    curl -fsS -u "$GITEA_USER:$GITEA_PASS" -X "$m" -H 'Content-Type: application/json' -d "$3" "$GITEA_LOCAL/api/v1$p"
  else
    curl -fsS -u "$GITEA_USER:$GITEA_PASS" -X "$m" "$GITEA_LOCAL/api/v1$p"
  fi
}

# ensure_repo <owner> <name> [private true|false]: owner is the user or an organization.
ensure_repo() {
  local owner=$1 name=$2 private=${3:-false}
  gitea_api GET "/repos/$owner/$name" >/dev/null 2>&1 && return 0
  if [ "$owner" = "$GITEA_USER" ]; then
    gitea_api POST /user/repos "{\"name\":\"$name\",\"default_branch\":\"main\",\"private\":$private}" >/dev/null
  else
    gitea_api GET "/orgs/$owner" >/dev/null 2>&1 ||
      gitea_api POST /orgs "{\"username\":\"$owner\",\"visibility\":\"public\"}" >/dev/null
    gitea_api POST "/orgs/$owner/repos" "{\"name\":\"$name\",\"default_branch\":\"main\",\"private\":$private}" >/dev/null
  fi
}

# push_dir <local dir> <owner> <repo> [branch] [private]
# Replaces the branch with the content of the directory (force push).
push_dir() {
  local src=$1 owner=$2 repo=$3 branch=${4:-main} private=${5:-false} tmp
  ensure_repo "$owner" "$repo" "$private"
  tmp=$(mktemp -d)
  cp -R "$src/." "$tmp/"
  (
    cd "$tmp"
    git init -q -b "$branch"
    git add -A
    git -c user.name="Lab" -c user.email="lab@example.com" commit -q -m "Content from chapter05 ($branch)"
    git push -q -f "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:$GITEA_PORT/$owner/$repo.git" "$branch:$branch" 2>push.err ||
      { cat push.err >&2; exit 1; }
  )
  rm -rf "$tmp"
  info "pushed $(basename "$src") -> $GITEA_LOCAL/$owner/$repo (branch $branch)"
}

# push_book: pushes chapter05/ into the Gitea repository $BOOK_REPO under the path
# chapter05/, so the paths in the book's manifests stay valid. Files in
# 00-lab/overlay/ are merged on top (local-only changes, see 00-lab/README.md).
push_book() {
  local dst="$WORK/book-repo" f rel
  rm -rf "$dst"; mkdir -p "$dst/chapter05"
  (cd "$CH05_DIR" && tar --exclude ./.work --exclude ./00-lab -cf - .) | (cd "$dst/chapter05" && tar -xf -)
  if [ -d "$LAB_DIR/overlay" ]; then
    (cd "$LAB_DIR/overlay" && find . -type f -name '*.yaml') | while read -r f; do
      rel=${f#./}
      if [ -f "$dst/chapter05/$rel" ]; then
        # shellcheck disable=SC2016
        yq eval-all -i '. as $item ireduce ({}; . * $item)' "$dst/chapter05/$rel" "$LAB_DIR/overlay/$rel"
      else
        mkdir -p "$(dirname "$dst/chapter05/$rel")"
        cp "$LAB_DIR/overlay/$rel" "$dst/chapter05/$rel"
      fi
      info "lab overlay: chapter05/$rel"
    done
  fi
  push_dir "$dst" "$GITEA_USER" "$BOOK_REPO" main
}

# wait_app <name> [namespace] [timeout seconds]: until Synced and Healthy.
wait_app() {
  local name=$1 ns=${2:-argocd} t=${3:-300} i=0 s h
  while [ "$i" -lt "$t" ]; do
    s=$(k -n "$ns" get applications.argoproj.io "$name" -o jsonpath='{.status.sync.status}' 2>/dev/null || true)
    h=$(k -n "$ns" get applications.argoproj.io "$name" -o jsonpath='{.status.health.status}' 2>/dev/null || true)
    if [ "$s" = "Synced" ] && [ "$h" = "Healthy" ]; then ok "Application $ns/$name Synced and Healthy"; return 0; fi
    sleep 5; i=$((i + 5))
  done
  k -n "$ns" get applications.argoproj.io "$name" -o yaml 2>/dev/null | yq '.status.conditions, .status.operationState.message' || true
  die "Application $ns/$name not Synced/Healthy after ${t}s (sync=$s health=$h)"
}

# wait_exists <kubectl args...>: until the object exists (max 180 s).
wait_exists() {
  local i=0
  until k get "$@" >/dev/null 2>&1; do
    i=$((i + 3)); [ "$i" -lt 180 ] || die "timeout waiting for: $*"; sleep 3
  done
}

# refresh <app> [namespace]: ask Argo CD to re-read Git now instead of waiting for the poll.
refresh() { k -n "${2:-argocd}" annotate applications.argoproj.io "$1" argocd.argoproj.io/refresh=hard --overwrite >/dev/null; }

apps_table() { # [namespace|-A]
  local scope="-n argocd"; [ "${1:-}" = "-A" ] && scope="-A"
  # shellcheck disable=SC2086
  k get applications.argoproj.io $scope -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,PROJECT:.spec.project,SYNC:.status.sync.status,HEALTH:.status.health.status' 2>/dev/null | sed 's/^/    /'
}

# git_change <owner/repo> <branch> <commit message> <command...>
# Clones the Gitea repository into .work/clones/<repo>, runs the command inside it,
# commits and pushes. This is how the demos change the desired state.
git_change() {
  local repo=$1 branch=$2 msg=$3 dir; shift 3
  dir="$WORK/clones/$(basename "$repo")-$branch"
  rm -rf "$dir"; mkdir -p "$WORK/clones"
  git clone -q -b "$branch" "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:$GITEA_PORT/$repo.git" "$dir"
  ( cd "$dir" && "$@" )
  git -C "$dir" add -A
  if git -C "$dir" diff --cached --quiet; then info "no change needed: $msg"; return 0; fi
  git -C "$dir" -c user.name="Lab" -c user.email="lab@example.com" commit -q -m "$msg"
  git -C "$dir" push -q origin "$branch" 2>"$WORK/push.err" || { cat "$WORK/push.err" >&2; return 1; }
  info "pushed to $repo@$branch: $msg ($(git -C "$dir" rev-parse --short HEAD))"
}

# setyaml <file> <yq expression>: edit YAML in place (used inside git_change)
setyaml() { yq -i "$2" "$1"; }

# deploy_table <namespace>...: replicas, image and UI_X_COLOR of each Deployment
deploy_table() {
  local ns
  printf '    %-18s %-22s %-4s %-44s %s\n' NAMESPACE DEPLOYMENT READY IMAGE UI_X_COLOR
  for ns in "$@"; do
    k -n "$ns" get deploy -o json 2>/dev/null | jq -r --arg ns "$ns" '.items[] |
      [$ns, .metadata.name, "\(.status.readyReplicas // 0)/\(.spec.replicas)",
       .spec.template.spec.containers[0].image,
       ((.spec.template.spec.containers[0].env // []) | map(select(.name=="UI_X_COLOR")) | .[0].value // "-")] |
      @tsv' | while IFS="$(printf '\t')" read -r a b c d e; do printf '    %-18s %-22s %-4s %-44s %s\n' "$a" "$b" "$c" "$d" "$e"; done
  done
}
