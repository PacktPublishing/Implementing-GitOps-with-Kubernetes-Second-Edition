#!/usr/bin/env bash
# One request, two data classes. The same factory and the same pull request workflow
# produce two very different runtime paths. Needs examples 01-06.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
FACTORY="$CH14_ROOT/06-software-factory/factory.sh"

echo "################ Case A: confidential contract review agent (team legal)"
# The factory first asks for the public model tier. The guardrail rejects it, the factory
# corrects the claim to the on-premises tier, and only the corrected claim is committed.
FACTORY_AUTOFIX=1 "$FACTORY" legal nda-review confidential public \
  "You review NDA clauses. For each clause say standard, unusual, or risky in one sentence."

echo; echo "################ Case B: public documentation agent (team docs)"
"$FACTORY" docs docs-helper public public \
  "You answer questions about public product documentation in two sentences."

if dry_run; then
  warn "dry run: comparing the runtime paths and asking the agents needs the cluster - skipped"
  exit 0
fi
echo; echo "################ What differed, and where it was decided"
"$(dirname "$0")/compare.sh"

echo; echo "################ Ask both agents (A2A through the gateway, from each team's own namespace)"
ask() { # <namespace> <agent> <text>: A2A v1 JSON-RPC on the A2A listener of the team's data class
  local body
  body=$(printf '{"jsonrpc":"2.0","id":"1","method":"SendMessage","params":{"message":{"role":"ROLE_USER","messageId":"m-%s","parts":[{"text":"%s"}]}}}' "$(date +%s)" "$3")
  kubectl exec -n "$1" deploy/llm-client -- curl -s -m 1500 -H 'content-type: application/json' \
    -H 'A2A-Version: 1.0' -H "X-User-Id: $1" -d "$body" "$(a2a_url "$1" "$2")" \
    | yq -p json -o yaml '([.result.task.artifacts[].parts[] | select(has("text")) | .text] | .[-1]) // .result.task.status.message.parts[0].text // .error.message // "(no answer)"' 2>/dev/null
}
echo "legal/nda-review:"; ask legal nda-review "Clause: The receiving party may share information with affiliates without notice." | sed 's/^/   /'
echo "docs/docs-helper:"; ask docs docs-helper "What is a Kubernetes namespace?" | sed 's/^/   /'
