#!/usr/bin/env bash
# The shape underneath OpenRiti: a control plane that holds intent, a data plane
# that connects outbound, two APIs, and Flux as the module that keeps the control
# plane in sync with Git.
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=kind-openriti
k() { kubectl --context "$CTX" "$@"; }

say "1. Two APIs, one control plane (CRDs in openchoreo.dev)"
info "Platform API, written by the platform team:"
k get clustercomponenttypes,clusterprojecttypes,clusterdataplanes,environments,deploymentpipelines -A \
  -o custom-columns='KIND:.kind,NAME:.metadata.name' | sed 's/^/      /'
info "Developer API, written by application teams and agents:"
k get projects,components,workloads -A -o custom-columns='KIND:.kind,NAME:.metadata.name' | sed 's/^/      /'
pause "next: who wrote these objects"

say "2. Every object came from Git: Flux is the GitOps module of this control plane"
k -n flux-system get gitrepository,kustomizations
info "owner label on the Component:"
k -n default get component greeter -o jsonpath='{.metadata.labels}' | jq -r 'to_entries[] | select(.key|test("toolkit")) | "      \(.key)=\(.value)"'
pause "next: the data plane"

say "3. The data plane connects outbound; the control plane stores no kubeconfig for it"
k -n openchoreo-data-plane get deploy cluster-agent-dataplane -o jsonpath='{.spec.template.spec.containers[0].args}' 2>/dev/null |
  jq -r '.[] | select(test("wss://"))' | sed 's/^/      agent connects to: /' || true
k -n openchoreo-data-plane get pods -l app.kubernetes.io/component=cluster-agent 2>/dev/null | sed 's/^/      /'
info "ClusterDataPlane default (what the control plane knows about the data plane):"
k get clusterdataplane default -o json |
  jq -r '"      planeID: \(.spec.planeID)\n      client CA of the agent: \(.spec.clusterAgent.clientCA.value|length > 0)\n      kubeconfig or API server URL stored: none\n      conditions: \([.status.conditions[]? | "\(.type)=\(.status)"] | join(", "))"'

info ""
info "This is the pull-style topology from chapter 6, built in: no data plane exposes its API server to the hub."
info "In a fleet, each environment points to another ClusterDataPlane; the hub still holds intent, not every object."
