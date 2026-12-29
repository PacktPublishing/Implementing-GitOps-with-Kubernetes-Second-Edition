#!/usr/bin/env bash
# Shows which examples are already applied, so a person or an agent knows where to resume.
#   ./status.sh          table
#   ./status.sh --json   one JSON object per example
# An example counts as "done" when the Argo CD applications it creates exist and are Healthy.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
HUB="${CH14_HUB:-ch14-hub}"
export KUBECONFIG="${CH14_KUBECONFIG:-$PWD/.work/platform/.local/kind.kubeconfig}"

health() { kubectl get application "$1" -n argocd -o jsonpath='{.status.health.status}' 2>/dev/null; }

check() { # <example> <next script> <application...>
  local ex="$1" next="$2"; shift 2
  local state="done" a h detail=""
  for a in "$@"; do
    h=$(health "$a")
    [[ "$h" == "Healthy" ]] || { state="todo"; detail="${detail}${a}=${h:-missing} "; }
  done
  if (( JSON )); then
    printf '{"example":"%s","state":"%s","waiting_for":"%s","next":"%s"}\n' "$ex" "$state" "${detail% }" "$next"
  else
    printf '%-34s %-5s %s\n' "$ex" "$state" "${detail:+waiting for: $detail}"
  fi
  [[ "$state" == "done" ]]
}

if ! kubectl get ns argocd >/dev/null 2>&1; then
  if (( JSON )); then printf '{"example":"00-local-hub","state":"todo","waiting_for":"cluster","next":"00-local-hub/setup.sh"}\n'
  else echo "00-local-hub                       todo  no hub cluster yet -> run 00-local-hub/setup.sh"; fi
  exit 0
fi

(( JSON )) || printf '%-34s %-5s %s\n' EXAMPLE STATE DETAIL
next=""
note() { [[ -z "$next" ]] && next="$1"; }
check 00-local-hub                  "00-local-hub/setup.sh" "$HUB-traefik" "$HUB-kube-prometheus-stack" || note 00-local-hub/setup.sh
check 01-engine-contract            "01-engine-contract/1-new-platform-capability.sh" "$HUB-team-onboarding" "$HUB-hello-service" || note 01-engine-contract
check 02-gpu-sharing-and-quotas     "02-gpu-sharing-and-quotas/1-platform-gpus-and-quotas.sh" "$HUB-kueue" "$HUB-gpu-simulator" || note 02-gpu-sharing-and-quotas
check 03-inference-as-a-service     "03-inference-as-a-service/1-deploy-model-endpoints.sh" team-ml-dev team-ml-staging team-ml-prod || note 03-inference-as-a-service
check 04-model-gateway-data-classes "04-model-gateway-data-classes/1-gateway-and-guardrails.sh" "$HUB-agentgateway" "$HUB-ai-guardrails" team-docs || note 04-model-gateway-data-classes
check 05-agent-runtime-kagent       "05-agent-runtime-kagent/1-agent-control-plane.sh" substrate "$HUB-kagent" "$HUB-agent-pools" team-sre || note 05-agent-runtime-kagent
check 06-software-factory           "06-software-factory/1-platform-api.sh" "$HUB-kro" "$HUB-agent-platform-api" || note 06-software-factory
(( JSON )) || { echo; echo "next: ${next:-07-end-to-end-two-data-classes/run.sh (or everything is done)}"; }
exit 0
