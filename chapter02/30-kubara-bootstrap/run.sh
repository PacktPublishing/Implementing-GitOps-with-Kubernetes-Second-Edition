#!/usr/bin/env bash
# Example 30: the kubara local evaluation from the book ("Bootstrapping a local GitOps platform
# with kubara"), end to end, with the upstream kubara release (tested: v0.19.0, see versions.env):
#   kubara init --local; kubara generate --helm; git push; kubara bootstrap --local ch02-kubara
# A local Gitea container (ch02-gitea) plays the book's "empty Git repository". The repository
# is public, so no GITOPS_* credentials are needed. The book's cluster name test-cluster becomes
# ch02-kubara (set in config.yaml after kubara init).
#
# NEEDS A HUMAN: `sudo cloud-provider-kind` must run in another terminal. kubara
# waits for a LoadBalancer IP for Traefik, and only cloud-provider-kind assigns it.
# The script stops with exit code 2 if it is not running.
#
#   ./run.sh          bootstrap (idempotent; reuses the cluster and the repository)
#   ./run.sh prepare  only Gitea and the platform repository (no human needed)
#   ./run.sh check    only verify Argo CD and its applications
#   ./run.sh ui       start the Argo CD port-forward on 127.0.0.1:18204 and print the login
#   ./run.sh delete   delete the cluster ch02-kubara, the Gitea container and .work/kubara-platform
#
# Takes 10-20 minutes (image pulls). The cluster needs about 4 GB of Docker memory.
source "$(cd "$(dirname "$0")/.." && pwd)/00-lab/lib.sh"
need docker kind kubectl helm git curl yq openssl
GITEA_USER=kubara
GITEA_PASS_FILE="$WORK_DIR/gitea-password"
ARGO_PASS_FILE="$WORK_DIR/argocd-password"
REPO_URL_IN_CLUSTER="http://$GITEA_CONTAINER:3000/$GITEA_USER/platform.git"
kk() { kubectl --kubeconfig "$KUBARA_KCFG" --context "$KUBARA_CTX" "$@"; }

case "${1:-}" in
  delete)
    stop_port_forward argocd
    if cluster_exists "$KUBARA_CLUSTER"; then kind delete cluster --name "$KUBARA_CLUSTER" --kubeconfig "$WORK_DIR/delete.kubeconfig"; fi
    rm -f "$WORK_DIR/delete.kubeconfig"
    docker rm -f "$GITEA_CONTAINER" >/dev/null 2>&1 || true
    rm -rf "$KUBARA_REPO" "$GITEA_PASS_FILE" "$ARGO_PASS_FILE" "$WORK_DIR/kubara-bootstrap.kubeconfig"
    ok "removed $KUBARA_CLUSTER, $GITEA_CONTAINER and .work/kubara-platform"; exit 0 ;;
esac

check() {
  say "Argo CD in $KUBARA_CLUSTER"
  kk -n argocd rollout status deploy/argocd-server --timeout=600s
  kk -n argocd rollout status deploy/argocd-repo-server --timeout=300s
  say "Argo CD applications (waiting up to 15 minutes for Synced/Healthy)"
  local bad=""
  for _ in $(seq 1 90); do
    bad=$(kk -n argocd get applications.argoproj.io -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.sync.status}{" "}{.status.health.status}{"\n"}{end}' 2>/dev/null | awk '$2!="Synced" || $3!="Healthy"' || true)
    [[ -z "$bad" ]] && kk -n argocd get applications.argoproj.io >/dev/null 2>&1 && break
    sleep 10
  done
  kk -n argocd get applications.argoproj.io -o custom-columns=APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision
  [[ -z "$bad" ]] || { warn "not Synced/Healthy yet:"; echo "$bad" | sed 's/^/      /'; return 1; }
  ok "all Argo CD applications are Synced and Healthy"
}

ui() {
  port_forward argocd "$PORT_ARGOCD" kubectl --kubeconfig "$KUBARA_KCFG" --context "$KUBARA_CTX" -n argocd port-forward --address 127.0.0.1 svc/argocd-server "$PORT_ARGOCD:443"
  info "Argo CD UI: https://127.0.0.1:$PORT_ARGOCD/argocd (self-signed certificate)"
  info "login: user wizard, password in $ARGO_PASS_FILE"
  info "stop it with: kill \$(cat $WORK_DIR/pf-argocd.pid)"
}

