#!/usr/bin/env bash
# Rollback is not a special procedure. It is `git revert` of the commit that broke something.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub

( cd "$CH14_PLATFORM_REPO"
  sha=$(git log --format=%h --grep='^security: bump podinfo' -n1)
  [[ -n "$sha" ]] || die "no security patch commit found - run 3-security-patch.sh first"
  log "reverting $sha: $(git log --format=%s -n1 "$sha")"
  revert_and_push "$sha" )
refresh_apps
for _ in $(seq 1 60); do
  img=$(kubectl get deploy -n hello-service -o jsonpath='{.items[0].spec.template.spec.containers[0].image}')
  [[ "$img" == *":6.9.2" ]] && break; sleep 10; refresh_apps
done
wait_app "${CH14_HUB}-hello-service"
kubectl get deploy -n hello-service -o custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image
( cd "$CH14_PLATFORM_REPO" && git log --oneline -n 5 )
