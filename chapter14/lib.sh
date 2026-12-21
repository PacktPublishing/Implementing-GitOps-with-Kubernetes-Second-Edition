#!/usr/bin/env bash
# Shared helpers for the chapter 14 examples. Source it, do not run it:
#   source "$(git rev-parse --show-toplevel 2>/dev/null || pwd)/lib.sh"
# Every example changes the platform only through Git: it edits files in the
# platform repository, runs `kubara generate`, commits, and pushes. Argo CD does the rest.

set -euo pipefail

CH14_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CH14_ROOT
export CH14_HUB="${CH14_HUB:-ch14-hub}"

# --- Dry run -------------------------------------------------------------------
# Every step script accepts --dry-run (or CH14_DRY_RUN=1). It makes the same Git changes, but
# in a separate repository (.work/dry-run/platform): it commits locally, never pushes, never
# touches a cluster, and renders what Argo CD would apply into .work/manifests/<example>/<step>/.
# lib.sh is sourced without arguments, so "$@" here is the calling script's arguments.
CH14_DRY_RUN="${CH14_DRY_RUN:-0}"
_ch14_args=()
for _ch14_a in "$@"; do
  if [[ "$_ch14_a" == "--dry-run" ]]; then CH14_DRY_RUN=1; else _ch14_args+=("$_ch14_a"); fi
done
set -- "${_ch14_args[@]+"${_ch14_args[@]}"}"
export CH14_DRY_RUN
export CH14_MANIFESTS="${CH14_MANIFESTS:-$CH14_ROOT/.work/manifests}"
export CH14_DRY_REPO="${CH14_DRY_REPO:-$CH14_ROOT/.work/dry-run/platform}"
# The step name decides where the manifests go, for example 01-engine-contract/2-new-team-workload.
# Child scripts (factory.sh called by 07/run.sh) inherit the step of their caller.
if [[ -z "${CH14_STEP:-}" ]]; then
  CH14_STEP="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/$(basename "$0" .sh)"
  CH14_STEP="${CH14_STEP#"$CH14_ROOT"/}"
  for _ch14_a in "$@"; do CH14_STEP="$CH14_STEP-$(printf '%s' "$_ch14_a" | tr -c 'A-Za-z0-9._' '-' | cut -c1-40)"; done
  export CH14_STEP
fi
unset _ch14_a _ch14_args

if [[ "$CH14_DRY_RUN" == "1" ]]; then
  # Never the real platform repository, even if CH14_PLATFORM_REPO points to it.
  export CH14_PLATFORM_REPO="$CH14_DRY_REPO"
else
  export CH14_PLATFORM_REPO="${CH14_PLATFORM_REPO:-$CH14_ROOT/.work/platform}"
fi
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

dry_run() { [[ "$CH14_DRY_RUN" == "1" ]]; }

if dry_run; then
  # No cluster in a dry run: kubectl calls succeed silently and waits return at once. Commands
  # that only show runtime state print nothing. `command kubectl` still reaches the real binary.
  kubectl() { return 0; }
  sleep() { :; }
fi

# runtime_only "<what>": scripts that only talk to the running cluster stop here in a dry run
runtime_only() {
  dry_run || return 0
  warn "dry run: $(basename "$0") skipped - $1. Runtime only: no Git change, no manifests."
  exit 0
}

require_hub() {
  if dry_run; then
    if [[ ! -f "$CH14_PLATFORM_REPO/config.yaml" ]]; then
      warn "dry run: no dry-run repository yet, creating it as 00-local-hub/setup.sh --dry-run would."
      warn "it only holds what earlier --dry-run steps added. For a complete state: ./run-all.sh --dry-run <examples>"
      dry_init_repo
    fi
    return 0
  fi
  [[ -f "$CH14_PLATFORM_REPO/config.yaml" ]] || die "no platform repo at $CH14_PLATFORM_REPO - run 00-local-hub/setup.sh first"
  kubectl get ns argocd >/dev/null 2>&1 || die "hub cluster not reachable (KUBECONFIG=$KUBECONFIG)"
}

