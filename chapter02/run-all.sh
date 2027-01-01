#!/usr/bin/env bash
# Runs the chapter 2 examples in order, non-interactively. About 3 minutes for 00-20,
# plus 10-20 minutes for 30.
#
#   ./run-all.sh              everything: 00 10 20 30
#   ./run-all.sh 10,20        selected parts (they need the parts before them; see ./status.sh)
#   ./run-all.sh 00-20        a range of parts (everything that needs no human)
#   ./run-all.sh --list       the commands each part runs, without running them
#
# Part 30 needs `sudo cloud-provider-kind` in another terminal (a human step).
# If it is not running, 30 stops with exit code 2 and run-all.sh exits with 2.
# `30-kubara-bootstrap/run.sh prepare` does everything before the bootstrap without it.
# Every step script is idempotent, so re-running a part is safe. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")"
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }

PARTS="00 10 20 30"
cmds() {
  case "$1" in
    00) echo "00-lab/up.sh" ;;
    10) echo "10-hello-world/run.sh" ;;
    20) echo "20-docker-hello-world/run.sh" ;;
    30) echo "30-kubara-bootstrap/run.sh" ;;
  esac
}
title() { case "$1" in 00) echo "00 lab (kind cluster ch02-examples)";; 10) echo "10 hello world (nginxdemos/hello)";;
  20) echo "20 Docker hello world (Flask image in kind)";; 30) echo "30 kubara bootstrap --local (needs cloud-provider-kind)";; esac; }

selected() { # "00,10-30" -> "00 10 20 30"
  local part a b p x out=""
  for part in $(echo "$1" | tr ',' ' '); do
    case "$part" in *-*) a="${part%-*}"; b="${part#*-}" ;; *) a="$part"; b="$part" ;; esac
    for x in "$a" "$b"; do [[ " $PARTS " == *" $x "* ]] || die "parts are: $PARTS (got: $part)"; done
    for p in $PARTS; do (( 10#$p >= 10#$a && 10#$p <= 10#$b )) && out="$out $p"; done
  done
  printf '%s\n' $out | sort -u | tr '\n' ' '
}

LIST=0 WANT="$PARTS"
for arg in "$@"; do
  case "$arg" in
    --list) LIST=1 ;;
    -h|--help) awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    [0-9]*) WANT=$(selected "$arg") ;;
    *) die "unknown argument: $arg (see ./run-all.sh --help)" ;;
  esac
done

for p in $WANT; do
  step "$(title "$p")"
  while IFS= read -r c; do
    if (( LIST )); then echo "  $c"; continue; fi
    printf '\033[1;36m$ %s\033[0m\n' "$c"
    rc=0
    # shellcheck disable=SC2086
    $c </dev/null || rc=$?
    if (( rc == 2 )) && [[ "$p" == 30 ]]; then
      step "stopped: 30 needs a human (sudo cloud-provider-kind)"; ./status.sh; exit 2
    fi
    (( rc == 0 )) || die "$c failed (exit $rc)"
  done < <(cmds "$p")
done
(( LIST )) || { step "done"; ./status.sh; }
