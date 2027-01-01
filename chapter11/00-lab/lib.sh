# Shared helpers for the chapter 11 lab. Source it, do not run it.
# shellcheck shell=bash
# Works with macOS Bash 3.2: no mapfile, no associative arrays, no ${var,,}.

set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CH11_DIR="$(cd "$LAB_DIR/.." && pwd)"
WORK="$CH11_DIR/.work"
# shellcheck source=versions.env
source "$LAB_DIR/versions.env"
mkdir -p "$WORK"

# The lab writes its own kubeconfig. Your ~/.kube/config and its current context stay untouched.
export KUBECONFIG="$WORK/kubeconfig"
HUB_NAME=ch11
SPOKE_NAME=ch11-spoke
HUB=kind-$HUB_NAME
SPOKE=kind-$SPOKE_NAME

# Ports on 127.0.0.1 (all in 18600-18699). NodePorts are mapped by 00-lab/kind/*.yaml.
GITEA_PORT=18600       # Gitea container ch11-gitea
ARGOCD_PORT=18601      # Argo CD UI (hub, NodePort 30080)
GRAFANA_PORT=18602     # Grafana (hub, NodePort 30300)
PROM_PORT=18603        # Prometheus (hub, NodePort 30090)
SHOP_PORT=18604        # Traefik web entrypoint (hub, NodePort 30000) -> the demo shop
SPOKE_GRAFANA_PORT=18605  # Grafana (spoke, NodePort 30300)
ALERTMANAGER_PORT=18606   # Alertmanager (hub, NodePort 30093)

GITEA_NAME=ch11-gitea
GITEA_USER=ch11
GITEA_LOCAL="http://127.0.0.1:$GITEA_PORT"
GITEA_INTERNAL="http://$GITEA_NAME:3000"
GITOPS_REPO=ch11-gitops                     # the Git repository Argo CD reconciles
REPO_URL_INTERNAL="$GITEA_INTERNAL/$GITEA_USER/$GITOPS_REPO.git"
PROM_URL="http://127.0.0.1:$PROM_PORT"
GRAFANA_URL="http://127.0.0.1:$GRAFANA_PORT"
SPOKE_GRAFANA_URL="http://127.0.0.1:$SPOKE_GRAFANA_PORT"
KPS_NS=kube-prometheus-stack

# Generated lab credentials live in .work/credentials.env (git-ignored).
CREDS="$WORK/credentials.env"
gen_pass() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 20; }
load_creds() {
  if [[ ! -f "$CREDS" ]]; then
    umask 077
    { echo "GITEA_PASS=$(gen_pass)"; echo "GRAFANA_PASS=$(gen_pass)"; } >"$CREDS"
  fi
  # shellcheck disable=SC1090
  source "$CREDS"
}
load_creds

