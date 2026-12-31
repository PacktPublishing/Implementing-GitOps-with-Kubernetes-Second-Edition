#!/usr/bin/env bash
# Talks to the MCP servers without an AI client: Argo CD and Flux over stdio,
# showing that read-only mode removes the tools that change the cluster, and
# Sveltos over HTTP, showing its licence boundary per tool.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ -f "$DIR/.mcp.json" ]] || { echo "Run ./setup.sh first."; exit 1; }

INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"check","version":"1"}}}'
NOTE='{"jsonrpc":"2.0","method":"notifications/initialized"}'
LIST='{"jsonrpc":"2.0","id":2,"method":"tools/list"}'

tools() { # <server name in .mcp.json>: prints the tool names (bash 3.2 compatible)
  local s=$1 cmd
  local -a args=() envs=()
  cmd=$(jq -r ".mcpServers[\"$s\"].command" "$DIR/.mcp.json")
  while IFS= read -r a; do args+=("$a"); done < <(jq -r ".mcpServers[\"$s\"].args[]" "$DIR/.mcp.json")
  while IFS= read -r e; do envs+=("$e"); done < <(jq -r ".mcpServers[\"$s\"].env | to_entries[] | \"\\(.key)=\\(.value)\"" "$DIR/.mcp.json")
  { echo "$INIT"; sleep 3; echo "$NOTE"; echo "$LIST"; sleep 15; } |
    env "${envs[@]}" "$cmd" "${args[@]}" 2>/dev/null |
    jq -r 'select(.id == 2) | .result.tools[].name' 2>/dev/null | sort
}

for s in flux-readonly argocd-readonly; do
  say "$s: tools offered in read-only mode"
  t=$(tools "$s"); echo "$t" | paste -sd' ' - | fold -s -w 100 | sed 's/^/    /'
  info "$(echo "$t" | grep -c .) tools"
done
info "Without read-only mode (tested in the lab, 30 December 2026) the servers add:"
info "  Flux    (19 tools): apply_kubernetes_manifest, patch_kubernetes_resource, delete_kubernetes_resource,"
info "                      reconcile_flux_resource, suspend/resume_flux_reconciliation, install_flux_instance"
info "  Argo CD (16 tools): sync_application, create/update/delete_application, run_resource_action"

# Sveltos: HTTP server in the hub. Use a running ./sveltos-forward.sh, or forward for this check.
if [[ $(jq -r '.mcpServers.sveltos.url // empty' "$DIR/.mcp.json") != "" ]]; then
  URL=$(jq -r '.mcpServers.sveltos.url' "$DIR/.mcp.json"); PORT=${URL#http://127.0.0.1:}; PORT=${PORT%%/*}
  H=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -H "MCP-Protocol-Version: 2025-06-18")
  if ! curl -s -m 3 -o /dev/null -X POST "$URL" "${H[@]}" -d "$INIT"; then
    kubectl --context "$HUB" -n projectsveltos port-forward svc/mcp-server "$PORT:80" >/dev/null 2>&1 &
    PF=$!; trap 'kill $PF 2>/dev/null' EXIT; sleep 3
  fi
  SID=$(curl -s -D - -o /dev/null -X POST "$URL" "${H[@]}" -d "$INIT" | awk 'tolower($1)=="mcp-session-id:" {print $2}' | tr -d '\r')
  H+=(-H "Mcp-Session-Id: $SID")
  curl -s -X POST "$URL" "${H[@]}" -d "$NOTE" >/dev/null
  rpc() { curl -s -X POST "$URL" "${H[@]}" -d "$1" | sed -n 's/^data: //p'; }
  say "sveltos: tools offered (every one of them only reads)"
  t=$(rpc "$LIST" | jq -r '.result.tools[].name' | sort)
  echo "$t" | paste -sd' ' - | fold -s -w 100 | sed 's/^/    /'
  info "$(echo "$t" | grep -c .) tools"
  call() { rpc '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"'"$1"'","arguments":{}}}' |
    jq -r '(.result.content[0].text // (.error|tostring)) | .[0:110]'; }
  info "installation_status      -> $(call installation_status)"
  info "list_cluster_promotions  -> $(call list_cluster_promotions)"
  info "Without a licence a few tools answer (the ones the dashboard calls); the others need a licence."
fi