[[ "${1:-}" == "check" ]] && { check; exit $?; }
[[ "${1:-}" == "ui" ]] && { ui; exit 0; }

# --- human step ---------------------------------------------------------------
if [[ "${1:-}" != "prepare" ]] && ! pgrep -x cloud-provider-kind >/dev/null 2>&1; then
  warn "cloud-provider-kind is not running. This step needs a human:"
  info "open a second terminal and run:  sudo cloud-provider-kind"
  info "then run this script again."
  exit 2
fi

# --- kubara ---------------------------------------------------------------------
command -v "$KUBARA_BIN" >/dev/null 2>&1 || die "kubara not found: brew tap kubara-io/tap && brew install kubara (or README.md, \"If the kubara steps fail\")"
KV=$(kubara_version)
version_ge "${KV:-0}" "$KUBARA_VERSION" || die "kubara ${KV:-unknown} is older than the tested $KUBARA_VERSION: brew upgrade kubara"
[[ "$KV" == "$KUBARA_VERSION" ]] || warn "kubara $KV is newer than the tested $KUBARA_VERSION; flags may have changed (see https://docs.kubara.io)"
info "kubara v$KV ($(command -v "$KUBARA_BIN"))"

# --- 1. Git server --------------------------------------------------------------
docker network inspect kind >/dev/null 2>&1 || docker network create kind >/dev/null
mkdir -p "$WORK_DIR"
[[ -s "$GITEA_PASS_FILE" ]] || { randpw >"$GITEA_PASS_FILE"; chmod 600 "$GITEA_PASS_FILE"; }
GITEA_PASS=$(cat "$GITEA_PASS_FILE")
if ! docker ps --format '{{.Names}}' | grep -x "$GITEA_CONTAINER" >/dev/null; then
  say "docker run $GITEA_CONTAINER ($GITEA_IMAGE) on the kind network, 127.0.0.1:$PORT_GITEA"
  docker rm -f "$GITEA_CONTAINER" >/dev/null 2>&1 || true
  docker run -d --name "$GITEA_CONTAINER" --network kind -p "127.0.0.1:$PORT_GITEA:3000" \
    -e GITEA__security__INSTALL_LOCK=true \
    -e GITEA__server__ROOT_URL="http://$GITEA_CONTAINER:3000/" \
    -e GITEA__repository__ENABLE_PUSH_CREATE_USER=true \
    -e GITEA__repository__DEFAULT_PUSH_CREATE_PRIVATE=false \
    -e GITEA__service__DISABLE_REGISTRATION=true \
    "$GITEA_IMAGE" >/dev/null
  for _ in $(seq 1 60); do curl -sf "http://127.0.0.1:$PORT_GITEA/api/healthz" >/dev/null && break; sleep 2; done
  docker exec -u git "$GITEA_CONTAINER" gitea admin user create --username "$GITEA_USER" \
    --password "$GITEA_PASS" --email "$GITEA_USER@example.local" --admin --must-change-password=false >/dev/null
fi
ok "Gitea: http://127.0.0.1:$PORT_GITEA (user $GITEA_USER, password in .work/gitea-password)"
PUSH_URL="http://$GITEA_USER:$GITEA_PASS@127.0.0.1:$PORT_GITEA/$GITEA_USER/platform.git"

# --- 2. Platform repository -----------------------------------------------------
mkdir -p "$KUBARA_REPO"; cd "$KUBARA_REPO"
if [[ ! -f config.yaml ]]; then
  # The book clones your repository first; kubara init reads the URL of the remote "origin".
  git init -q -b main
  git remote add origin "$REPO_URL_IN_CLUSTER"
  say "kubara init --local (catalogs from versions.env)"
  # (the ${a[@]+...} form keeps empty arrays safe with set -u in macOS Bash 3.2)
  cat_args=(); [[ -n "${KUBARA_GENERAL_CATALOG:-}" ]] && cat_args=(--catalog "$KUBARA_GENERAL_CATALOG")
  boot_args=(); [[ -n "${KUBARA_BOOTSTRAP_CATALOG:-}" ]] && boot_args=(--bootstrap-catalog "$KUBARA_BOOTSTRAP_CATALOG")
  "$KUBARA_BIN" ${cat_args[@]+"${cat_args[@]}"} init --local ${boot_args[@]+"${boot_args[@]}"} >"$WORK_DIR/kubara-init.log" 2>&1 || { cat "$WORK_DIR/kubara-init.log"; die "kubara init failed"; }
  say "config.yaml: cluster name test-cluster -> $KUBARA_CLUSTER"
  yq -i ".spec.hub.name = \"$KUBARA_CLUSTER\" | .spec.hub.dnsName = \"$KUBARA_CLUSTER-local.traefik.me\"" config.yaml
  say "kubara generate --helm"
  "$KUBARA_BIN" generate --helm >"$WORK_DIR/kubara-generate.log" 2>&1 || { cat "$WORK_DIR/kubara-generate.log"; die "kubara generate failed"; }
