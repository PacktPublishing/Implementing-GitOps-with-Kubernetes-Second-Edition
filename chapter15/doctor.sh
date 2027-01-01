#!/usr/bin/env bash
# Preflight checks for the chapter 15 examples. Safe to run any time; changes nothing.
#   ./doctor.sh          human-readable
#   ./doctor.sh --json   one JSON object per check (for coding agents and CI)
# Exit code: 0 = no FAIL, 1 = at least one FAIL.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
FAILS=0

report() { # <status PASS|WARN|FAIL> <check> <detail> [<fix>]
  [[ "$1" == "FAIL" ]] && FAILS=$((FAILS + 1))
  if (( JSON )); then
    printf '{"status":"%s","check":"%s","detail":"%s","fix":"%s"}\n' "$1" "$2" "${3//\"/\'}" "${4:-}"
  else
    case "$1" in PASS) c='\033[1;32m';; WARN) c='\033[1;33m';; *) c='\033[1;31m';; esac
    printf "${c}%-4s\033[0m %-24s %s%s\n" "$1" "$2" "$3" "${4:+  -> $4}"
  fi
}

tool() { # <name> <version command> <fix>
  if command -v "$1" >/dev/null 2>&1; then
    report PASS "tool $1" "$(eval "$2" 2>/dev/null | head -1 | cut -c1-60)"
  else
    report FAIL "tool $1" "not found" "$3"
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

if command -v yq >/dev/null && ! grep -q "mikefarah" <<<"$(yq --version 2>/dev/null)"; then
  report FAIL "yq flavour" "not mikefarah/yq v4" "brew install yq"
fi

# shellcheck source=00-lab/cli-pins.sh
source 00-lab/cli-pins.sh
missing=""; stale=""
while read -r b v; do
  if [[ ! -x ".bin/$b" ]]; then missing="$missing $b"
  elif [[ "$(cli_installed .bin "$b")" != "$v" ]]; then stale="$stale $b(${v})"; fi
done < <(cli_pins)
if [[ -n "$missing" ]]; then report WARN "engine CLIs" "missing in .bin:$missing" "run 00-lab/tools.sh (downloads them, nothing system-wide)"
elif [[ -n "$stale" ]]; then report WARN "engine CLIs" "not at the pinned version:$stale" "run 00-lab/tools.sh (replaces them, checksum-verified)"
else report PASS "engine CLIs" "in .bin, at the versions pinned in versions.env"; fi

if docker info >/dev/null 2>&1; then
  mem=$(docker info --format '{{.MemTotal}}' 2>/dev/null); gb=$(( ${mem:-0} / 1024 / 1024 / 1024 ))
  if (( gb >= 14 )); then report PASS "docker memory" "${gb} GiB"
  elif (( gb >= 10 )); then report WARN "docker memory" "${gb} GiB (12+ for the full lab)" "raise the limit in Docker Desktop settings"
  else report FAIL "docker memory" "${gb} GiB" "assign at least 12 GiB to Docker"; fi
  lab=$(docker ps -a --format '{{.Names}}' 2>/dev/null | grep -x gitea || true)
  ours=$(kind get clusters 2>/dev/null | grep -xE 'hub|dev|prod' | tr '\n' ' ')
  others=$(kind get clusters 2>/dev/null | grep -vxE 'hub|dev|prod|classic' | tr '\n' ' ')
  if [[ -n "$ours" && -z "$lab" ]]; then
    report FAIL "kind cluster names" "clusters named $ours exist but no lab Gitea" "they are not from this lab; the lab needs the names hub, dev and prod. Ask the owner"
  elif [[ -n "$ours" ]]; then
    report PASS "lab clusters" "$ours(already up; up.sh is idempotent)"
  fi
  [[ -n "$others" ]] && report WARN "other kind clusters" "$others" "they share Docker memory; stopping them is the owner's decision"
else
  report FAIL "docker daemon" "not reachable" "start Docker Desktop"
fi

# Ports the lab maps to 127.0.0.1 / 0.0.0.0. In use by our own containers is fine.
for p in 3000 5001 8080 8081 8082 9080 9081; do
  if lsof -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
    owner=$(docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep -E ":$p->" | awk '{print $1}' | head -1)
    case "$owner" in
      gitea|kind-registry|hub-control-plane|dev-control-plane|prod-control-plane) report PASS "port $p" "used by the lab ($owner)";;
      *) report FAIL "port $p" "in use by another process" "free it; the port is fixed in 00-lab/kind/*.yaml and up.sh";;
    esac
  else
    report PASS "port $p" "free"
  fi
done

case "$(bash -c 'echo $BASH_VERSION')" in
  3.*|4.*|5.*) report PASS "bash" "$(bash -c 'echo $BASH_VERSION')";;
  *) report FAIL "bash" "unexpected version";;
esac

(( JSON )) || { echo; (( FAILS )) && echo "$FAILS check(s) failed." || echo "Ready. Next: ./status.sh, then ./run-all.sh (or 00-lab/tools.sh && 00-lab/up.sh)"; }
(( FAILS == 0 ))
