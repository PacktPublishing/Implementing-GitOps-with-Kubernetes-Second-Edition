#!/usr/bin/env bash
# Agents as first-class citizens: the control plane's MCP server exposes the same
# API that the portal and the CLI use, behind the same login and permissions.
# Uses the preconfigured OAuth client "service_mcp_client" (client credentials, lab default).
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=kind-openriti
PF=""
if ! curl -s -o /dev/null --max-time 2 "http://127.0.0.1:8090/"; then
  kubectl --context "$CTX" -n openchoreo-control-plane port-forward svc/gateway-default 8090:8090 >/dev/null 2>&1 & PF=$!
  sleep 3
fi
trap '[[ -n $PF ]] && kill $PF 2>/dev/null' EXIT
API=http://api.openchoreo.localhost:8090
R=(--resolve api.openchoreo.localhost:8090:127.0.0.1 --resolve thunder.openchoreo.localhost:8090:127.0.0.1)

say "1. An identity for the agent (OAuth client credentials from ThunderID)"
TOKEN=$(curl -fsS "${R[@]}" -u service_mcp_client:service_mcp_client_secret \
  -d grant_type=client_credentials http://thunder.openchoreo.localhost:8090/oauth2/token | jq -r .access_token)
[[ -n $TOKEN && $TOKEN != null ]] || { echo "no token from ThunderID"; exit 1; }
info "token for service_mcp_client: ${TOKEN:0:20}..."
ROLE=$(kubectl --context "$CTX" get clusterauthzrolebindings -o json |
  jq -r '.items[] | select(.spec.entitlement.value=="service_mcp_client") | [.spec.roleMappings[].roleRef.name] | join(",")')
info "its role (ClusterAuthzRoleBinding, the same model as portal users): ${ROLE:-none}"
[[ $ROLE == *admin* ]] && info "lab default! For an agent, bind the client to a reader role such as cluster-reader."

mcp() { # mcp <session> <json-rpc body>
  curl -sS "${R[@]}" "$API/mcp" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' ${1:+-H "Mcp-Session-Id: $1"} -d "$2" | sed -n 's/^data: //; /^{/p'
}

say "2. Connect to the control plane MCP server: $API/mcp"
SID=$(curl -sS -D - -o /dev/null "${R[@]}" "$API/mcp" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"chapter15","version":"1"}}}' |
  awk -F': ' 'tolower($1)=="mcp-session-id"{print $2}' | tr -d '\r')
mcp "$SID" '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null
TOOLS=$(mcp "$SID" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')
names=$(echo "$TOOLS" | jq -r '.result.tools[].name')
info "$(echo "$names" | wc -l | tr -d ' ') tools: $(echo "$names" | grep -cE '^(list|get)_') read (list_/get_), $(echo "$names" | grep -cE '^(create|update|delete|patch)_') write (create_/update_/delete_), the rest actions"
info "read tools, for example: $(echo "$names" | grep -E '^(list|get)_' | grep -E 'component|release|environment' | head -6 | tr '\n' ' ')"
info "write tools exist too; the role of the token decides which ones the agent may call"

say "3. Ask what the developer API holds (a read tool)"
TOOL=$(echo "$TOOLS" | jq -r '.result.tools[].name' | grep -E '^list_components$' | head -1)
if [[ -n $TOOL ]]; then
  ARGS=$(echo "$TOOLS" | jq -c --arg t "$TOOL" '.result.tools[] | select(.name==$t) | .inputSchema.properties | keys')
  info "$TOOL arguments: $ARGS"
  mcp "$SID" "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"$TOOL\",\"arguments\":{\"namespace_name\":\"default\",\"project_name\":\"shop\"}}}" |
    jq -r '.result.content[0].text // .error.message' | head -c 1200 | sed 's/^/      /'; echo
fi
info ""
info "The agent reads through the same API and permissions as a human. A change it wants still goes to Git as a pull request."
