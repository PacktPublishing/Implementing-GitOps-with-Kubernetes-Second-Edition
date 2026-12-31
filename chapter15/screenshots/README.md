# Screenshots of the demos

Taken on 31 December 2026 from a fresh lab (`make lab`, then each folder's setup and demos), with
Argo CD 3.6.7, Flux 2.10.2 with Flux Operator 0.66.0, Sveltos 1.19.1 and Kargo 1.12.10.
UI screenshots are 3200 px wide (1600 × 1000 at 2×). `*-terminal.png` images are rendered from
the real output of the demo scripts.

## Argo CD (`10-argocd`): one hub, the application delivery product

| File | Shows | Chapter |
|---|---|---|
| `argocd-01-applications.png` | the applications from the root app: dev, prod, hydrated | Argo CD |
| `argocd-02-resource-tree.png` | resource tree of podinfo-prod on the remote cluster | Argo CD: the UI |
| `argocd-03-clusters.png` | the hub reaches dev and prod (cluster secrets) | architecture: hub-and-spoke |
| `argocd-04-applicationset.png` | ApplicationSet with its two generated applications | ApplicationSets |
| `argocd-05-progressive-sync-dev-first.png` | rollout step 1: dev progressing, prod not yet | progressive sync |
| `argocd-05b-progressive-sync-list.png` | the same moment as a list: dev Progressing, prod OutOfSync | progressive sync |
| `argocd-06-progressive-sync-terminal.png` | the order over time, step by step | progressive sync |
| `argocd-07-sync-window-denied.png` | prod OutOfSync, *Sync operation blocked by sync window* | sync windows |
| `argocd-07b-sync-window-project.png` | the active deny window in project team-a | sync windows |
| `argocd-08-source-hydrator.png` | *Hydrated from main to environments/dev* | source hydrator |
| `argocd-09-hydrated-commit-gitea.png` | the hydrator's commit: a one-line diff in rendered YAML | source hydrator, rendered manifests |
| `argocd-10-rbac-terminal.png` | alice: get and sync yes, delete no | RBAC and multi-tenancy |

## Flux CD (`20-flux`): one Flux per cluster, the GitOps toolkit

| File | Shows | Chapter |
|---|---|---|
| `flux-01-dev-overview.png` | Flux Operator Web UI on dev: syncs from Git | Flux Operator, Web UI (one per cluster) |
| `flux-02-artifactgenerator.png` | ArtifactGenerator: *generated 1 artifact(s)* | ArtifactGenerator |
| `flux-03-helmrelease-dev.png` | HelmRelease from the ExternalArtifact | ArtifactGenerator, Helm |
| `flux-03b-helmrelease-history.png` | real Helm release history: v1 superseded, v2 deployed | rendering and Helm lifecycle |
| `flux-04-prod-gitless-overview.png` | Web UI on prod: syncs from `oci://`, no Git | Gitless GitOps |
| `flux-05-prod-oci-source.png` | the OCIRepository prod pulls | Gitless GitOps, air gap |
| `flux-05b-prod-oci-origin.png` | artifact metadata: Git revision and source it was built from | Gitless GitOps: audit trail |
| `flux-06-dev-graph.png` | GitRepository → Kustomization → HelmRelease, ArtifactGenerator, OCIRepository | Flux toolkit |
| `flux-07-helm-lifecycle-terminal.png` | `helm list`: Flux and Sveltos leave releases, Argo CD does not | rendering and Helm lifecycle |
| `flux-08-gitless-terminal.png` | CI pushes an OCI artifact, prod pulls it, origin points to Git | Gitless GitOps |

## Sveltos (`30-sveltos`): one hub, the fleet manager

| File | Shows | Chapter |
|---|---|---|
| `sveltos-01-overview.png` | dashboard overview | Sveltos dashboard |
| `sveltos-02-clusters.png` | registered clusters with their labels | label-based matching |
| `sveltos-03-profiles.png` | ClusterProfiles by tier | profiles |
| `sveltos-03b-profile-detail.png` | fleet-podinfo: sync mode with drift detection, matching clusters | templating, drift |
| `sveltos-04-cluster-prod.png` | add-ons on prod and the profile that delivered each | fleet view |
| `sveltos-05-promotion-awaiting-approval.png` | promotion list: dev done, prod *Waiting for approval* | ClusterPromotion |
| `sveltos-05b-promotion-detail-awaiting.png` | stages dev → manual → prod | ClusterPromotion |
| `sveltos-06-promotion-deploying-prod.png` | after approval: prod being provisioned | ClusterPromotion |
| `sveltos-07-promotion-upgrade-awaiting.png` | new version 6.9.4: again dev first, prod waits | ClusterPromotion |
| `sveltos-07b-promotion-completed.png` | *Every stage is done* | ClusterPromotion |
| `sveltos-08-promotion-terminal.png` | start and approve on the command line | ClusterPromotion |
| `sveltos-09-events.png` | EventTrigger tenant-guardrails | event-driven |
| `sveltos-10-events-terminal.png` | labelled namespace → quota, limits, network policy | event-driven |
| `sveltos-11-classifiers.png` | Classifier has-flux on two clusters | agents and classifiers |
| `sveltos-12-mcp-terminal.png` | 28 MCP tools; a free tool answers, a licensed one needs a licence | MCP support compared |
| `sveltos-13-dashboard-mcp-verify.png` | dashboard MCP without a licence: installation check | MCP support compared |
| `sveltos-14-dashboard-mcp-debug-cluster.png` | dashboard MCP: cluster diagnosis; label `flux: present` from the classifier | MCP, classifiers |
| `sveltos-15-dashboard-mcp-diagnose-failed.png` | dashboard MCP diagnoses a failed deployment (chart version 9.9.9 not found); **Figure 15.5** | MCP support compared |

## Kargo + Argo CD (`40-kargo`): fleet promotion

| File | Shows |
|---|---|
| `kargo-01-pipeline-freight-discovered.png` | Warehouse found podinfo 6.9.3 |
| `kargo-02-dev-has-6.9.3.png` | 6.9.3 in dev |
| `kargo-03-prod-has-6.9.3.png` | the same Freight in prod |
| `kargo-04-new-freight-6.9.4.png` | new Freight 6.9.4 appears |
| `kargo-05-dev-6.9.4-prod-6.9.3.png` | dev on 6.9.4, prod still on 6.9.3 |
| `kargo-06-prod-6.9.4.png` | both stages on 6.9.4 |
| `kargo-08-argocd-apps.png` | Argo CD apps follow `stage/dev` and `stage/prod` |
| `kargo-09-gitea-stage-branches.png` | `stage/dev`, `stage/prod` and one `kargo/promotion/...` branch per prod promotion |
| `kargo-10-promote-terminal.png` | soak time refusal, pull request with the rendered diff, reject, approve |
| `kargo-11-pr-open-gitea.png` | the pull request Kargo opened: *Merge to approve, close to reject* |
| `kargo-12-pr-rendered-diff.png` | the rendered change a reviewer sees: one image line |
| `kargo-13-prod-waiting-for-pr.png` | prod stage: *Promoting*, *Waiting for PR Approval* |
| `kargo-14-prod-rejected.png` | after closing the pull request: prod *Failed*, still on 6.9.3 |
| `kargo-15-prod-stage-promotions.png` | prod promotion history: succeeded, failed (rejected), succeeded; each with its PR |

## Argo CD + Sveltos (`50-argocd-plus-sveltos`): the two stack

| File | Shows |
|---|---|
| `stack-01-argocd-platform-tree.png` | Argo CD manages Sveltos and the profiles |
| `stack-02-argocd-sveltos-profiles.png` | Argo CD holds one ClusterProfile (and its summaries) |
| `stack-03-sveltos-delivered-addon.png` | Sveltos delivered kube-state-metrics to dev |
| `stack-04-cache-terminal.png` | one object in Argo CD, 7 objects per cluster; a change through Git |

## OpenRiti (`60-openriti`)

| File | Shows |
|---|---|
| `openriti-01-portal-greeter.png` | the component in the portal: deployed to development and production, relation to the ClusterComponentType `service` |
| `openriti-02-portal-deploy.png` | deploy view: development → production, the release per environment |
| `openriti-03-promotion-status.png` | `demo-3-promote.sh status`: both environments on the same release, production with 2 replicas |

## MCP (`70-mcp`)

| File | Shows |
|---|---|
| `mcp-01-readonly-tools.png` | Argo CD and Flux MCP servers in read-only mode and what they remove; Sveltos: 28 read tools, a free one answers, a licensed one does not |

## Retake them

`shot.py` drives the local Chrome with Playwright (`pip install playwright`, no browser download):

```bash
shot.py ui  argocd-02-resource-tree "http://127.0.0.1:8080/applications/argocd/podinfo-prod?view=tree" --login argocd
shot.py ui  sveltos-04-cluster-prod "http://127.0.0.1:8082/sveltos/clusters" --login sveltos --click prod
some-demo.sh | shot.py term my-terminal "Title"
```

`--login` handles Argo CD (session cookie), Kargo, Gitea, the Sveltos dashboard (token from
`30-sveltos/dashboard-token.sh`) and the OpenRiti portal (ThunderID sign-in; `60-openriti/forward.sh` must run). Sessions are kept in `.work/pw`.
