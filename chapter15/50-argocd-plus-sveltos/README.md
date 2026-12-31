# 50 – Argo CD + Sveltos: two engines that stack

Chapter section: *Sveltos: the fleet manager*, the paragraph *The two also stack, as the
kubara reference setup shows*, and Table 15.5 (combinations of two engines).

## What happens - Overview

![](../images/50-overview.png)

Architecture shown here: **Argo CD manages the hub, Sveltos manages the fleet**. Argo CD
installs Sveltos from Git, together with the Sveltos profiles. Sveltos delivers the content of
the profiles to every matching cluster. Every change still starts as a commit, and every object
has one owner.

## Run

Requires `../01-argocd-bootstrap.sh`. Run it after `../04-sveltos-register.sh` (Argo CD takes
over the Helm installation) or on its own (Argo CD installs Sveltos and the script registers
the clusters).

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/50-argocd-plus-sveltos`:

```bash
cd chapter15/50-argocd-plus-sveltos
./setup.sh           # Git repo, root app "platform" → apps "sveltos" and "sveltos-profiles"
./demo-1-cache.sh    # what Argo CD holds vs. what Sveltos delivered; a change through Git
```

## What to look at

| Step | What it shows |
|---|---|
| `argocd app get sveltos` | the Sveltos version (chart 1.19.1) is a commit; Argo CD upgrades and self-heals Sveltos |
| `argocd app resources sveltos-profiles` | Argo CD holds **one** ClusterProfile for the add-on |
| objects on dev and prod | Sveltos created the full kube-state-metrics release on each cluster (7 objects each in the lab) |
| replicas 1 → 2 in Git | Git → Argo CD updates the profile on the hub → Sveltos upgrades the Helm release on every cluster |

This is the point the chapter makes about memory: Argo CD keeps a few Sveltos objects in its
cache, where it would otherwise cache every add-on object of every cluster.

## Take-over of an existing Helm installation

If Sveltos was installed with Helm (`30-sveltos/install.sh`), `setup.sh` deletes only Helm's
release records (`secret -l owner=helm,name=projectsveltos`). The Sveltos objects stay in place
and Argo CD adopts them. Afterwards, do not run `30-sveltos/install.sh` again: the Sveltos
installation now belongs to Argo CD. The dashboard stays a separate Helm release.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### Who owns what

Each object has exactly one owner. Follow the chain from Git:

| Owner | Owns | Where |
|---|---|---|
| Gitea repository `argocd-plus-sveltos` | the desired state of everything below | Git |
| Argo CD app `platform` | the apps `sveltos` and `sveltos-profiles` | hub |
| Argo CD app `sveltos` | the Sveltos installation (Helm chart 1.19.1) | hub |
| Argo CD app `sveltos-profiles` | one ClusterProfile: `fleet-observability` | hub |
| Sveltos | the kube-state-metrics Helm release, 7 objects | dev and prod |

Argo CD never touches dev or prod in this setup. Sveltos never touches its own installation.

![Argo CD manages Sveltos and the profiles](../screenshots/stack-01-argocd-platform-tree.png)

### Why this matters for memory

Argo CD keeps every object it manages in the cache of its application controller. Here it
manages one ClusterProfile (plus the summaries Sveltos writes next to it). The add-on objects on
the clusters belong to Sveltos:

| Clusters | Objects in Argo CD's cache for the add-on | Objects Sveltos manages |
|---|---|---|
| 2 (this lab) | 1 ClusterProfile | 14 |
| 100 | still 1 ClusterProfile | 700 |

If Argo CD deployed kube-state-metrics to each cluster itself, all 700 objects would be in its
cache.

![One object in Argo CD, 7 per cluster](../screenshots/stack-04-cache-terminal.png)

### A change, end to end

Demo 1 sets `replicas: 2` in the profile in Git:

1. `git_change` commits to `profiles/fleet-observability.yaml`.
2. Argo CD syncs `sveltos-profiles` and updates the ClusterProfile on the hub.
3. Sveltos sees the new profile and upgrades the Helm release on dev and prod.

Nobody runs `kubectl` or `helm` against a spoke.