say()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    \033[1;32mOK\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mFAIL\033[0m %s\n' "$*" >&2; exit 1; }
need() { local t; for t in "$@"; do command -v "$t" >/dev/null 2>&1 || die "missing tool: $t (see ./doctor.sh)"; done; }
pause() { if [[ "${DEMO_PAUSE:-0}" == "1" ]]; then read -r -p "    [enter] $* " _; fi; }

k()  { kubectl --context "$HUB" "$@"; }
ks() { kubectl --context "$SPOKE" "$@"; }

cluster_up() { kind get clusters 2>/dev/null | grep -qx "$1"; }
require_hub() { cluster_up "$HUB_NAME" || die "cluster $HUB_NAME is not running. Run 00-lab/up.sh first"; }

# retry <seconds> <description> <command...>: run the command every 10 s until it succeeds.
retry() {
  local timeout=$1 what=$2 start; shift 2
  start=$(date +%s)
  until "$@" >/dev/null 2>&1; do
    if (( $(date +%s) - start > timeout )); then die "timed out after ${timeout}s: $what"; fi
    sleep 10
  done
}

# prom_query <PromQL>: instant query against the hub Prometheus, prints the JSON result list.
prom_query() { curl -fsS --get "$PROM_URL/api/v1/query" --data-urlencode "query=$1" | jq -c '.data.result'; }
# prom_value <PromQL>: first value of an instant query, empty if there is no result.
prom_value() { curl -fsS --get "$PROM_URL/api/v1/query" --data-urlencode "query=$1" | jq -r '.data.result[0].value[1] // empty'; }
# prom_has <PromQL>: succeeds when the query returns at least one series.
prom_has() { [[ -n "$(prom_value "$1")" ]]; }
# rule_loaded <group name>: succeeds when Prometheus has loaded a rule group with that name.
rule_loaded() { curl -fsS "$PROM_URL/api/v1/rules" | jq -e --arg g "$1" '[.data.groups[].name] | index($g) != null' >/dev/null; }
# alert_state <alert name>: prints inactive, pending or firing.
alert_state() {
  curl -fsS "$PROM_URL/api/v1/rules?type=alert" |
    jq -r --arg a "$1" '[.data.groups[].rules[] | select(.name == $a) | .state][0] // "missing"'
}

# grafana_search <url> <query>: dashboard titles Grafana knows that match the query.
grafana_search() {
  curl -fsS -u "admin:$GRAFANA_PASS" --get "$1/api/search" --data-urlencode "query=$2" | jq -r '.[].title'
}

# --- Git (Gitea) --------------------------------------------------------------
# The lab repository ch11-gitops mirrors the example folders of this chapter. Argo CD reads it.
GITOPS_CLONE="$WORK/$GITOPS_REPO"
git_auth_url() { echo "http://$GITEA_USER:$GITEA_PASS@127.0.0.1:$GITEA_PORT/$GITEA_USER/$GITOPS_REPO.git"; }

ensure_repo() {
  curl -fsS -u "$GITEA_USER:$GITEA_PASS" "$GITEA_LOCAL/api/v1/repos/$GITEA_USER/$GITOPS_REPO" >/dev/null 2>&1 ||
    curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' \
      -d "{\"name\":\"$GITOPS_REPO\",\"default_branch\":\"main\",\"private\":false,\"auto_init\":true}" \
      "$GITEA_LOCAL/api/v1/user/repos" >/dev/null
  if [[ ! -d "$GITOPS_CLONE/.git" ]]; then
    git clone -q "$(git_auth_url)" "$GITOPS_CLONE"
    git -C "$GITOPS_CLONE" config user.name "Chapter 11 lab"
    git -C "$GITOPS_CLONE" config user.email "ch11@example.com"
  fi
  git -C "$GITOPS_CLONE" pull -q --rebase origin main 2>/dev/null || true
}

# commit_push <message>: commit everything in the clone and push. Prints the short commit id.
commit_push() {
  git -C "$GITOPS_CLONE" add -A
  if git -C "$GITOPS_CLONE" diff --cached --quiet; then info "Git: no change ($1)"; return 0; fi
  git -C "$GITOPS_CLONE" commit -q -m "$1"
  git -C "$GITOPS_CLONE" push -q origin HEAD:main
  info "Git: pushed \"$1\" ($(git -C "$GITOPS_CLONE" rev-parse --short HEAD))"
}

# publish <example folder> [<path in repo>]: copy an example folder (without images) into the
# lab repository and push it. This is the "commit the manifests" step of the chapter.
# Only one script at a time may change the clone: a simple lock directory serialises them.
repo_lock() {
  local i=0
  until mkdir "$WORK/.repo.lock" 2>/dev/null; do
    i=$((i + 1)); (( i > 120 )) && die "lock $WORK/.repo.lock held for 2 minutes; remove it if no script is running"
    sleep 1
  done
  trap 'rmdir "$WORK/.repo.lock" 2>/dev/null || true' EXIT
}
repo_unlock() { rmdir "$WORK/.repo.lock" 2>/dev/null || true; trap - EXIT; }

publish() {
  local src=$1 dst=${2:-$1}
  repo_lock
  ensure_repo
  rm -rf "${GITOPS_CLONE:?}/$dst"
  mkdir -p "$GITOPS_CLONE/$dst"
  (cd "$CH11_DIR/$src" && tar cf - --exclude '*.png' --exclude '*.sh' --exclude 'local' --exclude 'README.md' .) |
    (cd "$GITOPS_CLONE/$dst" && tar xf -)
  commit_push "Add $dst"
  repo_unlock
}

# argo_app <name>: wait until the Argo CD Application is Synced and Healthy.
argo_app_ok() {
  [[ "$(k -n argocd get application "$1" -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null)" == "Synced/Healthy" ]]
}
wait_argo_app() {
  retry "${2:-300}" "Argo CD Application $1 Synced/Healthy" argo_app_ok "$1"
  ok "Argo CD Application $1 is Synced and Healthy (revision $(k -n argocd get application "$1" -o jsonpath='{.status.sync.revision}' | cut -c1-7))"
}

# argo_application <name> <path in repo> <destination namespace> [<directory include glob>]
# Creates (or updates) an Argo CD Application with automated sync for one example folder.
# This is the lab's stand-in for "commit the manifests and let GitOps deploy them".
argo_application() {
  local name=$1 path=$2 ns=$3 include=${4:-}
  {
    cat <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: $name
  namespace: argocd
  labels:
    chapter11/lab: "true"
spec:
  project: hub-dev
  source:
    repoURL: $REPO_URL_INTERNAL
    targetRevision: main
    path: $path
YAML
    if [[ -n "$include" ]]; then
      printf '    directory:\n      include: "%s"\n' "$include"
    fi
    cat <<YAML
  destination:
    server: https://kubernetes.default.svc
    namespace: $ns
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
      - ServerSideApply=true
YAML
  } | k apply -f - >/dev/null
  info "Argo CD Application $name -> $path"
}
