# Shared helpers for all demos. Source it, do not run it.
# shellcheck shell=bash

set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CH15_DIR="$(cd "$LAB_DIR/.." && pwd)"
# shellcheck source=versions.env
source "$LAB_DIR/versions.env"

# CLIs downloaded by 00-lab/tools.sh take precedence over the system ones.
export PATH="$CH15_DIR/.bin:$PATH"

HUB=kind-hub
DEV=kind-dev
PROD=kind-prod

# Git server and OCI registry run as containers on the "kind" Docker network.
# From the laptop:  http://127.0.0.1:3000   and localhost:5001
# From a cluster:   http://gitea:3000       and kind-registry:5000
GITEA_USER=gitops
GITEA_PASS=gitops-demo-2026
GITEA_LOCAL=http://127.0.0.1:3000
GITEA_INTERNAL=http://gitea:3000
REGISTRY_LOCAL=localhost:5001
REGISTRY_INTERNAL=kind-registry:5000

say()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1 (run 00-lab/tools.sh)"; exit 1; }; }

# Pause between steps when DEMO_PAUSE=1, so a demo can be presented live.
pause() { if [[ "${DEMO_PAUSE:-0}" == "1" ]]; then read -r -p "    [enter] $* " _; fi; }

# wait_for <context> <namespace> <kind/name> <jsonpath condition> [timeout]
wait_for() {
  local ctx=$1 ns=$2 obj=$3 cond=$4 timeout=${5:-300s}
  kubectl --context "$ctx" -n "$ns" wait "$obj" --for="$cond" --timeout="$timeout"
}

# Kubeconfig of a kind cluster as seen from inside the Docker network
# (server: https://<name>-control-plane:6443). The hub uses it to reach the spokes.
internal_kubeconfig() { kind get kubeconfig --internal --name "$1"; }

# push_repo <local dir> <repo name>
# Creates the repository in Gitea if needed and replaces its main branch with the
# content of the local directory. Every demo keeps its Git content in ./repo.
push_repo() {
  local src=$1 name=$2 tmp
  curl -fsS -u "$GITEA_USER:$GITEA_PASS" "$GITEA_LOCAL/api/v1/repos/$GITEA_USER/$name" >/dev/null 2>&1 ||
    curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' \
      -d "{\"name\":\"$name\",\"default_branch\":\"main\",\"private\":false}" \
      "$GITEA_LOCAL/api/v1/user/repos" >/dev/null
  tmp=$(mktemp -d)
  cp -R "$src/." "$tmp/"
  (
    cd "$tmp"
    git init -q -b main
    git -c user.name="Demo" -c user.email="demo@example.com" add -A
    git -c user.name="Demo" -c user.email="demo@example.com" commit -q -m "Initial content from chapter15/$(basename "$(dirname "$src")")"
    git push -q -f "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:3000/$GITEA_USER/$name.git" main
  )
  rm -rf "$tmp"
  info "pushed $src -> $GITEA_LOCAL/$GITEA_USER/$name"
}

# clone_repo <repo name> <dir>: a working copy for the "make a change in Git" steps.
clone_repo() {
  rm -rf "$2"
  git clone -q "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:3000/$GITEA_USER/$1.git" "$2"
  git -C "$2" config user.name "Demo"
  git -C "$2" config user.email "demo@example.com"
}

# git_change <repo> <commit message> <command...>
# Clones the repository into .work/<repo>, runs the command inside it,
# commits and pushes. This is how every demo changes the desired state.
git_change() {
  local repo=$1 msg=$2; shift 2
  local dir="$CH15_DIR/.work/$repo"
  mkdir -p "$CH15_DIR/.work"
  clone_repo "$repo" "$dir"
  ( cd "$dir" && "$@" )
  git -C "$dir" add -A
  if git -C "$dir" diff --cached --quiet; then info "no change needed: $msg"; return 0; fi
  git -C "$dir" commit -q -m "$msg"
  git -C "$dir" push -q origin main
  info "pushed: $msg ($(git -C "$dir" rev-parse --short HEAD))"
}

# setyaml <file> <yq expression>: edit YAML in place (used inside git_change)
setyaml() { yq -i "$2" "$1"; }
