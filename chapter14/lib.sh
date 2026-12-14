#!/usr/bin/env bash
# Shared helpers for the chapter 14 examples. Source it, do not run it:
#   source "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/lib.sh"
# Every example changes the platform only through Git: it edits files in the
# platform repository, runs `kubara generate`, commits, and pushes. Argo CD does the rest.

set -euo pipefail

CH14_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CH14_ROOT
export CH14_HUB="${CH14_HUB:-ch14-hub}"
export CH14_PLATFORM_REPO="${CH14_PLATFORM_REPO:-$CH14_ROOT/.work/platform}"
export CH14_GITEA_NAME="${CH14_GITEA_NAME:-ch14-gitea}"
export CH14_GITEA_PORT="${CH14_GITEA_PORT:-3000}"
export CH14_GITEA_USER="${CH14_GITEA_USER:-kubara}"
export CH14_GITEA_PASSWORD="${CH14_GITEA_PASSWORD:-kubara-local-123}"
# URL that Argo CD uses inside the kind network, and URL that you push to from your machine.
export CH14_REPO_URL_IN_CLUSTER="http://${CH14_GITEA_NAME}:3000/${CH14_GITEA_USER}/platform.git"
export CH14_REPO_URL_PUSH="http://${CH14_GITEA_USER}:${CH14_GITEA_PASSWORD}@localhost:${CH14_GITEA_PORT}/${CH14_GITEA_USER}/platform.git"
export KUBARA_UPDATE_CHECK=0
export KUBECONFIG="${CH14_KUBECONFIG:-$CH14_PLATFORM_REPO/.local/kind.kubeconfig}"

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

need() { for t in "$@"; do command -v "$t" >/dev/null || die "missing tool: $t"; done; }

require_hub() {
  [[ -f "$CH14_PLATFORM_REPO/config.yaml" ]] || die "no platform repo at $CH14_PLATFORM_REPO - run 00-local-hub/setup.sh first"
  kubectl get ns argocd >/dev/null 2>&1 || die "hub cluster not reachable (KUBECONFIG=$KUBECONFIG)"
}

# add_catalog <dir> <name>: copy a kubara catalog into the platform repo and list it in config.yaml
add_catalog() {
  local src="$1" name="$2" dst="$CH14_PLATFORM_REPO/catalogs/$2"
  mkdir -p "$CH14_PLATFORM_REPO/catalogs"
  rm -rf "$dst" && cp -R "$src" "$dst"
  CAT="./catalogs/$name" yq -i '.spec.hub.catalogs = ((.spec.hub.catalogs // []) + [strenv(CAT)] | unique)' "$CH14_PLATFORM_REPO/config.yaml"
  ok "catalog $name added to config.yaml"
}

# set_service <name> <enabled|disabled> [config-json]: switch a catalog service for the hub
set_service() {
  local name="$1" status="$2" cfg="${3:-}"
  SVC="$name" ST="$status" yq -i '.spec.hub.services[strenv(SVC)].status = strenv(ST)' "$CH14_PLATFORM_REPO/config.yaml"
  if [[ -n "$cfg" ]]; then
    SVC="$name" CFG="$cfg" yq -i '.spec.hub.services[strenv(SVC)].config = (strenv(CFG) | from_json)' "$CH14_PLATFORM_REPO/config.yaml"
  fi
  ok "service $name -> $status"
}

# copy_into_repo <src> <relative-dst>: copy team or platform files into the platform repo
copy_into_repo() {
  local src="$1" dst="$CH14_PLATFORM_REPO/$2"
  mkdir -p "$(dirname "$dst")"
  rm -rf "$dst" && cp -R "$src" "$dst"
}

# commit_and_push "<message>" [--no-generate]
commit_and_push() {
  local msg="$1"
  ( cd "$CH14_PLATFORM_REPO"
    if [[ "${2:-}" != "--no-generate" ]]; then kubara generate --helm >/dev/null; fi
    git add -A
    if git diff --cached --quiet; then warn "nothing to commit"; return 0; fi
    git -c user.name="ch14 reader" -c user.email="reader@example.local" commit -qm "$msg"
    git push -q "$CH14_REPO_URL_PUSH" HEAD:main 2>&1 | { grep -v "^remote:" || true; }
    ok "pushed: $msg ($(git rev-parse --short HEAD))" )
}

# terminate_op <application>: stop a running (retrying) sync operation, like `argocd app terminate-op`
terminate_op() {
  if [[ "$(kubectl get application "$1" -n argocd -o jsonpath='{.status.operationState.phase}')" == "Running" ]]; then
    kubectl patch application "$1" -n argocd --type merge -p '{"status":{"operationState":{"phase":"Terminating"}}}' >/dev/null
    warn "terminated the running sync operation of $1"
  fi
}

# a2a_url <namespace> <agent>: the agent's A2A endpoint on the gateway listener of its data
# class (example 05). Callers must be in a namespace of the same data class.
a2a_url() {
  local cls port
  cls=$(kubectl get ns "$1" -o jsonpath='{.metadata.labels.data-class}' 2>/dev/null)
  case "$cls" in confidential) port=9081;; internal) port=9082;; public) port=9083;; *) die "namespace $1 has no data class";; esac
  echo "http://model-gateway.agentgateway.svc:$port/agents/$1/$2"
}

# refresh_apps: ask Argo CD to re-read Git now instead of waiting for the next poll
refresh_apps() {
  local a s
  for a in $(kubectl get applications -n argocd -o name); do
    kubectl annotate -n argocd "$a" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  done
  for s in $(kubectl get applicationsets -n argocd -o name); do
    kubectl annotate -n argocd "$s" argocd.argoproj.io/application-set-refresh=true --overwrite >/dev/null
  done
}