# dry_init_repo: the platform repository that `kubara init --local` creates, without Gitea,
# kind, or `kubara bootstrap` (it needs a cluster). Same edits to config.yaml as setup.sh.
dry_init_repo() {
  [[ -f "$CH14_PLATFORM_REPO/config.yaml" ]] && { ok "dry-run repository exists: $CH14_PLATFORM_REPO"; return 0; }
  need kubara git yq helm
  log "dry run: kubara init --local in $CH14_PLATFORM_REPO (no Gitea, no cluster, no bootstrap)"
  mkdir -p "$CH14_PLATFORM_REPO"
  ( cd "$CH14_PLATFORM_REPO"
    git init -q -b main
    kubara init --local >/dev/null
    kubara agents >/dev/null
    URL="$CH14_REPO_URL_IN_CLUSTER" yq -i '
      .spec.gitops.repo.git.components.url = strenv(URL) |
      .spec.gitops.repo.git.configs.url = strenv(URL)' config.yaml
    HUB="$CH14_HUB" yq -i '.spec.hub.name = strenv(HUB) | .spec.hub.dnsName = strenv(HUB) + "-local.traefik.me"' config.yaml )
  CH14_STEP=00-local-hub/setup commit_and_push "kubara local hub ($CH14_HUB)"
}

# --- Manifests of a dry run --------------------------------------------------------

# _helm_deps <chart>: fetch the chart's dependencies once. Helm repositories go to a private
# config under .work/dry-run/helm, so your own `helm repo list` stays untouched.
# `kubara generate` deletes the charts/ folders, so downloaded dependencies are kept in a cache
# per Chart.yaml content.
_helm_deps() {
  local chart="$1" url cache
  export HELM_REPOSITORY_CONFIG="$CH14_ROOT/.work/dry-run/helm/repositories.yaml"
  export HELM_REPOSITORY_CACHE="$CH14_ROOT/.work/dry-run/helm/cache"
  cache="$CH14_ROOT/.work/dry-run/helm/charts/$(basename "$chart")-$(cksum < "$chart/Chart.yaml" | cut -d' ' -f1)"
  [[ -d "$cache" && ! -d "$chart/charts" ]] && cp -R "$cache" "$chart/charts"
  helm dependency list "$chart" 2>/dev/null | awk 'NR>1 && NF {print $NF}' | grep -qv '^ok$' || return 0
  for url in $(yq '.dependencies[].repository // ""' "$chart/Chart.yaml" | grep -E '^https?://' || true); do
    helm repo add "r$(printf '%s' "$url" | cksum | cut -d' ' -f1)" "$url" --force-update >/dev/null
  done
  helm dependency update --skip-refresh "$chart" >/dev/null
  rm -rf "$cache"; mkdir -p "$(dirname "$cache")"; cp -R "$chart/charts" "$cache"
}

