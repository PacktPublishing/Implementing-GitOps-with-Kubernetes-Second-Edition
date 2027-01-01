#!/usr/bin/env bash
# Example 2, part 2: the error budget as a gate before promotion to prod.
#   ./run.sh                    simulated staging SLO (service gate-demo): open gate, closed gate, recovery
#   GATE_SERVICE=shop ./run.sh  use the real shop SLO from example 2 instead (needs ../run.sh deploy;
#                               break the shop with ../run.sh break to close the gate)
# Promotion = a commit that changes VERSION in prod/storefront.yaml. Argo CD runs prod/slo-gate.yaml as a
# PreSync hook; the Application has a retry policy, so a blocked promotion goes through once staging is healthy.
source "$(dirname "$0")/../../00-lab/lib.sh"
require_hub
EX=example-2-demo-shop
HERE="$CH11_DIR/$EX/promotion-gate"
APP=ch11-gate-prod
NS=shop-prod
SERVICE=${GATE_SERVICE:-gate-demo}
PROD="$GITOPS_CLONE/$EX/promotion-gate/prod"

staging_ratio() { # <error ratio>: lab only, set the simulated staging SLI (applied directly, not through Git)
  yq ".spec.groups[0].rules[0].expr = \"vector($1)\"" "$HERE/local/staging-sli.yaml" | k apply -f - >/dev/null
  retry 240 "Prometheus records the staging error ratio $1" \
    bash -c "[[ \"\$(curl -fsS --get '$PROM_URL/api/v1/query' --data-urlencode 'query=slo:sli_error:ratio_rate1h{service=\"gate-demo\"}' | jq -r '.data.result[0].value[1] // empty')\" == '$1' ]]"
  info "staging (simulated): error ratio $1, burn rate $(prom_value 'max(slo:sli_error:ratio_rate1h{service="gate-demo"}) / max(slo:error_budget:ratio{service="gate-demo"})')"
}
app_field() { k -n argocd get application "$APP" -o jsonpath="$1" 2>/dev/null; }
prod_version() { k -n "$NS" get deploy storefront -o jsonpath='{.spec.template.spec.containers[0].env[0].value}'; }
gate_log() { k -n "$NS" logs job/slo-gate 2>/dev/null | sed 's/^/    gate: /'; }
gate_failed() { [[ "$(k -n "$NS" get job slo-gate -o jsonpath='{.status.failed}' 2>/dev/null)" -ge 1 ]]; }
promoted() { [[ "$(app_field '{.status.sync.status}')" == Synced && "$(app_field '{.status.sync.revision}')" == "$1" && "$(prod_version)" == "$2" ]]; }
prod_app() {
  k apply -f - >/dev/null <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: $APP
  namespace: argocd
  labels:
    chapter11/lab: "true"
spec:
  project: hub-dev
  source:
    repoURL: $REPO_URL_INTERNAL
    targetRevision: main
    path: $EX/promotion-gate/prod
  destination:
    server: https://kubernetes.default.svc
    namespace: $NS
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
    retry:
      limit: 20
      backoff:
        duration: 20s
        factor: 1
        maxDuration: 20s
YAML
}

if [[ "$SERVICE" == gate-demo ]]; then
  say "Staging is healthy (simulated SLO: local/staging-sli.yaml)"
  staging_ratio 0.001
else
  say "Staging is the shop from example 2 (service=\"$SERVICE\")"
  info "burn rate now: $(prom_value "max(slo:sli_error:ratio_rate1h{service=\"$SERVICE\"}) / max(slo:error_budget:ratio{service=\"$SERVICE\"})")"
fi

say "Commit prod (v1) with the gate, Argo CD deploys it"
publish "$EX"
repo_lock
yq -i "(.spec.template.spec.containers[0].env[] | select(.name == \"SLO_SELECTOR\")).value = \"service=\\\"$SERVICE\\\"\"" "$PROD/slo-gate.yaml"
commit_push "promotion gate: staging SLO service=$SERVICE"
repo_unlock
prod_app
rev=$(git -C "$GITOPS_CLONE" rev-parse HEAD)
retry 300 "prod v1 deployed" promoted "$rev" v1
ok "prod runs v1; the gate let the first deployment through"
gate_log

if [[ "$SERVICE" == gate-demo ]]; then
  say "Staging starts burning its error budget"
  staging_ratio 0.05
else
  info "close the gate yourself: ../run.sh break (in a second terminal), then press enter"; pause "gate closed?"
fi

say "Promote v2 to prod: commit VERSION=v2"
repo_lock
yq -i '.spec.template.spec.containers[0].env[0].value = "v2"' "$PROD/storefront.yaml"
commit_push "prod: promote v2"
repo_unlock
rev=$(git -C "$GITOPS_CLONE" rev-parse HEAD)
start=$(date +%s)
retry 300 "the gate Job failed" gate_failed
gate_log
[[ "$(prod_version)" == v1 ]] || die "prod runs $(prod_version), the gate did not block"
ok "promotion blocked: prod still runs v1, Application is $(app_field '{.status.sync.status}') ($(app_field '{.status.operationState.message}' | cut -c1-80))"

if [[ "$SERVICE" == gate-demo ]]; then
  say "Staging recovers"
  staging_ratio 0.001
else
  info "repair the shop: ../run.sh restore; the gate opens once the 1h burn rate is below $(yq '(.spec.template.spec.containers[0].env[] | select(.name == "MAX_BURN_RATE")).value' "$HERE/prod/slo-gate.yaml")"
fi
retry 600 "Argo CD retries the sync and promotes v2" promoted "$rev" v2
ok "prod runs v2, $(( $(date +%s) - start ))s after the commit; the retry passed the gate"
gate_log
info "Argo CD: http://127.0.0.1:$ARGOCD_PORT/applications/argocd/$APP"