# eval_result <stage>: PASS / FAIL / running for the evaluation hook of team-ml-<stage>
eval_result() {
  local app="team-ml-$1" phase rev head
  phase=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.operationState.phase}' 2>/dev/null)
  rev=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.operationState.syncResult.revision}' 2>/dev/null)
  if kubectl get job evaluate -n "ml-$1" >/dev/null 2>&1; then
    if [[ "$(kubectl get job evaluate -n "ml-$1" -o jsonpath='{.status.failed}')" -ge 1 ]] 2>/dev/null; then
      echo "FAIL ($(kubectl logs -n "ml-$1" job/evaluate --tail=1 2>/dev/null))"; return
    fi
    echo "running"; return
  fi
  [[ "$phase" == "Succeeded" ]] && { echo "PASS (sync ${rev:0:7})"; return; }
  echo "${phase:-unknown}"
}

# wait_synced <application> [timeout-seconds]: wait until an Application exists and is Synced
# (team apps with Jobs are often Progressing or Suspended on purpose, so health is not checked)
wait_synced() {
  local app="$1" timeout="${2:-300}" start=$SECONDS
  log "waiting for Argo CD application $app to sync"
  while (( SECONDS - start < timeout )); do
    [[ "$(kubectl get application "$app" -n argocd -o jsonpath='{.status.sync.status}' 2>/dev/null)" == "Synced" ]] && { ok "$app is Synced"; return 0; }
    sleep 5; refresh_apps
  done
  die "$app did not sync within ${timeout}s"
}

# contains_commit <revision(s)> <commit>: true if one of the revisions is <commit> or a later
# commit that includes it (someone else may push while we wait: another terminal, an agent, a bot)
contains_commit() {
  local rev
  [[ "$1" == *"$2"* ]] && return 0
  for rev in $(printf '%s' "$1" | grep -oE '[0-9a-f]{40}'); do
    git -C "$CH14_PLATFORM_REPO" cat-file -e "$rev^{commit}" 2>/dev/null \
      || git -C "$CH14_PLATFORM_REPO" fetch -q "$CH14_REPO_URL_PUSH" main 2>/dev/null || true
    git -C "$CH14_PLATFORM_REPO" merge-base --is-ancestor "$2" "$rev" 2>/dev/null && return 0
  done
  return 1
}

# wait_app <application> [timeout-seconds]: wait until an Argo CD Application is Synced and
# Healthy and its last sync operation (including PostSync hooks) has finished successfully
wait_app() {
  local app="$1" timeout="${2:-600}" start=$SECONDS
  local head; head=$(git -C "$CH14_PLATFORM_REPO" rev-parse HEAD 2>/dev/null || true)
  log "waiting for Argo CD application $app"
  while (( SECONDS - start < timeout )); do
    local s h p r o
    s=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.sync.status}' 2>/dev/null || true)
    h=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.health.status}' 2>/dev/null || true)
    p=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.operationState.phase}' 2>/dev/null || true)
    # .status.sync.revision is the commit Argo CD compared against; it must be what we pushed.
    r=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.sync.revision} {.status.sync.revisions[0]}' 2>/dev/null || true)
    o=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.operationState.syncResult.revision} {.status.operationState.syncResult.revisions[0]}' 2>/dev/null || true)
    # Only applications that read from the platform repository know our commits.
    local src; src=$(kubectl get application "$app" -n argocd -o jsonpath='{.spec.source.repoURL}{.spec.sources[*].repoURL}' 2>/dev/null || true)
    if [[ -n "$head" && "$src" == *"$CH14_REPO_URL_IN_CLUSTER"* && -n "$s" ]] && ! contains_commit "$r" "$head"; then s="waiting-for-commit"; fi
    # Argo CD could not even render the manifests (Helm/Kustomize error): no point in waiting.
    local ce; ce=$(kubectl get application "$app" -n argocd -o jsonpath='{.status.conditions[?(@.type=="ComparisonError")].message}' 2>/dev/null || true)
    if [[ -n "$ce" && "$s" != "Synced" && $(( SECONDS - start )) -gt 60 ]]; then
      warn "$app: ComparisonError: $ce"; return 1
    fi
    # A failed operation that belongs to an older commit (for example the one a revert undid)
    # does not count against the commit we pushed.
    if [[ "$s" == "Synced" && "$h" == "Healthy" && "$p" != "Running" ]] \
       && { [[ "$p" == "Succeeded" || -z "$p" ]] || ! contains_commit "$o" "$head"; }; then
      ok "$app is Synced/Healthy"; return 0
    fi
    # A failed operation on the commit we pushed will not fix itself: stop and show why.
    if [[ "$p" == "Failed" || "$p" == "Error" ]] && contains_commit "$o" "$head"; then
      warn "$app: last sync operation $p: $(kubectl get application "$app" -n argocd -o jsonpath='{.status.operationState.message}')"
      return 1
    fi
    sleep 10
    if (( (SECONDS - start) % 60 < 10 )); then
      refresh_apps; printf '   %s: sync=%s health=%s operation=%s\n' "$app" "${s:-?}" "${h:-?}" "${p:-none}"
    fi
  done
  kubectl get application "$app" -n argocd -o jsonpath='{.status.conditions}' 2>/dev/null; echo
  die "$app did not become Synced/Healthy within ${timeout}s"
}
