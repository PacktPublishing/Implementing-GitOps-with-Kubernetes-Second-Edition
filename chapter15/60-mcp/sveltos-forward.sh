#!/usr/bin/env bash
# Makes the Sveltos MCP server reachable for an MCP client on the laptop.
# The server runs in the hub (Service mcp-server, ClusterIP); .mcp.json points
# at http://127.0.0.1:19000/mcp. Keep this running while the agent works.
source "$(dirname "$0")/../00-lab/lib.sh"
PORT=${SVELTOS_MCP_PORT:-19000}
say "Sveltos MCP server on http://127.0.0.1:$PORT/mcp (Ctrl+C to stop)"
exec kubectl --context "$HUB" -n projectsveltos port-forward svc/mcp-server "$PORT:80"
