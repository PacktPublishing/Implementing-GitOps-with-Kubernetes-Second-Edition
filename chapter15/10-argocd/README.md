# 10 – Argo CD: the application delivery product

Chapter sections: *Argo CD: the application delivery product*, *Bootstrapping: Argo CD*,
*Where the engines really differ* (Table 15.2), *Hydration: patching what Helm cannot*.

## What happens - Overview

![](../images/10-overview.png)

Architecture shown here: **one hub reaches into every spoke**. Argo CD runs only on
`kind-hub`, holds a credential for `kind-dev` and `kind-prod` (a cluster secret with the kind admin
certificate), renders the manifests in its repo server and applies them remotely. The
commit server pushes what the source hydrator renders back to Gitea.

## Run

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/10-argocd`:

```bash
cd chapter15/10-argocd
../01-argocd-bootstrap.sh       # install, register spokes, create the root Application
./demo-1-tour.sh                # the resource tree, and the price of the hub
./demo-2-progressive-sync.sh    # one commit, dev first, prod after dev is Healthy
./demo-3-sync-window.sh         # change freeze on prod through Git; "off" ends it
./demo-4-source-hydrator.sh     # DRY Helm values in, rendered manifests committed to Git
./demo-5-rbac.sh                # alice: sync yes, delete no, no kubectl needed
```

UI: http://127.0.0.1:8080 · `admin / chapter15` · developer `alice / alice-demo`.
Set `DEMO_PAUSE=1` to stop between the steps when presenting.

## What each demo shows

| Demo | Unique strength from the chapter | What to look at |
|---|---|---|
| bootstrap | Argo CD starts empty; one Application by hand, the rest from Git (App of Apps) | `root` in the UI owns the AppProject, the ApplicationSet and the hydrated app |
| 1 tour | *The UI and the resource tree*; *The price is the hub* | Application → Deployment → ReplicaSet → Pod; one admin credential per spoke in `argocd` namespace |
| 2 progressive sync | ApplicationSet RollingSync (beta) | the step column: `podinfo-prod` stays *Waiting* until `podinfo-dev` is *Healthy* (`minReadySeconds: 15` makes this visible) |
| 3 sync window | *Change windows*: sync windows per project (Table 15.1) | the window is a commit to the AppProject; RollingSync respects it, prod shows *Sync Denied* |
| 4 source hydrator | *The source hydrator* (beta): rendered manifests in Git | branch `environments/dev`: the commit message links the DRY commit, the diff shows the rendered objects |
| 5 RBAC | *RBAC and SSO as a product* | project role `team-a:developer` from Git; permission check by Argo CD, not by Kubernetes |

The hydrator takes rendering off the repo server and gives reviewers the rendered
manifest. It does not reduce the number of objects the application controller caches,
which is why the chapter's load test hit the same object limit with and without it.

## Files

| Path | Purpose |
|---|---|
| `install.sh` | Argo CD `install-with-hydrator.yaml`, settings, local accounts, NodePort 30080 → 127.0.0.1:8080 |
| `manifests/argocd-config.yaml` | `argocd-cmd-params-cm`, `argocd-cm`, `argocd-rbac-cm` for the lab |
| `register-clusters.sh` | dev and prod as declarative cluster secrets with labels `env` and `chapter15/managed-by` |
| `repo/` | content of the Gitea repository `argocd-demo` (see `repo/README.md`) |

The MCP server for Argo CD is in `../70-mcp`. Kargo on top of this Argo CD is in `../40-kargo`.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### App of Apps: what the bootstrap creates by hand, and what comes from Git

`01-argocd-bootstrap.sh` creates exactly one Application by hand: `root`. It points at
`bootstrap/` in the Gitea repository. Everything in that folder is created by Argo CD itself:

| Object in `bootstrap/` | What it creates |
|---|---|
| `project-team-a.yaml` | the AppProject `team-a` with its role and (in demo 3) its sync window |
| `appset-podinfo.yaml` | the ApplicationSet, which creates `podinfo-dev` and `podinfo-prod` |
| `app-hydrated.yaml` | the Application `podinfo-hydrated-dev` for demo 4 |

So you add a new application with a commit to `bootstrap/`, not with `argocd app create`.

![Applications created from the root app](../screenshots/argocd-01-applications.png)

### How one ApplicationSet becomes two Applications

The cluster generator lists every cluster secret with the label `chapter15/managed-by: argocd`
and fills the template once per cluster:

| Cluster secret | Label `env` | Generated Application | Path in Git |
|---|---|---|---|
| `dev` | `dev` | `podinfo-dev` | `apps/podinfo/overlays/dev` |
| `prod` | `prod` | `podinfo-prod` | `apps/podinfo/overlays/prod` |

A third cluster secret with the same label would create a third Application without any
change to the ApplicationSet.

![The ApplicationSet with its two Applications](../screenshots/argocd-04-applicationset.png)

### Progressive sync: why prod waits

The ApplicationSet uses `RollingSync` with two steps: step 1 selects Applications labelled
`env=dev`, step 2 those labelled `env=prod`. The generated Applications have no automated sync
of their own; the ApplicationSet controller starts each sync. A commit that changes both
overlays plays out like this:

| Time | podinfo-dev | podinfo-prod |
|---|---|---|
| commit pushed | OutOfSync → syncing (step 1) | OutOfSync, *Waiting* |
| a few seconds later | Progressing: new pod starts | still waiting |
| +15 s | Healthy (`minReadySeconds: 15` makes the pod count as ready only now) | syncing (step 2) |
| shortly after | Healthy | Healthy |

If dev never became Healthy, prod would keep the old version. Without `minReadySeconds` the
dev step finishes so fast that the order is hard to see in the UI.

![Step 1: dev first, prod not yet](../screenshots/argocd-05-progressive-sync-dev-first.png)

![The order over time](../screenshots/argocd-06-progressive-sync-terminal.png)

### Sync windows: how the demo's change freeze works

A sync window is a time rule in the AppProject. It says when Argo CD may (`allow`) or may not
(`deny`) sync the listed applications. Each window has two values:

- `schedule`: when the window starts, as a cron expression
- `duration`: how long it stays open after each start

The demo commits this window:

```yaml
kind: deny
schedule: "* * * * *"   # a window starts every minute: 12:00, 12:01, 12:02, ...
duration: 1h            # each of them lasts one hour
applications: [podinfo-prod]
manualSync: false       # the Sync button and "argocd app sync" are blocked as well
```

At 12:30, sixty windows are open at the same time. The one that started at 11:31 closes at
12:31, but the one from 12:30 runs until 13:30. There is never a moment without an open window,
so the freeze holds as long as the rule is in Git. The `1h` only has to be longer than one
minute. `./demo-3-sync-window.sh off` removes the rule with a commit, and prod catches up.

While the window is active, a new commit makes `podinfo-prod` show *OutOfSync*, but it stays on
the old version. `podinfo-dev` is not in the window and gets the new version at once.

A realistic window has one start and a fixed end, for example a weekend freeze:

```yaml
schedule: "0 22 * * 5"  # Fridays at 22:00
duration: 60h           # until Monday at 10:00
```

![prod OutOfSync, blocked by the sync window](../screenshots/argocd-07-sync-window-denied.png)

![The active deny window in project team-a](../screenshots/argocd-07b-sync-window-project.png)

### Source hydrator: DRY in, rendered YAML out

`podinfo-hydrated-dev` has two sources instead of one:

| | Branch and path | Content |
|---|---|---|
| `drySource` | `main`, `charts/podinfo` with `environments/dev-values.yaml` | what people edit: chart and values |
| `syncSource` | `environments/dev`, `hydrated/podinfo-dev` | what Argo CD applies: plain YAML, rendered by Argo CD |

The Application has no `spec.source`. Argo CD derives the source it syncs from `syncSource`: the
same repository, branch `environments/dev`, path `hydrated/podinfo-dev`. Only the hydrator reads
`drySource`. In the UI and in `status.sync.comparedTo` you see the hydrated branch, and the
synced revision equals the commit the hydrator wrote.

Example: demo 4 changes one value in `environments/dev-values.yaml` on `main`. Argo CD renders
the chart, and the commit server commits the result to `environments/dev`. The commit message
names the DRY commit it came from. A reviewer sees a one-line diff in a Deployment, not a
change to a values file whose effect they have to work out themselves.

![Hydrated from main to environments/dev](../screenshots/argocd-08-source-hydrator.png)

![The hydrator's commit in Gitea](../screenshots/argocd-09-hydrated-commit-gitea.png)

### RBAC: two lines decide what alice may do

Kubernetes does not know alice. Argo CD checks her permissions with two pieces of
configuration:

1. `argocd-rbac-cm` (global): `g, alice, proj:team-a:developer` puts alice in the project role.
2. The project role in `project-team-a.yaml` (in Git) allows `get`, `sync` and `logs` on
   `team-a/*`, and nothing else.

| alice tries | Result |
|---|---|
| `argocd app get podinfo-dev` | allowed |
| `argocd app sync podinfo-dev` | allowed |
| `argocd app delete podinfo-dev` | `permission denied` |
| see an application in another project | not listed |

![alice: get and sync yes, delete no](../screenshots/argocd-10-rbac-terminal.png)
