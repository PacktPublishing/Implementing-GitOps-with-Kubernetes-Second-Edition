#!/usr/bin/env bash
# Preflight checks for the chapter 14 examples. Safe to run any time; changes nothing.
#   ./doctor.sh          human-readable
#   ./doctor.sh --json   one JSON object per check (for coding agents and CI)
# Exit code: 0 = no FAIL, 1 = at least one FAIL.
set -uo pipefail
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
FAILS=0

report() { # <status PASS|WARN|FAIL> <check> <detail> [<fix>]
  [[ "$1" == "FAIL" ]] && FAILS=$((FAILS + 1))
  if (( JSON )); then
    printf '{"status":"%s","check":"%s","detail":"%s","fix":"%s"}\n' "$1" "$2" "${3//\"/\'}" "${4:-}"
  else
    case "$1" in PASS) c='\033[1;32m';; WARN) c='\033[1;33m';; *) c='\033[1;31m';; esac
    printf "${c}%-4s\033[0m %-26s %s%s\n" "$1" "$2" "$3" "${4:+  -> $4}"
  fi
}

tool() { # <name> <version command> <fix>
  if command -v "$1" >/dev/null 2>&1; then
    report PASS "tool $1" "$(eval "$2" 2>/dev/null | head -1 | cut -c1-60)"
  else
    report FAIL "tool $1" "not found" "$3"
  fi
}

tool docker   "docker --version"                "install Docker Desktop"
tool kind     "kind version"                    "brew install kind"
tool kubectl  "kubectl version --client | head -1" "brew install kubectl"
tool helm     "helm version --short"            "brew install helm"
tool git      "git --version"                   "install git"
tool curl     "curl --version"                  "install curl"
tool yq       "yq --version"                    "brew install yq (mikefarah v4)"
tool kubara   "kubara --version"                "brew install kubara-io/tap/kubara"
tool cloud-provider-kind "echo installed"       "brew install cloud-provider-kind"

if command -v yq >/dev/null && ! yq --version 2>/dev/null | grep -q "mikefarah"; then
  report FAIL "yq flavour" "not mikefarah/yq v4" "brew install yq"
fi

if docker info >/dev/null 2>&1; then
  mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null); gb=$(( ${mem:-0} / 1024 / 1024 / 1024 ))
  if (( gb >= 14 )); then report PASS "docker memory" "${gb} GiB"
  elif (( gb >= 11 )); then report WARN "docker memory" "${gb} GiB (12+ needed, 16 comfortable)" "raise the limit in Docker Desktop settings"
  else report FAIL "docker memory" "${gb} GiB" "assign at least 12 GiB to Docker"; fi
  others=$(kind get clusters 2>/dev/null | grep -vx "${CH14_HUB:-ch14-hub}" | tr '\n' ' ')
  [[ -n "$others" ]] && report WARN "other kind clusters" "$others" "they share Docker memory; stopping them is the owner's decision"
else
  report FAIL "docker daemon" "not reachable" "start Docker Desktop"
fi

if pgrep -x cloud-provider-kind >/dev/null 2>&1; then
  report PASS "cloud-provider-kind" "running"
else
  report WARN "cloud-provider-kind" "not running (needed by 00-local-hub/setup.sh)" "a human runs: sudo cloud-provider-kind"
fi

if lsof -iTCP:"${CH14_GITEA_PORT:-3000}" -sTCP:LISTEN >/dev/null 2>&1 && ! docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "${CH14_GITEA_NAME:-ch14-gitea}"; then
  report FAIL "port ${CH14_GITEA_PORT:-3000}" "in use by another process" "free it or set CH14_GITEA_PORT"
else
  report PASS "port ${CH14_GITEA_PORT:-3000}" "free or used by ch14-gitea"
fi

case "$(bash -c 'echo $BASH_VERSION')" in
  3.*|4.*|5.*) report PASS "bash" "$(bash -c 'echo $BASH_VERSION')";;
  *) report FAIL "bash" "unexpected version";;
esac

(( JSON )) || { echo; (( FAILS )) && echo "$FAILS check(s) failed." || echo "Ready. Next: 00-local-hub/setup.sh (or ./run-all.sh)"; }
(( FAILS == 0 ))
