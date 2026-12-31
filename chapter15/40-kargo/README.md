# 40 – Argo CD + Kargo: fleet promotion

Chapter sections: Table 15.2 (*Fleet promotion*: "promotion with Kargo"), *Fleet promotion
as an object* (the comparison with Sveltos), *Unsolved challenges: promotion* and
*Hydration* (Kargo as the external tool that holds the promotion logic).

## What happens - Overview

![](../images/40-overview.png)

Architecture shown here: **Argo CD delivers, Kargo decides what moves where, and when**.
Argo CD can order updates within an ApplicationSet (10-argocd, demo 2), but promotion between
environments is left to a tool such as Kargo. Kargo watches a registry, packages what it finds
as Freight, and moves Freight through stages. Each promotion renders the Helm chart into plain
YAML in Git and asks Argo CD to sync exactly that commit. Kargo itself never applies anything to
a cluster.

dev takes new Freight automatically. prod has three gates: only Freight that dev has, only after
it ran there for one minute, and only after a person merged the pull request with the rendered
change.

## Run

Requires Argo CD from `../01-argocd-bootstrap.sh`.

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/40-kargo`:

```bash
cd chapter15/40-kargo
./setup.sh                    # cert-manager, Kargo, Git repo, Argo CD apps, pipeline
./demo-1-promote.sh           # 6.9.3: dev automatically; prod refused (soak), then a pull request
./demo-1-promote.sh approve   # merge the pull request: prod gets 6.9.3
./demo-1-promote.sh 6.9.4     # a new image: dev automatically, a new pull request for prod
./demo-1-promote.sh reject    # close the pull request: the promotion fails, prod stays on 6.9.3
./demo-1-promote.sh           # promote 6.9.4 again: a new pull request
./demo-1-promote.sh approve   # ... merged: prod gets 6.9.4
```

`approve` and `reject` do what a reviewer does in Gitea: *Create merge commit* or *Close*. Try it
in the UI: http://127.0.0.1:3000/gitops/kargo-demo/pulls (`gitops / gitops-demo-2026`).

Kargo UI: http://127.0.0.1:8081 · `admin / admin` · project `kargo-demo`.
Argo CD shows the two applications `kargo-podinfo-dev` and `kargo-podinfo-prod`.

## What to look at

| Step | What it shows |
|---|---|
| Warehouse → Freight | new versions are discovered, not committed by hand |
| dev | auto-promotion (`ProjectConfig`): no click, dev always runs the newest Freight |
| promote to prod at once | refused: `Freight ... is not available to Stage "prod"`. prod accepts only Freight that dev has, after one minute (`requiredSoakTime`) |
| promote to prod after the soak time | Kargo renders prod, pushes a `kargo/promotion/...` branch and opens a pull request against `stage/prod`; the stage shows *Waiting for PR Approval* |
| the pull request | the rendered diff: for a new version, one line (`image: ...:6.9.3` → `6.9.4`) |
| merge | Kargo continues and tells Argo CD to sync the merge commit on `stage/prod` |
| close | the promotion fails (`pull request ... was closed without being merged`); nothing reaches prod |

![The pull request Kargo opened](../screenshots/kargo-11-pr-open-gitea.png)

![prod waits for the pull request](../screenshots/kargo-13-prod-waiting-for-pr.png)

Compare with `../30-sveltos/demo-3-cluster-promotion.sh`: Sveltos models the same idea as one
object inside the engine (ClusterPromotion with a manual trigger), Kargo as a separate tool next
to Argo CD, with the approval in the Git server.

## Files

| Path | Purpose |
|---|---|
| `setup.sh` | cert-manager, Kargo chart (NodePort 30081 → 127.0.0.1:8081), Gitea API token for Kargo, branch `stage/prod`, pipeline |
| `manifests/kargo-pipeline.yaml` | Project, ProjectConfig (auto-promotion for dev), Warehouse, PromotionTask `render`, Stages dev and prod |
| `manifests/argocd-apps.yaml` | ApplicationSet: one Application per stage and cluster, authorized for Kargo |
| `repo/` | content of the Gitea repository `kargo-demo`: the podinfo chart and the values per stage |

Lab-only settings: the admin password hash comes from the Kargo quickstart, and
`controller.allowCredentialsOverHTTP=true` lets Kargo send the Git credential to the Gitea
server, which has no TLS in the lab. Do not use either outside the lab. The Git credential is a
Gitea API token that `setup.sh` creates: the pull request steps call the Gitea API, which does
not accept the password.

Not in the lab: Kargo *verification*, which runs tests (Argo Rollouts AnalysisTemplates) after a
promotion and marks Freight as verified only if they pass. It needs Argo Rollouts and is the next
step when the soak time is not enough.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### The four words Kargo uses

| Word | In this demo |
|---|---|
| **Warehouse** | watches `ghcr.io/stefanprodan/podinfo` for tags that match `>=6.9.0 <=6.9.3` |
| **Freight** | one found version, for example "podinfo 6.9.3". It does not change; it moves |
| **Stage** | a place Freight can be in: `dev` and `prod` |
| **Promotion** | moving one Freight into one Stage, by running the promotion steps |

The constraint ends at 6.9.3 on purpose. `./demo-1-promote.sh 6.9.4` widens it to `<=6.9.4`,
and the Warehouse then finds a new Freight. That is how a new release appears in the demo,
without waiting for a real one.

![Warehouse found podinfo 6.9.3](../screenshots/kargo-01-pipeline-freight-discovered.png)

### Three gates in front of prod

| Gate | Where it is set | What it stops |
|---|---|---|
| 1. only Freight from dev | Stage prod: `sources.stages: [dev]` | a version that never ran in dev |
| 2. soak time | Stage prod: `requiredSoakTime: 1m` | a version that only just arrived in dev |
| 3. pull request | Stage prod: `git-open-pr`, `git-wait-for-pr` | a change no person has looked at |

Gates 1 and 2 decide whether a promotion to prod may start at all; Kargo refuses it with
*not available to Stage "prod"*. Gate 3 runs inside the promotion: it waits until the pull
request is merged or closed. In production the soak time would be hours, and gate 3 would be a
protected branch where only the release owners may merge.

Kargo's own `kargo approve` is not a gate: it marks Freight as approved for a stage so that it
can skip the upstream checks, for a hotfix.

| Time | dev | prod | Kargo |
|---|---|---|---|
| Freight 6.9.4 appears | gets 6.9.4 automatically | 6.9.3 | |
| promote to prod at once | 6.9.4 | 6.9.3 | refused (soak time) |
| after one minute, promote | 6.9.4 | 6.9.3 | pull request #2 open, *Waiting for PR Approval* |
| reviewer closes #2 | 6.9.4 | 6.9.3 | promotion *Failed* |
| promote again, reviewer merges #3 | 6.9.4 | 6.9.4 | promotion *Succeeded* |

![After closing the pull request: prod failed, still on 6.9.3](../screenshots/kargo-14-prod-rejected.png)

![prod promotion history with the pull request of each](../screenshots/kargo-15-prod-stage-promotions.png)

### Rendering: from chart and values to the YAML in the pull request

The PromotionTask `render` runs for both stages. For prod and 6.9.4:

| Step | What it does |
|---|---|
| `git-clone` | `main` into `./src`, branch `stage/prod` into `./out` |
| `git-clear` | empty `./out`, so nothing from the last render stays behind |
| `yaml-update` | set `image.tag: 6.9.4` in `src/stages/prod/values.yaml` (in the clone; `main` is not changed) |
| `helm-template` | render `src/charts/podinfo` with those values into `./out/manifests.yaml` |
| `git-commit` | commit the rendered YAML: `podinfo 6.9.4 rendered for prod` |

Then the stages differ:

| | dev | prod |
|---|---|---|
| `git-push` | straight to `stage/dev` | to a new branch `kargo/promotion/<id>` |
| next | – | `git-open-pr` to `stage/prod`, `git-wait-for-pr` |
| `argocd-update` | sync the pushed commit | sync the merge commit |

The pull request shows what changes in the cluster, not what changed in a values file:

![The rendered change: one image line](../screenshots/kargo-12-pr-rendered-diff.png)

`main` keeps the intent (chart and values). `stage/dev` and `stage/prod` hold what runs. The Argo
CD applications have no automated sync, so nothing reaches a cluster until Kargo names the commit.
Applying is always Argo CD's job: Kargo has no step that writes to a cluster.

![Branches: stage/dev, stage/prod and one branch per prod promotion](../screenshots/kargo-09-gitea-stage-branches.png)
