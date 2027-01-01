#!/usr/bin/env bash
# Runs the chapter 11 examples in order, non-interactively. About 25 minutes with cached images (22.5 measured).
#
#   ./run-all.sh              everything: 00 1 2 3 4 5 6 7
#   ./run-all.sh 1,4          selected parts (they need 00; see ./status.sh)
#   ./run-all.sh 3-5          a range of parts
#   ./run-all.sh --list       the commands each part runs, without running them
#   ./run-all.sh validate     offline checks only (no cluster): promtool, kustomize, helm template, kubara generate
#
# Every step script is idempotent, so re-running a part is safe. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")"
export DEMO_PAUSE=0
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mx\033[0m %s\n' "$*" >&2; exit 1; }

PARTS="0 1 2 3 4 5 6 7"
cmds() {
  case "$1" in
    0) echo "00-lab/up.sh" ;;
    1) echo "example-1-blackbox-exporter/run.sh" ;;
    2) echo "example-2-demo-shop/run.sh"; echo "example-2-demo-shop/promotion-gate/run.sh" ;;
    3) echo "example-3-dora-metrics/run.sh" ;;
    4) echo "example-4-export-grafana-dashboard/run.sh" ;;
    5) echo "example-5-add-otel-to-gitops-workflow/run.sh"; echo "example-5-add-otel-to-gitops-workflow/run.sh collector-cr" ;;
    6) echo "example-6-grafana-dashboard-hub-and-spoke-1/run.sh" ;;
    7) echo "example-7-alerts/run.sh" ;;
    validate) echo "00-lab/validate.sh" ;;
  esac
}
title() { case "$1" in 0) echo "00 lab";; 1) echo "Example 1: Blackbox Exporter probe and alert";;
  2) echo "Example 2: SLO as PrometheusRule (demo shop) and the error budget gate";; 3) echo "Example 3: DORA metrics from Argo CD";;
  4) echo "Example 4: Grafana dashboard as code";; 5) echo "Example 5: OTel, Tempo and a kubara catalog";;
  6) echo "Example 6: dashboard to hub and spoke-1";; 7) echo "Example 7: alert rules for Argo CD";;
  validate) echo "Offline validation";; esac; }

selected() { # "1,3-5" -> "1 3 4 5"; "00" means 0
  local part a b p x out=""
  for part in $(echo "$1" | tr ',' ' '); do
    case "$part" in *-*) a="${part%-*}"; b="${part#*-}" ;; *) a="$part"; b="$part" ;; esac
    a=$((10#$a)); b=$((10#$b))
    for x in "$a" "$b"; do [[ " $PARTS " == *" $x "* ]] || die "parts are: 00 1 2 3 4 5 6 7 (got: $part)"; done
    for p in $PARTS; do (( p >= a && p <= b )) && out="$out $p"; done
  done
  printf '%s\n' $out | sort -un | tr '\n' ' '
}

LIST=0 WANT="" SEL=""
for arg in "$@"; do
  case "$arg" in
    --list) LIST=1 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    validate) WANT=validate ;;
    [0-9]*) SEL="${SEL:+$SEL,}$arg" ;;   # "00 1 5" works like "0,1,5"
    *) die "unknown argument: $arg (see ./run-all.sh --help)" ;;
  esac
done
[[ -n "$SEL" && -n "$WANT" ]] && die "use either validate or part numbers"
[[ -n "$SEL" ]] && WANT=$(selected "$SEL")
[[ -n "$WANT" ]] || WANT="$PARTS"

for p in $WANT; do
  step "$(title "$p")"
  while IFS= read -r c; do
    if (( LIST )); then echo "  $c"; continue; fi
    printf '\033[1;36m$ %s\033[0m\n' "$c"
    # shellcheck disable=SC2086
    $c </dev/null
  done < <(cmds "$p")
done
(( LIST )) || [[ "$WANT" == validate ]] || { step "done"; ./status.sh; }
