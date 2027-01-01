#!/usr/bin/env bash
# Shows which chapter 2 examples are already done, so a person or an agent knows where to resume.
#   ./status.sh          table
#   ./status.sh --json   one JSON object per part
# Changes nothing.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
# shellcheck source=00-lab/versions.env
source 00-lab/versions.env
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
KCFG=.work/kind.kubeconfig
KUBARA_KCFG=.work/kubara-platform/.local/kind.kubeconfig
k()  { kubectl --kubeconfig "$KCFG" --context "kind-$CLUSTER" "$@" 2>/dev/null; }
kk() { kubectl --kubeconfig "$KUBARA_KCFG" --context "kind-$KUBARA_CLUSTER" "$@" 2>/dev/null; }
clusters=$(kind get clusters 2>/dev/null || true)
has_cluster() { printf '%s\n' "$clusters" | grep -x "$1" >/dev/null; }
next=""

row() { # <part> <state done|todo|human> <detail> <next command>
  if (( JSON )); then
    printf '{"part":"%s","state":"%s","detail":"%s","next":"%s"}\n' "$1" "$2" "$3" "$4"
  else
    printf '%-22s %-6s %s\n' "$1" "$2" "$3"
  fi
  [[ "$2" == "done" || -n "$next" ]] || next="$4"
}

(( JSON )) || printf '%-22s %-6s %s\n' PART STATE DETAIL

# 00 lab
if has_cluster "$CLUSTER" && [[ "$(k get ns gitops-kubernetes -o name)" == namespace/gitops-kubernetes ]]; then
  row 00-lab "done" "cluster $CLUSTER with namespace gitops-kubernetes" "00-lab/up.sh"
else row 00-lab todo "cluster $CLUSTER missing" "00-lab/up.sh"; fi

# 10 hello world
a=$(k -n gitops-kubernetes get deploy hello-world-deployment -o jsonpath='{.status.availableReplicas}')
if [[ "${a:-0}" -ge 1 ]]; then row 10-hello-world "done" "hello-world-deployment available" "10-hello-world/run.sh"
else row 10-hello-world todo "hello-world-deployment not available (needs 00)" "10-hello-world/run.sh"; fi

# 20 Docker hello world
img=$(k -n gitops-kubernetes get deploy first-cd-pipeline-deployment -o jsonpath='{.spec.template.spec.containers[0].image}')
a=$(k -n gitops-kubernetes get deploy first-cd-pipeline-deployment -o jsonpath='{.status.availableReplicas}')
if [[ "${a:-0}" -ge 1 && "$img" == "$APP_IMAGE" ]]; then row 20-docker-hello-world "done" "first-cd-pipeline-deployment runs $img" "20-docker-hello-world/run.sh"
else row 20-docker-hello-world todo "not deployed (needs 00)" "20-docker-hello-world/run.sh"; fi

# 30 kubara bootstrap
if has_cluster "$KUBARA_CLUSTER"; then
  apps=$(kk -n argocd get applications.argoproj.io -o jsonpath='{range .items[*]}{.status.sync.status}/{.status.health.status}{"\n"}{end}')
  total=$(printf '%s\n' "$apps" | grep -c . || true); good=$(printf '%s\n' "$apps" | grep -c '^Synced/Healthy$' || true)
  if [[ "$total" -gt 0 && "$total" == "$good" ]]; then row 30-kubara-bootstrap "done" "Argo CD: $good/$total applications Synced/Healthy" "30-kubara-bootstrap/run.sh check"
  else row 30-kubara-bootstrap todo "cluster $KUBARA_CLUSTER exists, Argo CD apps $good/$total Synced/Healthy" "30-kubara-bootstrap/run.sh"; fi
else
  if [[ -f .work/kubara-platform/config.yaml ]]; then prep="prepared (.work/kubara-platform)"; else prep="not prepared"; fi
  if ! command -v kubara >/dev/null 2>&1; then
    row 30-kubara-bootstrap todo "kubara not installed ($prep)" "brew tap kubara-io/tap && brew install kubara; then 30-kubara-bootstrap/run.sh"
  elif pgrep -x cloud-provider-kind >/dev/null 2>&1; then
    row 30-kubara-bootstrap todo "not bootstrapped ($prep); cloud-provider-kind is running" "30-kubara-bootstrap/run.sh"
  else
    row 30-kubara-bootstrap human "needs a human: sudo cloud-provider-kind in another terminal ($prep)" "ask a human to run: sudo cloud-provider-kind; then 30-kubara-bootstrap/run.sh"
  fi
fi

(( JSON )) || { echo; echo "next: ${next:-everything is done; 00-lab/down.sh removes it all (ask first)}"; }
exit 0
