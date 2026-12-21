#!/usr/bin/env bash
# Runs every example in order, from an empty machine to the end-to-end case.
# Start `sudo cloud-provider-kind` in a second terminal first. Takes about 1.5-2 hours,
# most of it image pulls and CPU inference.
#
#   ./run-all.sh                       everything, against the local hub
#   ./run-all.sh --dry-run             no cluster, no push: the manifests of 00-07
#   ./run-all.sh --dry-run 03          only the manifests of 03
#   ./run-all.sh --dry-run 00,01       the manifests of 00 and 01
#   ./run-all.sh --dry-run 00-05       the manifests of 00 to 05 (also: 02,04-06)
#
# A dry run makes the same commits in a fresh repository (.work/dry-run/platform) and writes
# what Argo CD would apply to .work/manifests/<example>/<step>/. Examples build on each other,
# so it always replays 00 up to the last selected example, but writes manifests only for the
# selected ones. Needs kubara, helm, yq, git, kubectl (for `kubectl kustomize`), and internet
# access for the Helm charts. Takes a few minutes.
set -euo pipefail
cd "$(dirname "$0")"
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

DRY=0 SELECTION=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    [0-9]*) SELECTION="$1" ;;
    *) die "unknown argument: $1 (see ./run-all.sh --help)" ;;
  esac
  shift
done
[[ -z "$SELECTION" || "$DRY" == "1" ]] || die "a selection of examples works with --dry-run only; to resume a real run, see ./status.sh"

# selected "00,02-04" -> "00 02 03 04"
selected() {
  local part a b i out="" IFS=,
  for part in $1; do
    case "$part" in *-*) a="${part%-*}"; b="${part#*-}" ;; *) a="$part"; b="$part" ;; esac
    for i in "$a" "$b"; do
      case "$i" in 0[0-7]|[0-7]) ;; *) die "examples are 00 to 07, got: $part" ;; esac
    done
    a=$((10#$a)); b=$((10#$b))
    (( a <= b )) || die "range must go up, got: $part"
    for (( i = a; i <= b; i++ )); do out="$out $(printf '%02d' "$i")"; done
  done
  printf '%s\n' $out | sort -u | tr '\n' ' '
}

run_example() {
  case "$1" in
    00) step "00 local hub$2";              00-local-hub/setup.sh ;;
    01) step "01 engine contract$2";        for s in 01-engine-contract/[1-4]-*.sh; do "$s"; done ;;
    02) step "02 GPUs and quotas$2";        for s in 02-gpu-sharing-and-quotas/[1-3]-*.sh; do "$s"; done
                                            02-gpu-sharing-and-quotas/render-gpu-operator.sh time-slicing | tail -20 ;;
    03) step "03 inference as a service$2"; 03-inference-as-a-service/1-deploy-model-endpoints.sh
                                            03-inference-as-a-service/2-new-model-in-dev.sh
                                            03-inference-as-a-service/3-promote.sh dev staging
                                            03-inference-as-a-service/3-promote.sh staging prod
                                            03-inference-as-a-service/4-tag-drift-and-revert.sh ;;
    04) step "04 model gateway$2";          for s in 04-model-gateway-data-classes/[1-2]-*.sh; do "$s"; done ;;
    05) step "05 agent runtime$2";          for s in 05-agent-runtime-kagent/[1-4]-*.sh; do "$s"; done ;;
    06) step "06 software factory$2";       for s in 06-software-factory/[1-2]-*.sh; do "$s"; done ;;
    07) step "07 end to end$2";             07-end-to-end-two-data-classes/run.sh ;;
  esac
}

if [[ "$DRY" == "0" ]]; then
  for ex in 00 01 02 03 04 05 06 07; do run_example "$ex" ""; done
  step "done"
  exit 0
fi

# --- Dry run -------------------------------------------------------------------
export CH14_DRY_RUN=1
WANT=$(selected "${SELECTION:-00-07}")
LAST=$(printf '%s\n' $WANT | tail -1)
# Start from an empty repository, so the manifests match a fresh run. Only the manifests of
# the selected examples are replaced; others from an earlier dry run stay.
rm -rf .work/dry-run/platform
for ex in $WANT; do rm -rf ".work/manifests/$(basename "$ex"-*/)"; done
for ex in 00 01 02 03 04 05 06 07; do
  if [[ " $WANT " == *" $ex "* ]]; then
    export CH14_NO_EXPORT=0; run_example "$ex" " (dry run)"
  else
    export CH14_NO_EXPORT=1; run_example "$ex" " (dry run, prerequisite: no manifests)"
  fi
  [[ "$ex" == "$LAST" ]] && break
done
step "done (dry run): nothing was pushed, no cluster was touched"
for ex in $WANT; do
  d=".work/manifests/$(basename "$ex"-*/)"
  [[ -d "$d" ]] && printf '  %-48s %3s files\n' "$d/" "$(find "$d" -type f | wc -l | tr -d ' ')"
done
echo "  start with the README.txt in each folder; the Git history: git -C .work/dry-run/platform log --stat"
