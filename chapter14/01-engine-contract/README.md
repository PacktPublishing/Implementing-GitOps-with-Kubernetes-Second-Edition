# 01 – GitOps as the engine contract

> Chapter section: *GitOps as the engine contract*, *Security at scale*

> **This is a warm-up.** Before the AI topics start, get to know the environment and the GitOps loop: where the platform repository lives, how a catalog service is enabled, how a team folder becomes an application, and how a rollback works. Take your time here. Look at each commit in Gitea and each sync in Argo CD. Every later example uses the same mechanics.

Different people change the platform for different reasons, yet every change takes the same path: a commit, a review, and the GitOps engine delivering it. This example plays three of the four rows of *Table 14.1* on your local hub and ends with a rollback that is nothing more than `git revert`. (The fourth row, a node OS fix, belongs to layer 0 and needs real hardware.)

## What happens

| Script | Who | The commit | What the engine does |
|---|---|---|---|
| `1-new-platform-capability.sh` | Platform team | Adds the `ch14-engine-contract` catalog and sets `team-onboarding` and `hello-service` to `enabled` in `config.yaml` | kubara renders the values, the ApplicationSets pick up the new labels, Argo CD installs both services |
| `2-new-team-workload.sh` | A team (or an agent) | Adds `teams/payments/` | The `team-onboarding` ApplicationSet creates `team-payments` and deploys the folder into namespace `payments` |
| `3-security-patch.sh` | Security or platform team, often a bot | Bumps `podinfo` from 6.9.2 to 6.9.3 in the catalog chart | Every cluster with `hello-service` enabled rolls to the patched version |
| `4-rollback.sh` | Anyone | `git revert` of the patch commit | Argo CD rolls back to 6.9.2 |

```bash
# Run from: chapter14/01-engine-contract/
./1-new-platform-capability.sh
./2-new-team-workload.sh
./3-security-patch.sh          # or: ./3-security-patch.sh 6.10.0
./4-rollback.sh
```

possible output from 2-new-team-workload.sh

```bash
✓ pushed: team payments: first workload (a0d888f)
==> waiting for Argo CD application team-payments
✓ team-payments is Synced/Healthy
NAME                    READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/hello   1/1     1            1           10s

NAME                         DATA   AGE
configmap/kube-root-ca.crt   1      10s
configmap/team               2      10s
configmap/team-info          2      10s
```

possible output from 3-security-patch.sh

```bash
✓ pushed: security: bump podinfo in hello-service to 6.9.3 (82fc760)
==> waiting for the new image
==> waiting for Argo CD application ch14-hub-hello-service
✓ ch14-hub-hello-service is Synced/Healthy
NAME                    IMAGE
hello-service-podinfo   ghcr.io/stefanprodan/podinfo:6.9.3
```

possible output from 4-rollback.sh

```bash
==> reverting 82fc760: security: bump podinfo in hello-service to 6.9.3
remote: . Processing 1 references
remote: Processed 1 references in total
==> waiting for Argo CD application ch14-hub-hello-service
✓ ch14-hub-hello-service is Synced/Healthy
NAME                    IMAGE
hello-service-podinfo   ghcr.io/stefanprodan/podinfo:6.9.2
6e9315c (HEAD -> main) Revert "security: bump podinfo in hello-service to 6.9.3"
82fc760 security: bump podinfo in hello-service to 6.9.3
a0d888f team payments: first workload
d3d8573 platform: add team onboarding and hello-service from the ch14 catalog
d10d42a kubara local hub (ch14-hub)
```

## The catalog

[`catalog/`](catalog) is a regular kubara catalog. You can copy its layout for your own services:

```
catalog/
├── Catalog.yaml                                   # name + version of the catalog
├── services/
│   ├── team-onboarding.yaml                       # ServiceDefinition with a configSchema
│   └── hello-service.yaml
├── platform-components/helm/<service>/            # the chart (an umbrella chart around upstream)
└── platform-configs/helm/<service>/
    └── values.generated.yaml.tplt                 # Go template, rendered per cluster by kubara
```

