#!/usr/bin/env bash
# Runs the chapter 5 examples in order, non-interactively. About 7 minutes with warm image caches, 15-30 minutes on a first run.
#
#   ./run-all.sh              everything: 00 10 20 30 40 50 60 70
#   ./run-all.sh 10,40        selected parts (they need 00; 60 needs 50; 70 needs 60; see ./status.sh)
#   ./run-all.sh 20-40        a range of parts
#   ./run-all.sh --list       the commands each part runs, without running them
#
# Every step script is idempotent, so re-running a part is safe. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")"
export DEMO_PAUSE=0
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }

PARTS="00 10 20 30 40 50 60 70"
cmds() {
  case "$1" in
    00) echo "00-lab/up.sh" ;;
    10) echo "chapter-5-effective-git-repository-strategies/run.sh" ;;
    20) echo "chapter-5-the-app-of-apps-approach/run.sh" ;;
    30) echo "chapter-5-scale-with-applicationset-generators/run.sh" ;;
    40) echo "chapter-5-native-multitenancy-with-argo-cd/run.sh" ;;
    50) echo "chapter-5-building-a-service-catalog-for-kubernetes/run.sh validate"
        echo "chapter-5-building-a-service-catalog-for-kubernetes/run.sh" ;;
    60) echo "chapter-5-multitenancy-with-vcluster-and-argo-cd/run.sh" ;;
    70) echo "chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/run.sh argocd" ;;
  esac
}
title() { case "$1" in 00) echo "00 lab";; 10) echo "10 Git repository strategies";; 20) echo "20 App of apps";;
  30) echo "30 ApplicationSet generators";; 40) echo "40 Native multitenancy";; 50) echo "50 Service catalog";;
  60) echo "60 vCluster multitenancy";; 70) echo "70 Virtual service catalog (vKSC)";; esac; }

selected() { # "10,30-50" -> "10 30 40 50"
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
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    [0-9]*) WANT=$(selected "$arg") ;;
    *) die "unknown argument: $arg (see ./run-all.sh --help)" ;;
  esac
done

for p in $WANT; do
  step "$(title "$p")"
  while IFS= read -r c; do
    if (( LIST )); then echo "  $c"; continue; fi
    printf '\033[1;36m$ %s\033[0m\n' "$c"
    # shellcheck disable=SC2086
    $c </dev/null
  done < <(cmds "$p")
done
(( LIST )) || { step "done"; ./status.sh; }
