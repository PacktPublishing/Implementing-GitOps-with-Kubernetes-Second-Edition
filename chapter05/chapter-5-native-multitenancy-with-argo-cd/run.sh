#!/usr/bin/env bash
# Native multitenancy with Argo CD projects: two teams, one Argo CD, hard boundaries.
#   ./run.sh         set up dev-team-a and dev-team-b, then try to break out of team A
#   ./run.sh clean   delete the tenants (namespaces, projects, Applications, repo secrets)
#
# Local changes against the book (the book files stay as printed):
#   - the Azure DevOps repositories become private Gitea repositories dev-team-*/application
#     (localize rewrites https://dev.azure.com/ORGA-X/<team>/_git/<repo>)
#   - gitrepository-sealed.yaml holds shortened placeholder ciphertext; the lab seals a real
#     repository credential with kubeseal against the lab controller and applies that instead
#   - secret-store.yaml and external-secret.yaml need Azure Key Vault: server-side dry run only
source "$(dirname "$0")/../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_NATIVE"
TEAMS="a b"

if [ "${1:-}" = "clean" ]; then
  for t in $TEAMS; do
    k -n dev-team-a delete applications.argoproj.io --all --ignore-not-found 2>/dev/null || true
    k -n argocd delete applications.argoproj.io "application-initializer-dev-team-$t" --ignore-not-found
    k -n argocd delete sealedsecret "application-dev-team-$t" --ignore-not-found 2>/dev/null || true
    k -n argocd delete secret "application-dev-team-$t" --ignore-not-found
    k -n argocd delete appproject "dev-team-$t" --ignore-not-found
    k delete ns "dev-team-$t" --ignore-not-found --wait=false
  done
  exit 0
fi

say "Tools: kubeseal $SEALED_SECRETS_VERSION (downloaded to .work/bin) and the sealed-secrets controller"
if ! [ -x "$WORK/bin/kubeseal" ]; then
  os=$(uname -s | tr 'A-Z' 'a-z'); arch=$(uname -m); [ "$arch" = x86_64 ] && arch=amd64; [ "$arch" = aarch64 ] && arch=arm64
  mkdir -p "$WORK/bin"
  curl -fsSL "https://github.com/bitnami/sealed-secrets/releases/download/v$SEALED_SECRETS_VERSION/kubeseal-$SEALED_SECRETS_VERSION-$os-$arch.tar.gz" |
    tar -xz -C "$WORK/bin" kubeseal
fi
k apply -f "https://github.com/bitnami/sealed-secrets/releases/download/v$SEALED_SECRETS_VERSION/controller.yaml" >/dev/null
k -n kube-system rollout status deploy/sealed-secrets-controller --timeout=180s >/dev/null
ok "kubeseal $(kubeseal --version 2>&1 | awk '{print $NF}'), controller running in kube-system"

say "Team repositories in Gitea (private): dev-team-a/application, dev-team-b/application"
for t in $TEAMS; do
  push_dir "$HERE/lab-team-repo" "dev-team-$t" application main true
  pass=$( [ "$t" = a ] && echo "$TEAM_A_PASS" || echo "$TEAM_B_PASS" )
  docker exec -u git "$GITEA_CONTAINER" gitea admin user list 2>/dev/null | grep -q " dev-team-$t-bot " ||
    docker exec -u git "$GITEA_CONTAINER" gitea admin user create --username "dev-team-$t-bot" \
      --password "$pass" --email "dev-team-$t-bot@example.com" --must-change-password=false >/dev/null
  gitea_api PUT "/repos/dev-team-$t/application/collaborators/dev-team-$t-bot" '{"permission":"read"}' >/dev/null
done
code=$(curl -s -o /dev/null -w '%{http_code}' "$GITEA_LOCAL/api/v1/repos/dev-team-a/application")
info "anonymous read of dev-team-a/application: HTTP $code (private, so Argo CD needs a credential)"

say "Platform team: namespace, quota, network policy, RBAC, project, initializer (book files)"
for t in $TEAMS; do
  d="$HERE/dev-team-$t"
  apply_local "$d/namespace.yaml" "$d/resource-quotas.yaml" "$d/networkpolicy-deny-ingress.yaml" \
    "$d/rbac.yaml" "$d/argocd-project-dev-team-$t.yaml" >/dev/null
  info "dev-team-$t: namespace (PSA restricted), ResourceQuota, default-deny NetworkPolicy, RBAC, AppProject"
