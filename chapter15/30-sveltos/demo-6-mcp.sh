#!/usr/bin/env bash
# Demo 6: the Sveltos MCP server and its licence boundary.
# The server ships in the Sveltos chart. A few tools are free: the ones the
# dashboard calls (every Debug button is a call to the mcp-server). The other
# tools need a Sveltos licence. The boundary is per tool, not per client.
source "$(dirname "$0")/../00-lab/lib.sh"
PORT=19000
kubectl --context "$HUB" -n projectsveltos port-forward svc/mcp-server "$PORT:80" >/dev/null 2>&1 &
PF=$!; trap 'kill $PF 2>/dev/null' EXIT; sleep 3
URL="http://127.0.0.1:$PORT/mcp"
H=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream" -H "MCP-Protocol-Version: 2025-06-18")

say "Connect as an external MCP client (initialize)"
SID=$(curl -s -D - -o /dev/null -X POST "$URL" "${H[@]}" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"chapter15-demo","version":"1"}}}' |
  awk 'tolower($1)=="mcp-session-id:" {print $2}' | tr -d '\r')
H+=(-H "Mcp-Session-Id: $SID")
curl -s -X POST "$URL" "${H[@]}" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null
info "session $SID"

say "tools/list: what the server offers"
curl -s -X POST "$URL" "${H[@]}" -d '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' |
  sed -n 's/^data: //p' | jq -r '"    \(.result.tools | length) tools", (.result.tools[] | "    - \(.name)")'

call() { # tool arguments-json
  curl -s -X POST "$URL" "${H[@]}" \
    -d "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$2}}" |
    sed -n 's/^data: //p' | jq -r '"    " + ((.result.content[0].text // (.error|tostring)) | .[0:160])'
}

say "tools/call installation_status: a free tool (the dashboard's Verify Installation uses it)"
call installation_status '{}'

say "tools/call list_cluster_promotions: a tool that needs a licence"
call list_cluster_promotions '{}'

info "A few tools are free: the ones the dashboard calls (each Debug button is a call to the"
info "mcp-server). The other 20+ need a Sveltos licence. The check is per tool, not per client:"
info "a free tool answers an external client too."

say "Use it from the dashboard"
info "Open http://127.0.0.1:8082, log in with the token from ./dashboard-token.sh,"
info "and use Verify Installation on the overview page, or Debug on a cluster or profile."
