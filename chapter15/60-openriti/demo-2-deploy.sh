#!/usr/bin/env bash
# From developer intent to running resources: a Component and a Workload in Git
# become an immutable ComponentRelease, a ReleaseBinding for development, and the
# Deployment, Service and HTTPRoute that the platform team's type defines.
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=kind-openriti
k() { kubectl --context "$CTX" "$@"; }

say "1. What the developer wrote (repo: openriti-platform, projects/shop/components/greeter)"
info "component.yaml: type deployment/service, project shop, replicas 1"
info "workload.yaml:  image, port 9090, endpoint visibility external"
k -n default wait component/greeter --for=condition=Ready --timeout=300s >/dev/null
k -n default get component greeter
pause "next: what the control plane made of it"

say "2. What the control plane made of it"
REL=$(k -n default get component greeter -o jsonpath='{.status.latestRelease.name}')
info "latest release: $REL (an immutable snapshot of Component, ComponentType and Workload)"
k -n default get componentreleases
k -n default get releasebindings
pause "next: the resources in the data plane"

say "3. The resources on the data plane (nobody wrote these in Git)"
k get deploy,svc,httproute -A -l openchoreo.dev/component=greeter
pause "next: call it"

say "4. Call it through the data plane gateway"
HOST=$(k get httproute -A -l openchoreo.dev/component=greeter,openchoreo.dev/environment=development -o jsonpath='{.items[0].spec.hostnames[0]}')
PREFIX=$(k get httproute -A -l openchoreo.dev/component=greeter,openchoreo.dev/environment=development -o jsonpath='{.items[0].spec.rules[0].matches[0].path.value}')
PF=""
if ! curl -s -o /dev/null --max-time 2 "http://127.0.0.1:19080/"; then
  kubectl --context "$CTX" -n openchoreo-data-plane port-forward svc/gateway-default 19080:19080 >/dev/null 2>&1 & PF=$!
  sleep 3
fi
URL="http://${HOST}:19080${PREFIX%/}/greeter/greet?name=GitOps"
info "curl $URL"
curl -s --max-time 10 "$URL" --resolve "${HOST}:19080:127.0.0.1" | sed 's/^/      /'; echo
[[ -n $PF ]] && kill "$PF" 2>/dev/null
info ""
info "The developer described a service; the ComponentType turned it into Kubernetes resources and keeps correcting drift."
