#!/usr/bin/env bash
# Preflight checks for the chapter 2 examples. Safe to run any time; changes nothing.
#   ./doctor.sh          human-readable
#   ./doctor.sh --json   one JSON object per check (for coding agents and CI)
# Exit code: 0 = no FAIL, 1 = at least one FAIL.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
# shellcheck source=00-lab/versions.env
source 00-lab/versions.env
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
tool curl    "curl --version"                     "install curl"
tool helm    "helm version --short"               "brew install helm (30; the book lists it as a kubara prerequisite)" WARN
tool yq      "yq --version"                       "brew install yq (mikefarah v4; 30)" WARN
tool git     "git --version"                      "install git (30)" WARN
tool openssl "openssl version"                    "install openssl (30 generates lab passwords)" WARN
tool cloud-provider-kind "echo on PATH"           "go install sigs.k8s.io/cloud-provider-kind@latest or brew install cloud-provider-kind (30 only)" WARN

# kubara: the upstream release, at least the tested version from versions.env (30 only).
KUBARA_FIX="brew tap kubara-io/tap && brew install kubara (or the install script from https://docs.kubara.io)"
if command -v kubara >/dev/null 2>&1; then
  kv=$(kubara --version 2>/dev/null | sed -nE 's/.*v([0-9][0-9.]*).*/\1/p' | head -1)
  if [[ -z "$kv" ]]; then report WARN "kubara" "version unknown" "$KUBARA_FIX"
  elif [[ "$kv" == "$KUBARA_VERSION" ]]; then report PASS "kubara" "v$kv (tested version)"
  elif awk -v a="$kv" -v b="$KUBARA_VERSION" 'BEGIN { n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
         for (i = 1; i <= n; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 } exit 0 }'; then
    report PASS "kubara" "v$kv (newer than the tested v$KUBARA_VERSION; flags may differ, see https://docs.kubara.io)"
  else report WARN "kubara" "v$kv is older than the tested v$KUBARA_VERSION (30 needs v$KUBARA_VERSION+)" "brew upgrade kubara"; fi
else
  report WARN "kubara" "not found (30 only; tested v$KUBARA_VERSION)" "$KUBARA_FIX"
fi

if command -v yq >/dev/null && ! yq --version 2>/dev/null | grep "mikefarah" >/dev/null; then
  report WARN "yq flavour" "not mikefarah/yq v4" "brew install yq"
fi

# Human-only step for example 30.
if pgrep -x cloud-provider-kind >/dev/null 2>&1; then
  report PASS "cloud-provider-kind" "running (needed for 30)"
else
  report WARN "cloud-provider-kind" "not running; only 30-kubara-bootstrap needs it" "a human runs: sudo cloud-provider-kind (in a separate terminal; agents can't)"
fi

if docker info >/dev/null 2>&1; then
  mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null); gb=$(( ${mem:-0} / 1024 / 1024 / 1024 ))
  if (( gb >= 8 )); then report PASS "docker memory" "${gb} GiB"
  elif (( gb >= 4 )); then report WARN "docker memory" "${gb} GiB (8+ for the kubara bootstrap in 30)" "raise the limit in Docker Desktop settings"
  else report FAIL "docker memory" "${gb} GiB" "assign at least 4 GiB to Docker"; fi
  all=$(kind get clusters 2>/dev/null || true)
  ours=$(printf '%s\n' "$all" | grep '^ch02' | tr '\n' ' ')
  others=$(printf '%s\n' "$all" | grep -v '^ch02' | grep . | tr '\n' ' ')
  [[ -n "$ours" ]] && report PASS "chapter 2 clusters" "$ours(scripts are idempotent and reuse them)"
  [[ -n "$others" ]] && report WARN "other kind clusters" "$others" "not ours: never stop or delete them; they share Docker memory"
else
  report FAIL "docker daemon" "not reachable" "start Docker Desktop"
fi

# Host ports the scripts use (all on 127.0.0.1). In use by our own Gitea or a port-forward we started is fine.
for p in $PORT_HELLO $PORT_FLASK $PORT_FLASK_DOCKER $PORT_GITEA $PORT_ARGOCD; do
  if lsof -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
    owner=$(docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep -E ":$p->" | awk '{print $1}' | head -1)
    pf=$(grep -l . .work/pf-*.pid 2>/dev/null | head -1)
    case "$owner" in
      ch02*) report PASS "port $p" "used by $owner";;
      *) if [[ -n "$pf" ]]; then report WARN "port $p" "in use (a port-forward from .work/pf-*.pid?)" "00-lab/down.sh stops them, or kill \$(cat .work/pf-<name>.pid)"
         else report FAIL "port $p" "in use by another process" "free it, or change the port in 00-lab/versions.env"; fi;;
    esac
  else
    report PASS "port $p" "free"
  fi
done

case "$(bash -c 'echo $BASH_VERSION')" in
  3.*|4.*|5.*) report PASS "bash" "$(bash -c 'echo $BASH_VERSION')";;
  *) report FAIL "bash" "unexpected version";;
esac

(( JSON )) || { echo; (( FAILS )) && echo "$FAILS check(s) failed." || echo "Ready. Next: ./status.sh, then ./run-all.sh (or 00-lab/up.sh)"; }
(( FAILS == 0 ))