**team-onboarding** is the piece every later example relies on. It is an ApplicationSet with a Git *files* generator over `teams/*/team.yaml`:

```yaml
# teams/payments/team.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: team
data:
  team: payments
  dataClass: internal
```

Each team folder becomes one Argo CD Application named `team-<folder>`, deployed into a namespace of the same name. `data.team` and `data.dataClass` become namespace labels (`kubara.io/team`, `data-class`). Kueue queues (example 02), network policies (example 04), and admission policies (examples 05 and 06) select on those labels. Changing the data class is a reviewed commit, just like any other change.

## Diagrams

Four kinds of change, one path:

```mermaid
flowchart LR
    accTitle: Four kinds of change, one path
    accDescr: Platform team, team, security bot and rollback all commit to Gitea; Argo CD applies every change.
    P["platform team<br/>status: enabled in config.yaml"] --> COMMIT
    T["team or agent<br/>teams/payments/"] --> COMMIT
    S["security bot<br/>chart version bump"] --> COMMIT
    R["anyone<br/>git revert"] --> COMMIT
    COMMIT["commit + push"] --> GIT[("Gitea<br/>platform repo")]
    GIT --> ARGO["Argo CD"]
    ARGO --> CLUSTER["cluster"]
```

How one line in `config.yaml` becomes a running service, and how a team folder becomes an application:

```mermaid
flowchart TB
    accTitle: From config.yaml and team folders to Argo CD applications
    accDescr: An enabled service becomes a cluster secret label that an ApplicationSet selects; a team.yaml becomes an Application with team and data-class labels.
    CFG["config.yaml<br/>services.hello-service.status: enabled"] --> GEN["kubara generate"]
    GEN --> LBL["cluster secret label<br/>hello-service: enabled"]
    GEN --> VAL["platform-configs/.../values.generated.yaml"]
    LBL --> AS["ApplicationSet hello-service<br/>cluster generator selects the label"]
    VAL --> AS
    AS --> APP["Application ch14-hub-hello-service"]

    TEAM["teams/payments/team.yaml<br/>team: payments, dataClass: internal"] --> TAS["ApplicationSet teams<br/>git files generator"]
    TAS --> TAPP["Application team-payments<br/>namespace payments<br/>labels kubara.io/team, data-class"]
```

## Learnings

- **A catalog entry plus one line in `config.yaml` is a platform capability.** You don't write an Argo CD Application by hand. kubara turns `status: enabled` into a cluster-secret label, and the generated ApplicationSet does the rest.
- **The service name is reserved for kubara's ApplicationSet.** The first version of this chart created its own ApplicationSet named `team-onboarding`. Argo CD then reported `SharedResourceWarning` and refused to sync. Give objects inside your chart a different name (here: `teams`).
- **Make the generator's input file a real Kubernetes object.** The first `team.yaml` was plain YAML, excluded with `source.directory.exclude`. Setting `directory` forces Argo CD into directory mode, and Kustomize folders (example 03) then failed with `failed to discover server resources for group version kustomize.config.k8s.io/v1beta1`. As a ConfigMap, `team.yaml` is valid in every folder type, and the team's metadata shows up in the cluster too. (Kustomize folders list it under `resources`.)
- **Escape Argo CD templates inside Helm.** ApplicationSet templates use `{{ }}` too. Wrap them in Helm raw strings, for example ``{{ `'{{ .path.basename }}'` }}``.
- **`kubara generate` copies catalog charts into `platform-components/`.** A security patch therefore changes two places in the repository: the catalog source and the generated copy. Both are in the same commit, so the revert restores both.
- **A rollback is a commit.** You don't need a special procedure, a `helm rollback`, or cluster access. The audit trail shows the patch and its revert next to each other.
- **In production, Renovate opens step 3 for you.** kubara's `init` already creates a `renovate.json`. Pin chart versions in the catalog, and every security fix becomes a reviewed pull request.

## Files

- [`catalog/`](catalog) – the `ch14-engine-contract` kubara catalog
- [`teams/payments/`](teams/payments) – a team folder with `team.yaml` and a small workload
