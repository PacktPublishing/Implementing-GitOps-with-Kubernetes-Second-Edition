#!/usr/bin/env bash
# Prints a login token for the Sveltos dashboard (http://127.0.0.1:8082).
source "$(dirname "$0")/../00-lab/lib.sh"
kubectl --context "$HUB" -n projectsveltos create token platform-operator --duration=24h