fi
[[ "$(yq -r '.spec.hub.name' config.yaml)" == "$KUBARA_CLUSTER" ]] || die "config.yaml has another cluster name; run ./run.sh delete first"
info "config.yaml: $(yq -r '.apiVersion' config.yaml), cluster $(yq -r '.spec.hub.name' config.yaml), repo $(yq -r '.spec.gitops.repo.git.components.url' config.yaml)"
info "catalogs: $(yq -r '.spec.hub.catalogs | join(", ")' config.yaml), bootstrap: $(yq -r '.spec.bootstrapCatalog // "kubara default"' config.yaml)"
info "enabled: $(yq -r '.spec.hub.services | to_entries | map(select(.value.status == "enabled") | .key) | join(" ")' config.yaml)"

push() {
  git add -A
  if ! git diff --cached --quiet; then git -c user.name="ch02 reader" -c user.email="reader@example.local" commit -qm "$1"; fi
  git push -q "$PUSH_URL" HEAD:main 2>&1 | { grep -v '^remote:' || true; }
  ok "pushed: $1 ($(git rev-parse --short HEAD))"
}
push "kubara init --local ($KUBARA_CLUSTER)"
if [[ "${1:-}" == "prepare" ]]; then
  info "repository: http://127.0.0.1:$PORT_GITEA/$GITEA_USER/platform (Argo CD uses $REPO_URL_IN_CLUSTER)"
  ok "prepared; next: sudo cloud-provider-kind (human), then ./run.sh"; exit 0
fi

# --- 3. Bootstrap ---------------------------------------------------------------
if cluster_exists "$KUBARA_CLUSTER" && kk -n argocd get deploy argocd-server >/dev/null 2>&1; then
  info "cluster $KUBARA_CLUSTER with Argo CD exists, skipping kubara bootstrap"
else
  [[ -s "$ARGO_PASS_FILE" ]] || { randpw >"$ARGO_PASS_FILE"; chmod 600 "$ARGO_PASS_FILE"; }
  say "kubara bootstrap --local $KUBARA_CLUSTER (creates kind cluster $KUBARA_CLUSTER, 10-20 minutes)"
  info "kubara writes the kubeconfig to .work/kubara-platform/.local/kind.kubeconfig"
  # ARGOCD_PASSWORD sets the wizard password (kubara generates one if it is empty).
  # KUBECONFIG points to a file in .work/, so ~/.kube/config and its current context stay untouched.
  set +e
  ARGOCD_PASSWORD="$(cat "$ARGO_PASS_FILE")" KUBECONFIG="$WORK_DIR/kubara-bootstrap.kubeconfig" \
    "$KUBARA_BIN" bootstrap --local "$KUBARA_CLUSTER" </dev/null 2>&1 | tee "$WORK_DIR/bootstrap.log" | sed -E 's/\x1b\[[0-9;]*m//g' | grep -E ' (INF|WRN|ERR|FTL) ' | cut -c1-160
  rc=${PIPESTATUS[0]}
  set -e
  [[ "$rc" == 0 ]] || die "kubara bootstrap failed (exit $rc), see .work/bootstrap.log"
fi

# The bootstrap may rewrite config.yaml and Helm values; Argo CD sees them only after a push.
push "kubara bootstrap --local ($KUBARA_CLUSTER)"
for a in $(kk -n argocd get applications.argoproj.io -o name 2>/dev/null); do
  kk -n argocd annotate "$a" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
done
check
ui
