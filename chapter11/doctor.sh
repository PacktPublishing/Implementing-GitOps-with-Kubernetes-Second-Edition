#!/usr/bin/env bash
# Preflight checks for the chapter 11 examples. Safe to run any time; changes nothing.
#   ./doctor.sh          human-readable
#   ./doctor.sh --json   one JSON object per check (for coding agents and CI)
# Exit code: 0 = no FAIL, 1 = at least one FAIL.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
FAILS=0

report() { # <status PASS|WARN|FAIL> <check> <detail> [<fix>]
  [[ "$1" == "FAIL" ]] && FAILS=$((FAILS + 1))
  if (( JSON )); then
    printf '{"status":"%s","check":"%s","detail":"%s","fix":"%s"}\n' "$1" "$2" "${3//\"/\'}" "${4:-}"
  else
    case "$1" in PASS) c='\033[1;32m';; WARN) c='\033[1;33m';; *) c='\033[1;31m';; esac
    printf "${c}%-4s\033[0m %-22s %s%s\n" "$1" "$2" "$3" "${4:+  -> $4}"
  fi
}

tool() { # <name> <version command> <fix> [WARN]
  if command -v "$1" >/dev/null 2>&1; then
    report PASS "tool $1" "$(eval "$2" 2>/dev/null | head -1 | cut -c1-60)"
  else
    report "${4:-FAIL}" "tool $1" "not found" "$3"
  fi
}

tool docker  "docker --version"                   "install Docker Desktop"
tool kind    "kind version"                       "brew install kind"
tool kubectl "kubectl version --client | head -1" "brew install kubectl"
tool helm    "helm version --short"               "brew install helm (v3.18+ or v4)"
tool git     "git --version"                      "install git"
tool curl    "curl --version"                     "install curl"
tool jq      "jq --version"                       "brew install jq"
tool yq      "yq --version"                       "brew install yq (mikefarah v4)"
tool kubara  "kubara --version"                   "optional: only example 5 'kubara generate' uses it" WARN

if command -v yq >/dev/null && ! yq --version 2>/dev/null | grep -q "mikefarah"; then
  report FAIL "yq flavour" "not mikefarah/yq v4" "brew install yq"
fi

if docker info >/dev/null 2>&1; then
  mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null); gb=$(( ${mem:-0} / 1024 / 1024 / 1024 ))
  if (( gb >= 10 )); then report PASS "docker memory" "${gb} GiB"
  elif (( gb >= 8 )); then report WARN "docker memory" "${gb} GiB (the lab with the demo shop uses about 6-7 GiB)" "raise the limit in Docker Desktop"
  else report FAIL "docker memory" "${gb} GiB" "assign at least 8 GiB to Docker"; fi
  ours=$(kind get clusters 2>/dev/null | grep -xE 'ch11|ch11-spoke' | tr '\n' ' ')
  others=$(kind get clusters 2>/dev/null | grep -vxE 'ch11|ch11-spoke' | tr '\n' ' ')
  gitea=$(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -x ch11-gitea || true)
  if [[ -n "$ours" && -z "$gitea" ]]; then
    report WARN "lab clusters" "${ours}exist, but no ch11-gitea container" "run 00-lab/up.sh (idempotent) or 00-lab/down.sh"
  elif [[ -n "$ours" ]]; then
    report PASS "lab clusters" "${ours}(already up; up.sh is idempotent)"
  fi
  [[ -n "$others" ]] && report WARN "other kind clusters" "$others" "not part of this lab; they share Docker memory. Leave them alone"
else
  report FAIL "docker daemon" "not reachable" "start Docker Desktop"
fi

# Ports on 127.0.0.1. In use by our own containers is fine.
for p in 18600 18601 18602 18603 18604 18605 18606; do
  if lsof -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
    owner=$(docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep -E ":$p->" | awk '{print $1}' | head -1)
    case "$owner" in
      ch11-gitea|ch11-control-plane|ch11-spoke-control-plane) report PASS "port $p" "used by the lab ($owner)";;
      *) report FAIL "port $p" "in use by another process" "free it; the ports are fixed in 00-lab/kind/*.yaml and 00-lab/lib.sh";;
    esac
  else
    report PASS "port $p" "free"
  fi
done

if curl -fsS -o /dev/null -m 5 https://prometheus-community.github.io/helm-charts/index.yaml 2>/dev/null; then
  report PASS "internet" "Helm repositories reachable"
else
  report FAIL "internet" "Helm repositories not reachable" "the lab downloads charts and images"
fi
# Example 1 probes https://example.com (should answer) and https://broken.example.invalid (fails by design).
if curl -fsS -o /dev/null -m 5 https://example.com 2>/dev/null; then
  report PASS "probe target" "https://example.com answers"
else
  report WARN "probe target" "https://example.com does not answer" "example 1 then shows probe_success 0 for both targets; the in-cluster probe still checks the chain"
fi

case "$(bash -c 'echo $BASH_VERSION')" in
  3.*|4.*|5.*) report PASS "bash" "$(bash -c 'echo $BASH_VERSION')";;
  *) report FAIL "bash" "unexpected version";;
esac

(( JSON )) || { echo; (( FAILS )) && echo "$FAILS check(s) failed." || echo "Ready. Next: ./status.sh, then ./run-all.sh (or 00-lab/up.sh)"; }
(( FAILS == 0 ))
