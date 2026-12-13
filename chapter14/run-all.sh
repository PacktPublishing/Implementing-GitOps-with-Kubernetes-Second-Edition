#!/usr/bin/env bash
# Runs every example in order, from an empty machine to the end-to-end case.
# Start `sudo cloud-provider-kind` in a second terminal first. Takes about 1.5-2 hours,
# most of it image pulls and CPU inference.
set -euo pipefail
cd "$(dirname "$0")"
step() { printf '\n\033[1;35m######## %s\033[0m\n' "$*"; }

step "00 local hub";                 00-local-hub/setup.sh
step "01 engine contract";           for s in 01-engine-contract/[1-4]-*.sh; do "$s"; done
step "02 GPUs and quotas";           for s in 02-gpu-sharing-and-quotas/[1-3]-*.sh; do "$s"; done
                                     02-gpu-sharing-and-quotas/render-gpu-operator.sh time-slicing | tail -20
step "03 inference as a service";    03-inference-as-a-service/1-deploy-model-endpoints.sh
                                     03-inference-as-a-service/2-new-model-in-dev.sh
                                     03-inference-as-a-service/3-promote.sh dev staging
                                     03-inference-as-a-service/3-promote.sh staging prod
                                     03-inference-as-a-service/4-tag-drift-and-revert.sh
step "04 model gateway";             for s in 04-model-gateway-data-classes/[1-2]-*.sh; do "$s"; done
step "05 agent runtime";             for s in 05-agent-runtime-kagent/[1-4]-*.sh; do "$s"; done
step "06 software factory";          for s in 06-software-factory/[1-2]-*.sh; do "$s"; done
step "07 end to end";                07-end-to-end-two-data-classes/run.sh
step "done"
