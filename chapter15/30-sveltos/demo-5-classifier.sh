#!/usr/bin/env bash
# Demo 5: classification. A Classifier labels clusters that run Flux; a profile
# selects that label. This needs the sveltos-agent, as the chapter explains.
source "$(dirname "$0")/../00-lab/lib.sh"
DIR="$(cd "$(dirname "$0")" && pwd)"
say "Apply the Classifier has-flux and the profile flux-readers"
kubectl --context "$HUB" apply -f "$DIR/manifests/classifier.yaml" >/dev/null
for _ in $(seq 1 40); do
  [[ -n $(kubectl --context "$HUB" get sveltosclusters -A -l flux=present -o name) ]] && break; sleep 3
done
say "Labels set by the classifier (only clusters with Flux CRDs, see 20-flux)"
kubectl --context "$HUB" get sveltosclusters -A -L env,flux | sed 's/^/    /'
sleep 10
for c in "$DEV" "$PROD"; do
  printf '    %-10s clusterrole flux-readers: %s\n' "$c" "$(kubectl --context "$c" get clusterrole flux-readers -o name 2>/dev/null || echo -)"
done
info "Without the sveltos-agent the label flux=present is never set, and flux-readers finds no cluster."
info "Profiles that match labels you set yourself (like env) do not need it."