# _render_app <out-dir> <chart-path>: render one Argo CD Application of the hub like the
# generated ApplicationSet does: chart values.yaml, then values.generated.yaml,
# additional-values.yaml, and values-*.yaml from platform-configs/<hub>/helm/<path>.
_render_app() {
  local out="$1" path="$2" repo="$CH14_PLATFORM_REPO" hub app name ns status cfg f file
  hub=$(yq '.spec.hub.name' "$repo/config.yaml")
  app=$(P="$path" yq '[.bootstrapValues.applicationSets[].apps[] | select(.path == strenv(P))][0]' \
    "$repo/platform-configs/$hub/helm/argo-cd/values.generated.yaml" 2>/dev/null)
  name=$(printf '%s' "$app" | yq '.name // ""')
  if [[ -z "$name" ]]; then   # for example bootstrap-crds: kubara bootstrap uses it, Argo CD doesn't
    printf '  %-40s not rendered: no Argo CD application uses this chart\n' "$path" >> "$out/README.txt"; return 0
  fi
  ns=$(printf '%s' "$app" | yq ".namespace // \"$name\"")
  status=$(N="$name" yq '.spec.hub.services[strenv(N)].status // "enabled"' "$repo/config.yaml")
  file="$out/apps/$hub-$name.yaml"
  if [[ "$status" != "enabled" || ! -f "$repo/platform-components/helm/$path/Chart.yaml" ]]; then
    printf '  %-40s disabled: Argo CD removes the application\n' "$hub-$name" >> "$out/README.txt"; return 0
  fi
  if [[ "$(printf '%s' "$app" | yq '.sources != null')" == "true" ]]; then
    printf '  %-40s not rendered: the application has its own sources\n' "$hub-$name" >> "$out/README.txt"; return 0
  fi
  cfg="$repo/platform-configs/$hub/helm/$path"
  local args=()
  for f in "$cfg/values.generated.yaml" "$cfg/additional-values.yaml" "$cfg"/values-*.yaml; do
    [[ -f "$f" ]] && args+=(-f "$f")
  done
  if ! ( _helm_deps "$repo/platform-components/helm/$path" ) 2>"$file.error.txt" \
     || ! helm template "$name" "$repo/platform-components/helm/$path" -n "$ns" "${args[@]+"${args[@]}"}" \
          --include-crds --api-versions monitoring.coreos.com/v1 --api-versions gateway.networking.k8s.io/v1 \
          >"$file.all" 2>>"$file.error.txt"; then
    rm -f "$file.all"; warn "could not render $hub-$name (see ${file#"$CH14_ROOT"/}.error.txt)"
    printf '  %-40s RENDER ERROR, see apps/%s.error.txt\n' "$hub-$name" "$hub-$name" >> "$out/README.txt"; return 0
  fi
  rm -f "$file.error.txt"
  # CRDs are long and rarely what you want to read: they get their own file.
  yq 'select(.kind == "CustomResourceDefinition")' "$file.all" > "$out/crds/$hub-$name.yaml"
  [[ -s "$out/crds/$hub-$name.yaml" ]] || rm -f "$out/crds/$hub-$name.yaml"
  { printf '# Argo CD application %s, namespace %s. Rendered by a dry run, not applied.\n' "$hub-$name" "$ns"
    yq 'select(.kind != null and .kind != "CustomResourceDefinition")' "$file.all"; } > "$file"
  rm -f "$file.all"
  printf '  %-40s apps/%s.yaml (namespace %s, %s objects)\n' "$hub-$name" "$hub-$name" "$ns" "$(grep -c '^kind:' "$file" || true)" >> "$out/README.txt"
}

