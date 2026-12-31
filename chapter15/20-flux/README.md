# 20 – Flux CD: the GitOps toolkit

Chapter sections: *Flux CD: the GitOps toolkit*, *Bootstrapping: Flux*,
*Gitless GitOps and the air gap*, Table 15.2 (*Combining sources*, *Helm lifecycle*).

## What happens - Overview

![](../images/20-overview.png)

Architecture shown here: **every cluster runs its own Flux and pulls for itself**.
There is no hub. The Flux Operator installs and upgrades Flux from one
`FluxInstance` object on each cluster and serves the Flux Web UI.

## Run

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/20-flux`:

```bash
cd chapter15/20-flux
../02-flux-bootstrap.sh          # optional: classic "flux bootstrap" on an extra cluster "classic"
./setup-dev.sh                   # Flux Operator + FluxInstance on dev (sync from Git)
./setup-prod.sh                  # mirror the chart, publish an OCI artifact, FluxInstance on prod
./demo-1-artifactgenerator.sh    # change a value in Git: new composed artifact, Helm upgrade
./demo-2-gitless.sh              # change prod in Git, CI pushes OCI, prod pulls by digest
./demo-3-helm-lifecycle.sh       # helm list: Flux keeps real releases, Argo CD does not
```

Flux Web UI: dev http://127.0.0.1:9080 · prod http://127.0.0.1:9081.

## What each demo shows

| Demo | Unique strength from the chapter | What to look at |
|---|---|---|
| `02-flux-bootstrap.sh` | bootstrap writes to Git first; Flux manages Flux | `gotk-components.yaml` and `gotk-sync.yaml` in Gitea before anything ran in the cluster |
| `setup-dev.sh` | Flux Operator: one `FluxInstance` declares version, components, sync | `kubectl get fluxinstance -n flux-system`; the operator created GitRepository and Kustomization `flux-system` |
| 1 ArtifactGenerator | *OCI as a first-class source*; *Combining sources* (Table 15.2) | chart from OCI + values from Git → one `ExternalArtifact`; no wrapper chart, the chart is never copied into Git |
| 2 Gitless | *Gitless GitOps and the air gap* | prod has no `GitRepository`; the artifact carries the Git revision it was built from; the chart comes from the local mirror |
| 3 Helm lifecycle | *Rendering and Helm lifecycle* | `helm list` shows the Flux release with history; Argo CD's rendered app has none |
| Web UI | *Flux users do not have to work without a UI* | pipelines and status live; reconcile, suspend and resume, checked against Kubernetes RBAC |

### Web UI and RBAC

The lab runs the UI without login as user `flux-demo` in group `flux-demo-admins`, which
`manifests/flux-web-access.yaml` binds to the predefined role `flux-web-admin`. Remove that
binding and the UI is read-only: Flux has no second permission system, the UI asks
Kubernetes RBAC. For SSO see the Flux Operator documentation (Dex, Keycloak, Entra ID).

### Signing (not in the lab)

In production CI signs the artifact (`cosign sign`) and the `OCIRepository` verifies it
(`spec.verify`). Add both when you move this demo to a real registry.

## Files

| Path | Purpose |
|---|---|
| `install-operator.sh` | Flux Operator Helm chart with Web UI, on one cluster |
| `setup-dev.sh`, `setup-prod.sh` | the two clusters, Git-based and Gitless |
| `ci-publish.sh` | plays CI: `flux push artifact` of `clusters/prod` at the current Git commit, tag `latest` |
| `manifests/fluxinstance-prod.yaml` | FluxInstance with an OCI sync source |
| `manifests/flux-operator-values.yaml`, `manifests/flux-web-access.yaml` | Web UI user, RBAC, NodePort 30090 |
| `repo/` | content of the Gitea repository `flux-demo` (see `repo/README.md`) |

The Flux MCP server is in `../60-mcp`.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### FluxInstance versus `flux bootstrap`

Both install Flux and make it sync from a source. They differ in where Flux's own
configuration lives:

| | `flux bootstrap` (`02-flux-bootstrap.sh`) | Flux Operator (`setup-dev.sh`) |
|---|---|---|
| first step | writes `gotk-components.yaml` and `gotk-sync.yaml` to Git | installs the operator with Helm |
| Flux version | in the generated YAML in Git | one field in the `FluxInstance` |
| upgrade | run `bootstrap` again, it commits new YAML | change the version in the `FluxInstance` |
| sync source | GitRepository written by bootstrap | `spec.sync` in the `FluxInstance`: Git or OCI |

On prod the `FluxInstance` syncs from an OCI artifact instead of Git. With `bootstrap` that is
not a one-field change.

![Flux Operator Web UI on dev](../screenshots/flux-01-dev-overview.png)

### ArtifactGenerator: what "Merge" produces

The ArtifactGenerator copies the chart from the OCI source and merges two values files from Git
into the chart's own `values.yaml`. The later file wins:

| Layer | `replicaCount` | `ui.message` | `ui.color` |
|---|---|---|---|
| chart default `values.yaml` | 1 | (chart default) | (chart default) |
| `values/podinfo/values.yaml` | 1 | `delivered by Flux` | `#5468ff` |
| `values/podinfo/values-dev.yaml` | | `dev: chart from OCI, values from Git, ...` | |
| **result in the artifact** | **1** | **`dev: chart from OCI, ...`** | **`#5468ff`** |

The result is an `ExternalArtifact`: the chart with the merged defaults. The HelmRelease points
at it with `chartRef`. No wrapper chart, and the chart is never copied into Git. Demo 1 changes
a value in Git, a new artifact appears, and Helm upgrades the release.

![ArtifactGenerator: generated 1 artifact](../screenshots/flux-02-artifactgenerator.png)

![The sources behind the HelmRelease](../screenshots/flux-06-dev-graph.png)

### Gitless: how a commit reaches prod without Git in the cluster

| Step | Where | What happens |
|---|---|---|
| 1 | Gitea | someone commits a change to `clusters/prod` |
| 2 | CI (`ci-publish.sh`) | `flux push artifact` packs `clusters/prod` as an OCI artifact, tags it with the short commit SHA and `latest`, and records the Git source and revision in the artifact metadata |
| 3 | kind-prod | the `FluxInstance` syncs from `oci://kind-registry:5000/flux-demo/prod`, tag `latest`; Flux resolves the tag to a digest and applies the new content |

prod needs read access to the registry, nothing else: no Git credential, no route to Gitea.
For an air gap that is the point. For an audit you can still answer "which commit is running?"
from the artifact metadata.

![prod syncs from oci://, no Git](../screenshots/flux-04-prod-gitless-overview.png)

![Artifact metadata: Git revision and source](../screenshots/flux-05b-prod-oci-origin.png)

### Helm lifecycle: a real release or rendered YAML

| | Flux HelmRelease | Argo CD with a Helm source |
|---|---|---|
| how it installs | runs Helm: install, upgrade | runs `helm template` and applies the YAML |
| `helm list` | shows the release | shows nothing |
| `helm history` | revision 1 superseded, revision 2 deployed, ... | no history |
| Helm hooks and rollback | Helm semantics (`helm rollback` works) | Argo CD maps hooks to sync phases; roll back with a Git revert or Argo CD's own history |

Neither is wrong. It matters when a chart relies on hooks, or when operators expect to find
releases with `helm list`.

![Real Helm release history](../screenshots/flux-03b-helmrelease-history.png)

![helm list: who leaves a release](../screenshots/flux-07-helm-lifecycle-terminal.png)
