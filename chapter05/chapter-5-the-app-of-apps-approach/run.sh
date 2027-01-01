#!/usr/bin/env bash
# The app of apps approach, and the ApplicationSet that replaces it at scale.
#   ./run.sh         app-of-app, app-of-apps, then the simple-webapp ApplicationSet (RollingSync)
#   ./run.sh clean   delete the Applications, the ApplicationSet and their namespaces
source "$(dirname "$0")/../00-lab/lib.sh"
require_lab
HERE="$CH05_DIR/$EX_APPOFAPPS"

if [ "${1:-}" = "clean" ]; then
  k -n argocd delete applications.argoproj.io app-of-app app-of-apps --ignore-not-found
  k -n argocd delete applicationset simple-webapp --ignore-not-found
  # preserveResourcesOnDeletion keeps the generated apps' workloads: remove them explicitly.
  k -n argocd delete applications.argoproj.io in-cluster-simple-webapp ch05-prod-simple-webapp --ignore-not-found
  k delete ns app-of-app app-of-apps simple-webapp --ignore-not-found --wait=false
  kp delete ns simple-webapp --ignore-not-found --wait=false
  exit 0
fi

push_book >/dev/null

say "app-of-app: one Application, one folder (directory.recurse: false)"
apply_local "$HERE/app-of-app/application.yaml"
wait_app app-of-app
k -n app-of-app get deploy,svc | sed 's/^/    /'

say "app-of-apps: one Application, a tree of folders (directory.recurse: true)"
apply_local "$HERE/app-of-apps/application.yaml"
wait_app app-of-apps
k -n app-of-apps get deploy | sed 's/^/    /'
info "Add a folder simple-webapp-4 under app-of-apps/simple-webapps and the same Application deploys it."
pause "next: ApplicationSet"

say "ApplicationSet simple-webapp: cluster generators (env=dev, staging, prod) and RollingSync"
info "clusters in Argo CD: in-cluster (env=dev), ch05-prod (env=prod); no cluster has env=staging"
apply_local "$HERE/applicationsets/simple-webapp-applicationset.yaml"
wait_exists -n argocd applications.argoproj.io in-cluster-simple-webapp
wait_exists -n argocd applications.argoproj.io ch05-prod-simple-webapp
wait_app in-cluster-simple-webapp
wait_app ch05-prod-simple-webapp
info "RollingSync steps (status.applicationStatus of the ApplicationSet):"
k -n argocd get applicationset simple-webapp -o json |
  jq -r '.status.applicationStatus[]? | "    step \(.step)  \(.application)  \(.status)  \(.message)"'
k -n simple-webapp get deploy | sed 's/^/    in-cluster: /'
kp -n simple-webapp get deploy | sed 's/^/    ch05-prod:  /'
apps_table
ok "app of apps and ApplicationSet deployed"
info "UI: $ARGOCD_URL/applications  (app-of-app, app-of-apps, in-cluster-simple-webapp, ch05-prod-simple-webapp)"
