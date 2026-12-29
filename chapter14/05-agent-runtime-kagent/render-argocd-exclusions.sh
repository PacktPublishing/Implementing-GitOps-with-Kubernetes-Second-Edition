#!/usr/bin/env bash
# Prints a values file that keeps kubara's Argo CD resource exclusions and appends the
# runtime objects of this chapter. resource.exclusions is one string, so we must repeat
# the existing list instead of adding to it.
#
# Agent Substrate needs no entry: actors, sessions and snapshots are not Kubernetes objects
# at all, they live in Substrate's own API and database. Kueue's Workloads are.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
existing=$(yq '.argo-cd.configs.cm."resource.exclusions"' "$CH14_PLATFORM_REPO/platform-components/helm/argo-cd/values.yaml")
cat <<EOT
# Added by chapter 14, example 05. Git holds the intent; these objects hold runtime state.
argo-cd:
  configs:
    cm:
      resource.exclusions: |
$(printf '%s\n' "$existing" | sed 's/^/        /')
        ### Chapter 14: queue runtime state (one Workload per submitted job). Never in Git, never tracked.
        - apiGroups: ["kueue.x-k8s.io"]
          kinds: ["Workload"]
          clusters: ["*"]
EOT
