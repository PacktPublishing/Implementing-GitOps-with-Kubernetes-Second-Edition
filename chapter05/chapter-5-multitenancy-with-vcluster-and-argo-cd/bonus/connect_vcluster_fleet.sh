#!/usr/bin/env bash
# Writes one kubeconfig per vCluster that runs on a host cluster.
#
#   ./connect_vcluster_fleet.sh <host-context> [out-dir]          default out-dir: ./vcluster-kubeconfigs
#   PRINT_ONLY=1 ./connect_vcluster_fleet.sh <host-context>       only print the commands
#
# It looks for Traefik IngressRouteTCP objects (TLS passthrough) in namespaces
# whose name contains "vcluster", takes the host name from HostSNI(`...`) and the
# vCluster name from the route's service, and runs "vcluster connect --print" for
# each. Each file gets one context named after the namespace. Use them with
#   export KUBECONFIG=$(ls -1 vcluster-kubeconfigs/*.yaml | paste -sd: -)
# Your own kubeconfig and its current context are not changed.
# Works with macOS Bash 3.2. Tested with vcluster CLI 0.38.1.
set -euo pipefail

if [ -z "${1:-}" ]; then
  echo "You forgot to set the context of the host cluster."
  echo "usage: $0 <host-context>    e.g. $0 sunrise-development"
  exit 1
fi
ctx=$1
out=${2:-./vcluster-kubeconfigs}

if ! kubectl --context "$ctx" get namespaces >/dev/null 2>&1; then
  echo "Invalid or unreachable context: $ctx"
  echo "Connect to the host cluster first, or check the spelling."
  exit 1
fi

routes=$(kubectl --context "$ctx" get ingressroutetcps.traefik.io -A -o json 2>/dev/null |
  jq -r '.items[]
    | select(.metadata.namespace | contains("vcluster"))
    | .metadata.namespace as $ns
    | .spec.routes[]
    | select(.match | test("HostSNI"))
    | "\($ns) \(.services[0].name) \(.match | capture("HostSNI\\(`(?<h>[^`]+)`\\)").h)"')

if [ -z "$routes" ]; then
  echo "No IngressRouteTCP with HostSNI found in namespaces matching *vcluster* on $ctx."
  exit 0
fi

[ "${PRINT_ONLY:-0}" = "1" ] || mkdir -p "$out"
echo "$routes" | while read -r ns name host; do
  cmd="vcluster connect $name -n $ns --context $ctx --server=https://$host --print"
  if [ "${PRINT_ONLY:-0}" = "1" ]; then
    echo "$cmd > $out/$ns.yaml"
    continue
  fi
  echo "+ $cmd > $out/$ns.yaml"
  $cmd >"$out/$ns.yaml"
  kubectl --kubeconfig "$out/$ns.yaml" config rename-context \
    "$(kubectl --kubeconfig "$out/$ns.yaml" config current-context)" "$ns" >/dev/null
  echo "  context $ns -> https://$host"
done