done

say "Repository credentials as SealedSecrets (same name and labels as gitrepository-sealed.yaml)"
mkdir -p "$WORK/sealed"
for t in $TEAMS; do
  pass=$( [ "$t" = a ] && echo "$TEAM_A_PASS" || echo "$TEAM_B_PASS" )
  k create secret generic "application-dev-team-$t" -n argocd --dry-run=client -o yaml \
    --from-literal=url="$GITEA_INTERNAL/dev-team-$t/application" \
    --from-literal=username="dev-team-$t-bot" --from-literal=password="$pass" \
    --from-literal=insecure=false --from-literal=forceHttpBasicAuth=true --from-literal=enableLfs=false |
    yq '.metadata.labels["argocd.argoproj.io/secret-type"] = "repository" |
        .metadata.annotations["sealedsecrets.bitnami.com/namespace-wide"] = "true"' |
    kubeseal --context "$CTX" --controller-namespace kube-system --scope namespace-wide --format yaml \
      >"$WORK/sealed/application-dev-team-$t.yaml"
  k apply -f "$WORK/sealed/application-dev-team-$t.yaml" >/dev/null
  wait_exists -n argocd secret "application-dev-team-$t"
  info "sealed -> .work/sealed/application-dev-team-$t.yaml, unsealed by the controller into argocd/application-dev-team-$t"
done

say "Application initializers (book file application-initializer.yaml)"
for t in $TEAMS; do apply_local "$HERE/dev-team-$t/application-initializer.yaml" >/dev/null; done
for t in $TEAMS; do wait_app "application-initializer-dev-team-$t"; done
for t in $TEAMS; do k -n "dev-team-$t" get deploy,svc -o name | sed "s/^/    dev-team-$t: /"; done
pause "next: team A tries to break out"

say "Team A tries to break out (Applications in its own namespace, lab-tests/)"
apply_local "$HERE/lab-tests" >/dev/null
check() { # <app> <expected text in conditions or operation message>
  local i=0 msg=""
  while [ $i -lt 120 ]; do
    msg=$(k -n dev-team-a get applications.argoproj.io "test-$1" -o json 2>/dev/null |
      jq -r '[.status.conditions[]?.message, .status.operationState.message // empty, (.status.operationState.syncResult.resources[]? | select(.status != "Synced") | .message)] | join(" | ")')
    if echo "$msg" | grep -qi "$2"; then
      printf '    \033[1;32mdenied\033[0m %-16s %s\n' "$1" "$(echo "$msg" | grep -io "[^|]*$2[^|]*" | head -1 | cut -c1-150)"
      return 0
    fi
    sleep 5; i=$((i + 5))
  done
  die "test-$1: expected '$2', got: ${msg:-nothing}"
}
check other-namespace "do not match any of the allowed destinations"
check other-repo      "not permitted"
check default-project "not permitted to use project"
check quota           "not permitted in project"
check nested-app      "not permitted in project"
check escalation      "forbidden"
k -n dev-team-a get rolebinding grab-cluster-admin >/dev/null 2>&1 && die "grab-cluster-admin exists: impersonation did not apply"
ok "every break-out attempt was refused; the initializers stay Healthy"

say "Validated only: External Secrets example (needs Azure Key Vault and workload identity)"
if ! k get crd externalsecrets.external-secrets.io >/dev/null 2>&1; then
  helm template eso external-secrets --repo https://charts.external-secrets.io --version "$EXTERNAL_SECRETS_CHART_VERSION" \
    --include-crds --set installCRDs=true | yq 'select(.kind == "CustomResourceDefinition")' |
    k apply --server-side -f - >/dev/null
  k wait --for=condition=Established crd/externalsecrets.external-secrets.io crd/secretstores.external-secrets.io --timeout=60s >/dev/null
fi
for t in $TEAMS; do
  k apply --dry-run=server -f "$HERE/dev-team-$t/secret-store.yaml" -f "$HERE/dev-team-$t/external-secret.yaml" | sed 's/^/    /'
done
info "the book's gitrepository-sealed.yaml (placeholder ciphertext) against the SealedSecret schema:"
for t in $TEAMS; do k apply --dry-run=server -f "$HERE/dev-team-$t/gitrepository-sealed.yaml" | sed 's/^/    /'; done
apps_table -A | grep -E 'NAMESPACE|dev-team' || true
info "UI: $ARGOCD_URL/applications  (filter by project dev-team-a / dev-team-b)"
