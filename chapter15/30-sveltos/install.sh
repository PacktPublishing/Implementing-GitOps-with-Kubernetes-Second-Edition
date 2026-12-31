#!/usr/bin/env bash
# Installs Sveltos on the hub in agentless mode (agents for every managed
# cluster run on the hub, nothing of Sveltos on dev/prod), plus the dashboard.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"

say "Sveltos chart $SVELTOS_CHART_VERSION on $HUB, agents in the management cluster"
helm repo add projectsveltos https://projectsveltos.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update projectsveltos >/dev/null
helm --kube-context "$HUB" upgrade --install projectsveltos projectsveltos/projectsveltos \
  --version "$SVELTOS_CHART_VERSION" -n projectsveltos --create-namespace \
  --set agent.managementCluster=true --set telemetry.disabled=true --wait >/dev/null
info "the chart includes the MCP server (deployment mcp-server)"

say "Dashboard $SVELTOS_DASHBOARD_VERSION (separate, optional chart) on http://127.0.0.1:8082"
helm --kube-context "$HUB" upgrade --install sveltos-dashboard projectsveltos/sveltos-dashboard \
  --version "$SVELTOS_DASHBOARD_VERSION" -n projectsveltos -f "$DIR/manifests/dashboard-values.yaml" \
  --force-conflicts --wait >/dev/null
# The dashboard acts as the logged-in user. The chart ships the roles
# sveltos-dashboard-viewer and sveltos-dashboard-editor; bind one of them.
kubectl --context "$HUB" apply -f "$DIR/manifests/dashboard-user.yaml" >/dev/null

say "Sveltos is ready"
kubectl --context "$HUB" -n projectsveltos get deploy
info "Dashboard login token (valid 24 h):  $DIR/dashboard-token.sh"
