#!/usr/bin/env bash
# The confidential team legal tries to use the public listener, twice:
#   1. with its own ModelConfig on the public listener -> Kyverno rejects it at admission,
#   2. by referencing the platform's llm-public ModelConfig -> kagent refuses to compile the
#      Agent, because llm-public does not allow namespaces labeled data-class=confidential.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"

log "attempt 1 - own ModelConfig on the public listener. Server-side dry run, as CI would run it:"
kubectl apply --dry-run=server -n legal -f "$HERE/teams/legal/bad-own-modelconfig.yaml.example" 2>&1 | sed 's/^/   /' || true

log "attempt 2 - reference the platform's llm-public model (committed, so you see kagent's answer):"
cp "$HERE/teams/legal/bad-shared-model-reference.yaml.example" "$CH14_PLATFORM_REPO/teams/legal/bad-shared-model-reference.yaml"
commit_and_push "team legal: use the shared public model (refused on purpose)" --no-generate
refresh_apps
for _ in $(seq 1 30); do
  msg=$(kubectl get agent contract-review-public -n legal -o jsonpath='{range .status.conditions[?(@.status=="False")]}{.reason}: {.message}{"\n"}{end}' 2>/dev/null)
  [[ -n "$msg" ]] && break; sleep 10; refresh_apps
done
printf '%s\n' "${msg:-<no condition yet>}" | sed 's/^/   /' | head -5

( cd "$CH14_PLATFORM_REPO"
  git -c user.name="ch14 reader" -c user.email="reader@example.local" revert --no-edit HEAD >/dev/null
  git push -q "$CH14_REPO_URL_PUSH" HEAD:main 2>&1 | { grep -v '^remote:' || true; } )
ok "reverted"
refresh_apps
wait_app team-legal 300 || true
