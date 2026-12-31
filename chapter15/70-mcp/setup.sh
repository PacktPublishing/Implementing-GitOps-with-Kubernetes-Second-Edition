#!/usr/bin/env bash
# Writes .mcp.json for Claude Code (or any MCP client) with the MCP servers of
# the three engines, all READ-ONLY, as the chapter recommends: let the agent
# read everything and change nothing except Git.
#  - Argo CD: account "mcp" with role:readonly (10-argocd), plus MCP_READ_ONLY=true
#  - Flux:    flux-operator-mcp --read-only, on the kind contexts
#  - Sveltos: mcp-server from the Sveltos chart, over HTTP (needs ./sveltos-forward.sh).
#             Every tool only reads. Without a licence a few tools answer, the others
#             return "valid Sveltos license is required" (see 30-sveltos/demo-6-mcp.sh).
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"

say "Argo CD API token for the read-only account 'mcp'"
argocd login 127.0.0.1:8080 --plaintext --username admin --password chapter15 --grpc-web >/dev/null
TOKEN=$(argocd account generate-token --account mcp --grpc-web)
info "ok (account mcp is bound to role:readonly in argocd-rbac-cm)"

say "Kubeconfig with the three kind contexts for the Flux MCP server"
KC="$DIR/kubeconfig"
for c in hub dev prod; do kind get kubeconfig --name "$c" > "$DIR/.kc-$c"; done
KUBECONFIG="$DIR/.kc-hub:$DIR/.kc-dev:$DIR/.kc-prod" kubectl config view --flatten > "$KC"
rm -f "$DIR"/.kc-*
chmod 600 "$KC"

if command -v npx >/dev/null 2>&1; then
  ARGO='{"command":"npx","args":["-y","argocd-mcp@latest","stdio"],"env":{"ARGOCD_BASE_URL":"http://127.0.0.1:8080","ARGOCD_API_TOKEN":"'"$TOKEN"'","MCP_READ_ONLY":"true"}}'
else
  # No Node.js on this machine: run the server in a container on the kind network.
  ARGO='{"command":"docker","args":["run","-i","--rm","--network","kind","-e","ARGOCD_BASE_URL=http://hub-control-plane:30080","-e","ARGOCD_API_TOKEN","-e","MCP_READ_ONLY=true","node:22-alpine","npx","-y","argocd-mcp@latest","stdio"],"env":{"ARGOCD_API_TOKEN":"'"$TOKEN"'"}}'
fi
FLUX='{"command":"'"$CH15_DIR/.bin/flux-operator-mcp"'","args":["serve","--read-only"],"env":{"KUBECONFIG":"'"$KC"'"}}'
if kubectl --context "$HUB" -n projectsveltos get svc mcp-server >/dev/null 2>&1; then
  SVELTOS='{"type":"http","url":"http://127.0.0.1:19000/mcp"}'
else
  SVELTOS=null; info "Sveltos is not installed on the hub (30-sveltos): no sveltos entry"
fi
jq -n --argjson argo "$ARGO" --argjson flux "$FLUX" --argjson sveltos "$SVELTOS" \
  '{mcpServers: ({"argocd-readonly": $argo, "flux-readonly": $flux} + (if $sveltos then {"sveltos": $sveltos} else {} end))}' > "$DIR/.mcp.json"
chmod 600 "$DIR/.mcp.json"

say "Written: $DIR/.mcp.json"
info "For Sveltos keep ./sveltos-forward.sh running in a second terminal."
info "Start Claude Code in this folder (claude) and approve the project servers."
info "Prompts to try are in README.md. Check the servers without an AI client: ./check.sh"