# _render_team <out-dir> <team>: what the team-onboarding ApplicationSet delivers for teams/<team>
_render_team() {
  local out="$1" team="$2" dir="$CH14_PLATFORM_REPO/teams/$2" file="$1/apps/team-$2.yaml" f
  if [[ ! -f "$dir/team.yaml" ]]; then
    printf '  %-40s removed: Argo CD deletes the application\n' "team-$team" >> "$out/README.txt"; return 0
  fi
  { printf '# Argo CD application team-%s, namespace %s. Rendered by a dry run, not applied.\n' "$team" "$team"
    if [[ -f "$dir/kustomization.yaml" ]]; then
      command kubectl kustomize "$dir"
    else
      for f in "$dir"/*.yaml "$dir"/*.yml "$dir"/*.json; do
        [[ -f "$f" ]] || continue
        printf -- '---\n# Source: teams/%s/%s\n' "$team" "$(basename "$f")"; cat "$f"; echo
      done
    fi; } > "$file" 2>"$file.error.txt" || {
      warn "could not render team-$team (see ${file#"$CH14_ROOT"/}.error.txt)"
      printf '  %-40s RENDER ERROR, see apps/team-%s.yaml.error.txt\n' "team-$team" "$team" >> "$out/README.txt"; return 0; }
  rm -f "$file.error.txt"
  printf '  %-40s apps/team-%s.yaml (namespace %s, %s objects)\n' "team-$team" "$team" "$team" "$(grep -c '^kind:' "$file" || true)" >> "$out/README.txt"
}

# export_manifests: after a dry-run commit, write the commit and everything Argo CD would
# apply because of it to .work/manifests/<example>/<step>/<nn>-<commit message>/
export_manifests() {
  dry_run || return 0
  [[ "${CH14_NO_EXPORT:-0}" == "1" ]] && return 0
  local repo="$CH14_PLATFORM_REPO" dir n msg slug out files paths teams p t hub
  hub=$(yq '.spec.hub.name' "$repo/config.yaml")
  dir="$CH14_MANIFESTS/$CH14_STEP"; mkdir -p "$dir"
  n=$(( $(find "$dir" -mindepth 1 -maxdepth 1 -type d | wc -l) + 1 ))
  msg=$(git -C "$repo" log -1 --format=%s)
  slug=$(printf '%s' "$msg" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '-' | sed -e 's/--*/-/g' -e 's/^-//' -e 's/-$//' | cut -c1-60)
  out="$dir/$(printf '%02d' "$n")-$slug"
  rm -rf "$out"; mkdir -p "$out/apps" "$out/crds"
  git -C "$repo" show --format='commit %H%nmessage: %s%n' HEAD > "$out/commit.diff"
  files=$(git -C "$repo" show --name-only --format= HEAD)
  # Which Argo CD applications does the commit touch?
  paths=$(printf '%s\n' "$files" | sed -n -e 's#^platform-components/helm/\([^/]*\)/.*#\1#p' \
            -e "s#^platform-configs/$hub/helm/\([^/]*\)/.*#\1#p" | grep -vx template-library | sort -u || true)
  teams=$(printf '%s\n' "$files" | sed -n 's#^teams/\([^/]*\)/.*#\1#p' | sort -u || true)
  # A shared Kustomize base (models/) changes every team that builds on it.
  if printf '%s\n' "$files" | grep -q '^models/'; then
    teams=$( { printf '%s\n' "$teams"; for t in "$repo"/teams/*/kustomization.yaml; do [[ -f "$t" ]] && basename "$(dirname "$t")"; done; } | grep . | sort -u || true)
  fi
  { echo "commit:  $(git -C "$repo" rev-parse --short HEAD)  $msg"
    echo "step:    $CH14_STEP"
    echo "repo:    ${repo#"$CH14_ROOT"/} (dry run: committed locally, not pushed)"
    echo
    echo "commit.diff   what the commit changed in Git"
    echo "apps/         what Argo CD would apply because of it (helm template / kustomize build)"
    echo "crds/         CustomResourceDefinitions of those charts, kept apart"
    echo
    echo "Argo CD applications:"; } > "$out/README.txt"
  for p in $paths; do _render_app "$out" "$p"; done
  for t in $teams; do _render_team "$out" "$t"; done
  [[ -n "$paths$teams" ]] || echo "  (none: the commit changes no application)" >> "$out/README.txt"
  rmdir "$out/crds" 2>/dev/null || true
  ok "manifests: ${out#"$CH14_ROOT"/}/"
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
# In a dry run: commit locally, don't push, and export the manifests of the commit.
commit_and_push() {
  local msg="$1" before
  before=$(git -C "$CH14_PLATFORM_REPO" rev-parse -q --verify HEAD 2>/dev/null || true)
  ( cd "$CH14_PLATFORM_REPO"
    if [[ "${2:-}" != "--no-generate" ]]; then kubara generate --helm >/dev/null; fi
    git add -A
    if git diff --cached --quiet; then warn "nothing to commit"; return 0; fi
    git -c user.name="ch14 reader" -c user.email="reader@example.local" commit -qm "$msg"
    if dry_run; then ok "committed (dry run, not pushed): $msg ($(git rev-parse --short HEAD))"; return 0; fi
    git push -q "$CH14_REPO_URL_PUSH" HEAD:main 2>&1 | { grep -v "^remote:" || true; }
    ok "pushed: $msg ($(git rev-parse --short HEAD))" )
  [[ "$(git -C "$CH14_PLATFORM_REPO" rev-parse HEAD)" != "$before" ]] && export_manifests
  return 0
}

# revert_and_push <commit>: rollback as a commit. `git revert`, then push (dry run: export).
revert_and_push() {
  git -C "$CH14_PLATFORM_REPO" -c user.name="ch14 reader" -c user.email="reader@example.local" revert --no-edit "$1" >/dev/null
  if dry_run; then
    ok "committed (dry run, not pushed): $(git -C "$CH14_PLATFORM_REPO" log -1 --format='%s (%h)')"
    export_manifests; return 0
  fi
  git -C "$CH14_PLATFORM_REPO" push -q "$CH14_REPO_URL_PUSH" HEAD:main 2>&1 | { grep -v '^remote:' || true; }
}

# terminate_op <application>: stop a running (retrying) sync operation, like `argocd app terminate-op`
terminate_op() {
  dry_run && return 0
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
  dry_run && return 0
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
  dry_run && { echo "n/a (dry run)"; return 0; }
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
  dry_run && return 0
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
  dry_run && return 0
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
