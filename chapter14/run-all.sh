#!/usr/bin/env bash
# Runs every example in order, from an empty machine to the end-to-end case.
# Start `sudo cloud-provider-kind` in a second terminal first. Takes about 1.5-2 hours,
# most of it image pulls and CPU inference.
#
#   ./run-all.sh                       everything, against the local hub
#   ./run-all.sh 03-05                 selected examples (they need the ones before; see ./status.sh)
#   ./run-all.sh --list [00-07]        the commands each example runs, without running them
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
#
# Every step script is idempotent, so re-running an example is safe. Exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")"
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

DRY=0 LIST=0 SELECTION=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --list) LIST=1 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    [0-9]*) SELECTION="$1" ;;
    *) die "unknown argument: $1 (see ./run-all.sh --help)" ;;
  esac
  shift
done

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

title() {
  case "$1" in
    00) echo "00 local hub" ;;        01) echo "01 engine contract" ;;
    02) echo "02 GPUs and quotas" ;;  03) echo "03 inference as a service" ;;
    04) echo "04 model gateway" ;;    05) echo "05 agent runtime" ;;
    06) echo "06 software factory" ;; 07) echo "07 end to end" ;;
  esac
}

# The commands of one example, one per line, relative to chapter14/.
cmds() {
  case "$1" in
    00) echo "00-local-hub/setup.sh" ;;
    01) ls 01-engine-contract/[1-4]-*.sh ;;
    02) ls 02-gpu-sharing-and-quotas/[1-3]-*.sh
        echo "02-gpu-sharing-and-quotas/render-gpu-operator.sh time-slicing | tail -20" ;;
    03) echo "03-inference-as-a-service/1-deploy-model-endpoints.sh"
        echo "03-inference-as-a-service/2-new-model-in-dev.sh"
        echo "03-inference-as-a-service/3-promote.sh dev staging"
        echo "03-inference-as-a-service/3-promote.sh staging prod"
        echo "03-inference-as-a-service/4-tag-drift-and-revert.sh" ;;
    04) ls 04-model-gateway-data-classes/[1-3]-*.sh ;;
    05) ls 05-agent-runtime-kagent/[1-4]-*.sh ;;
    06) ls 06-software-factory/[1-2]-*.sh ;;
    07) echo "07-end-to-end-two-data-classes/run.sh" ;;
  esac
}

run_example() { # <example> <title suffix>
  local c
  step "$(title "$1")$2"
  while IFS= read -r c; do
    if (( LIST )); then echo "  $c"; continue; fi
    printf '\033[1;36m$ %s\033[0m\n' "$c"
    eval "$c" </dev/null
  done < <(cmds "$1")
}

WANT=$(selected "${SELECTION:-00-07}")

if [[ "$DRY" == "0" ]]; then
  for ex in $WANT; do run_example "$ex" ""; done
  (( LIST )) || { step "done"; ./status.sh; }
  exit 0
fi

# --- Dry run -------------------------------------------------------------------
export CH14_DRY_RUN=1
if (( LIST )); then
  for ex in $WANT; do run_example "$ex" " (dry run: the same commands, with CH14_DRY_RUN=1)"; done
  exit 0
fi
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
