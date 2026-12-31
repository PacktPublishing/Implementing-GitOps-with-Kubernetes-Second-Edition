#!/usr/bin/env bash
# Opens the OpenRiti gateways on the laptop. Keep it running in a second terminal.
#   http://openchoreo.localhost:8090        portal (admin@openchoreo.dev / Admin@123)
#   http://api.openchoreo.localhost:8090    API and MCP server (/mcp)
#   http://<env>-default.openchoreoapis.localhost:19080/...   the deployed components
# *.localhost resolves to 127.0.0.1 in browsers and in curl.
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=kind-openriti
info "control plane gateway  -> 127.0.0.1:8090"
info "data plane gateway     -> 127.0.0.1:19080"
info "portal: http://openchoreo.localhost:8090  (admin@openchoreo.dev / Admin@123)   Ctrl-C to stop"
kubectl --context "$CTX" -n openchoreo-control-plane port-forward svc/gateway-default 8090:8090 >/dev/null &
kubectl --context "$CTX" -n openchoreo-data-plane port-forward svc/gateway-default 19080:19080 >/dev/null &
trap 'kill $(jobs -p) 2>/dev/null' EXIT INT TERM
wait
