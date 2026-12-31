#!/usr/bin/env bash
# A promotion to production is a commit. One immutable release, several environments.
#   ./demo-3-promote.sh           promote the release that runs in development to production (a commit)
#   ./demo-3-promote.sh change    a developer change in Git (GREETING_VERSION v1 <-> v2): only development follows
#   ./demo-3-promote.sh status    which release runs where
source "$(dirname "$0")/../00-lab/lib.sh"
CTX=kind-openriti
k() { kubectl --context "$CTX" "$@"; }
COMP=namespaces/default/projects/shop/components/greeter

# version and replicas of greeter in one environment, read from the data plane
# (the env vars of a Workload land in a ConfigMap that the Deployment mounts with envFrom)
running() {
  local d ns cm
  d=$(k get deploy -A -l openchoreo.dev/component=greeter,openchoreo.dev/environment=$1 -o json 2>/dev/null)
  [[ $(echo "$d" | jq '.items | length') -gt 0 ]] || { echo "not deployed"; return; }
  ns=$(echo "$d" | jq -r '.items[0].metadata.namespace')
  cm=$(echo "$d" | jq -r '.items[0].spec.template.spec.containers[0].envFrom[0].configMapRef.name')
  echo "GREETING_VERSION=$(k -n "$ns" get cm "$cm" -o jsonpath='{.data.GREETING_VERSION}') replicas=$(echo "$d" | jq -r '.items[0].status.readyReplicas // 0')"
}

status() {
  say "Which release runs where"
  k -n default get releasebindings -o custom-columns='BINDING:.metadata.name,ENVIRONMENT:.spec.environment,RELEASE:.spec.releaseName'
  for env in development production; do info "$env: $(running $env)"; done
}

source "$(dirname "$0")/flux-sync.sh"   # synced: Flux applied HEAD, development on the newest release

case "${1:-promote}" in
  change)
    say "Developer change in Git: GREETING_VERSION in workload.yaml"
    cur=$(curl -fsS "$GITEA_LOCAL/$GITEA_USER/openriti-platform/raw/branch/main/$COMP/workload.yaml" | yq '.spec.container.env[] | select(.key=="GREETING_VERSION") | .value')
    new=v2; [[ $cur == v2 ]] && new=v1
    git_change openriti-platform "greeter: GREETING_VERSION $cur -> $new" \
      setyaml "$COMP/workload.yaml" "(.spec.container.env[] | select(.key==\"GREETING_VERSION\")).value = \"$new\""
    synced "$CTX"
    for _ in $(seq 1 40); do
      [[ $(k -n default get releasebinding greeter-development -o jsonpath='{.spec.releaseName}') == $(k -n default get component greeter -o jsonpath='{.status.latestRelease.name}') ]] &&
        [[ $(running development) == "GREETING_VERSION=$new "* ]] && break
      sleep 3
    done
    info "new release: $(k -n default get component greeter -o jsonpath='{.status.latestRelease.name}') -> development (autoDeploy); production stays pinned"
    status ;;
  promote)
    synced "$CTX"
    REL=$(k -n default get releasebinding greeter-development -o jsonpath='{.spec.releaseName}')
    [[ -n $REL ]] || { echo "greeter has no release in development yet; run ./demo-2-deploy.sh"; exit 1; }
    say "Promote $REL to production: commit a ReleaseBinding (pinned release, production settings)"
    git_change openriti-platform "promote greeter $REL to production" bash -c "
      mkdir -p $COMP/release-bindings
      cat > $COMP/release-bindings/greeter-production.yaml <<EOF
# Promotion to production: pins one immutable ComponentRelease to the environment.
# The DeploymentPipeline 'standard' allows development -> production.
apiVersion: openchoreo.dev/v1alpha1
kind: ReleaseBinding
metadata:
  name: greeter-production
  namespace: default
spec:
  owner:
    projectName: shop
    componentName: greeter
  environment: production
  releaseName: $REL
  componentTypeEnvironmentConfigs:
    replicas: 2          # production settings live in the binding, not in the release
EOF"
    synced "$CTX"
    for _ in $(seq 1 40); do
      [[ $(running production) == "$(running development | cut -d' ' -f1) replicas=2" ]] && break
      sleep 3
    done
    status ;;
  status) status ;;
  *) echo "usage: $0 [promote|change|status]"; exit 1 ;;
esac
