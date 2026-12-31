#!/usr/bin/env bash
# Deletes the lab completely: clusters, Git server and registry.
source "$(dirname "$0")/lib.sh"
for c in hub dev prod openriti; do kind delete cluster --name "$c" 2>/dev/null || true; done
docker rm -f gitea kind-registry >/dev/null 2>&1 || true
rm -rf "$CH15_DIR/.work"
say "Lab removed"
