#!/usr/bin/env bash
# Runs the chapter 15 examples in order, non-interactively. About 45-55 minutes from an empty machine.
#
#   ./run-all.sh              everything: 00 10 20 30 40 50 60 70
#   ./run-all.sh 10,30        selected parts (they need the parts before them; see ./status.sh)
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
    00) echo "00-lab/tools.sh"; echo "00-lab/up.sh" ;;
    10) echo "./01-argocd-bootstrap.sh"
        for s in 10-argocd/demo-1-tour.sh 10-argocd/demo-2-progressive-sync.sh 10-argocd/demo-3-sync-window.sh; do echo "$s"; done
        echo "10-argocd/demo-3-sync-window.sh off"; echo "10-argocd/demo-4-source-hydrator.sh"; echo "10-argocd/demo-5-rbac.sh" ;;
    20) echo "20-flux/setup-dev.sh"; echo "20-flux/setup-prod.sh"
        echo "20-flux/demo-1-artifactgenerator.sh"; echo "20-flux/demo-2-gitless.sh"; echo "20-flux/demo-3-helm-lifecycle.sh" ;;
    30) echo "./04-sveltos-register.sh"
        echo "30-sveltos/demo-1-labels.sh"; echo "30-sveltos/demo-2-templating-drift.sh"
        echo "30-sveltos/demo-3-cluster-promotion.sh start"; echo "30-sveltos/demo-3-cluster-promotion.sh approve"
        echo "30-sveltos/demo-4-events.sh"; echo "30-sveltos/demo-5-classifier.sh"; echo "30-sveltos/demo-6-mcp.sh" ;;
    40) echo "40-kargo/setup.sh"; echo "40-kargo/demo-1-promote.sh"; echo "40-kargo/demo-1-promote.sh approve"; echo "40-kargo/demo-1-promote.sh 6.9.4"; echo "40-kargo/demo-1-promote.sh reject"; echo "40-kargo/demo-1-promote.sh"; echo "40-kargo/demo-1-promote.sh approve" ;;
    50) echo "50-argocd-plus-sveltos/setup.sh"; echo "50-argocd-plus-sveltos/demo-1-cache.sh" ;;
    60) echo "60-openriti/setup.sh"; echo "60-openriti/demo-1-planes.sh"; echo "60-openriti/demo-2-deploy.sh"
        echo "60-openriti/demo-3-promote.sh"; echo "60-openriti/demo-3-promote.sh change"; echo "60-openriti/demo-3-promote.sh"; echo "60-openriti/demo-4-mcp.sh" ;;
    70) echo "70-mcp/setup.sh"; echo "70-mcp/check.sh" ;;
  esac
}
title() { case "$1" in 00) echo "00 lab";; 10) echo "10 Argo CD";; 20) echo "20 Flux";; 30) echo "30 Sveltos";;
  40) echo "40 Kargo + Argo CD";; 50) echo "50 Argo CD + Sveltos";; 60) echo "60 OpenRiti";; 70) echo "70 MCP";; esac; }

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
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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
