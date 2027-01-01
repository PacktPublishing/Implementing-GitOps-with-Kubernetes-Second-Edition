#!/usr/bin/env bash
# Preflight checks for the chapter 5 examples. Safe to run any time; changes nothing.
#   ./doctor.sh          human-readable
#   ./doctor.sh --json   one JSON object per check (for coding agents and CI)
# Exit code: 0 = no FAIL, 1 = at least one FAIL.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
FAILS=0
# shellcheck source=00-lab/versions.env
source 00-lab/versions.env

report() { # <status PASS|WARN|FAIL> <check> <detail> [<fix>]
  [[ "$1" == "FAIL" ]] && FAILS=$((FAILS + 1))
  if (( JSON )); then
    printf '{"status":"%s","check":"%s","detail":"%s","fix":"%s"}\n' "$1" "$2" "${3//\"/\'}" "${4:-}"
  else
    case "$1" in PASS) c='\033[1;32m';; WARN) c='\033[1;33m';; *) c='\033[1;31m';; esac
    printf "${c}%-4s\033[0m %-24s %s%s\n" "$1" "$2" "$3" "${4:+  -> $4}"
  fi
}

tool() { # <name> <version command> <fix> [WARN]
  if command -v "$1" >/dev/null 2>&1; then
    report PASS "tool $1" "$(eval "$2" 2>/dev/null | head -1 | cut -c1-60)"
  else
    report "${4:-FAIL}" "tool $1" "not found" "$3"
  fi
}

tool docker   "docker --version"                   "install Docker Desktop"
tool kind     "kind version"                       "brew install kind"
tool kubectl  "kubectl version --client | head -1" "brew install kubectl"
tool helm     "helm version --short"               "brew install helm (v3.18+ or v4)"
tool git      "git --version"                      "install git"
tool curl     "curl --version"                     "install curl"
tool jq       "jq --version"                       "brew install jq"
tool yq       "yq --version"                       "brew install yq (mikefarah v4)"
tool vcluster "vcluster version"                   "brew install loft-sh/tap/vcluster (only part 60)" WARN

if command -v yq >/dev/null && ! yq --version 2>/dev/null | grep -q "mikefarah"; then
  report FAIL "yq flavour" "not mikefarah/yq v4" "brew install yq"
fi

chart=$(yq '.dependencies[0].version' chapter-5-building-a-service-catalog-for-kubernetes/system/argocd/Chart.yaml 2>/dev/null)
if [[ "$chart" == "$ARGOCD_CHART_VERSION" ]]; then report PASS "argo-cd chart pin" "$chart in versions.env and system/argocd/Chart.yaml"
else report FAIL "argo-cd chart pin" "versions.env $ARGOCD_CHART_VERSION, system/argocd/Chart.yaml $chart" "use the same version in both (Argo CD later manages itself)"; fi

if docker info >/dev/null 2>&1; then
  mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null); gb=$(( ${mem:-0} / 1024 / 1024 / 1024 ))
  if (( gb >= 8 )); then report PASS "docker memory" "${gb} GiB"
  else report WARN "docker memory" "${gb} GiB (8+ recommended)" "raise the limit in Docker Desktop settings"; fi
  arch=$(docker info --format '{{.Architecture}}' 2>/dev/null)
  case "$arch" in
    *) report PASS "cpu architecture" "$arch (up.sh builds the lab image simple-webapp for it)";;
  esac
  ours=$(kind get clusters 2>/dev/null | grep -xE 'ch05|ch05-prod' | tr '\n' ' ')
  gitea=$(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -x ch05-gitea || true)
  if [[ -n "$ours" && -z "$gitea" ]]; then
    report FAIL "kind cluster names" "clusters $ours exist but no ch05-gitea" "they may not be from this lab; ask the owner before you touch them"
  elif [[ -n "$ours" ]]; then
    report PASS "lab clusters" "$ours(already up; up.sh is idempotent)"
  fi
  others=$(kind get clusters 2>/dev/null | grep -vxE 'ch05|ch05-prod' | tr '\n' ' ')
  [[ -n "$others" ]] && report WARN "other kind clusters" "$others" "not part of this lab: leave them alone; they share Docker memory"
else
  report FAIL "docker daemon" "not reachable" "start Docker Desktop"
fi

# Host ports of the lab (all on 127.0.0.1). In use by our own containers is fine.
for p in 18530 18543 18550 18580; do
  if lsof -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
    owner=$(docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep -E ":$p->" | awk '{print $1}' | head -1)
    case "$owner" in
      ch05-gitea|ch05-registry|ch05-control-plane) report PASS "port $p" "used by the lab ($owner)";;
      *) report FAIL "port $p" "in use by another process" "free it; the ports are fixed in 00-lab/kind/ch05.yaml and 00-lab/lib.sh; 18550 is also in the example image names";;
    esac
  else
    report PASS "port $p" "free"
  fi
done

if curl -fsS -m 10 -o /dev/null https://ghcr.io/v2/ 2>/dev/null || curl -s -m 10 -o /dev/null -w '%{http_code}' https://ghcr.io/v2/ | grep -q 401; then
  report PASS "internet" "ghcr.io reachable (upstream images and OCI charts)"
else
  report FAIL "internet" "ghcr.io not reachable" "the lab pulls images and Helm charts from the internet"
fi

(( JSON )) || { echo; (( FAILS )) && echo "$FAILS check(s) failed." || echo "Ready. Next: ./status.sh, then ./run-all.sh (or 00-lab/up.sh)"; }
(( FAILS == 0 ))
