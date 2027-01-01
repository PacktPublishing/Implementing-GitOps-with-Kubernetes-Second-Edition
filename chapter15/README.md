# Chapter 15 – Demos: three engines, three architectures

Companion lab for *Chapter 15: GitOps Tools, Patterns, Real-World Lessons and Unsolved
Challenges*. It runs Argo CD, Flux CD and Sveltos side by side on three kind clusters, so you
can see the architectures and the unique strengths the chapter compares, and Kargo for fleet
promotion on top of Argo CD. OpenRiti runs on a fourth cluster as an example of a finished
platform that is itself operated through GitOps.

The numbered files at the top level are the listings the chapter refers to
(`chapter15/01-argocd-bootstrap.sh` and so on). The folders hold the deeper demos.

| | Argo CD | Flux CD | Sveltos |
|---|---|---|---|
| Architecture in the lab | one hub reaches into dev and prod | each cluster runs its own Flux and pulls | one hub, label selectors, agents on the hub |
| Bootstrap | `01-argocd-bootstrap.sh` | `02-flux-bootstrap.sh`, `03-fluxinstance.yaml` | `04-sveltos-register.sh`, `05-clusterprofile.yaml` |
| UI | Argo CD UI :8080 | Flux Web UI :9080 / :9081 | dashboard :8082 |
| Strengths shown | resource tree, RBAC/SSO model, progressive sync, sync windows, source hydrator | Flux Operator, OCI and Gitless GitOps, ArtifactGenerator, real Helm releases | label matching, templating, drift, ClusterPromotion, events, classifier |
| MCP | read-only server (`70-mcp`) | read-only server (`70-mcp`) | in the dashboard; licence for external tools (`30-sveltos/demo-6`) |
| Promotion | Kargo (`40-kargo`) | through Git | ClusterPromotion (`30-sveltos/demo-3`) |

![The chapter 15 lab](./images/00-overview.png)

One overview diagram per part is in `images/`; the draw.io source is `images/chapter15-overviews.drawio`.
Each part's README ends with an optional section *Explained*: the steps that are not obvious at
first, with examples and screenshots, for example how the sync window in `10-argocd` holds a change freeze.

## Using it with a coding agent

The folder is ready for Claude Code, Codex, Cursor, Copilot, or Gemini CLI: start the agent in `chapter15/` and
ask it to run or explain a demo. It reads [AGENTS.md](AGENTS.md) (also through `CLAUDE.md` and `GEMINI.md`) and
[llms.txt](llms.txt). Three scripts give it, and you, a reliable starting point:

From the `chapter15/` folder:

```bash
cd chapter15
./doctor.sh      # preflight checks; --json for agents and CI
./status.sh      # which parts are set up, and the next command; --json
./run-all.sh     # everything in order, or a selection: ./run-all.sh 10,30 or 20-40; --list
```

## Requirements

Docker with about 12 GB of memory for the full lab (15 GB with `60-openriti`), kind, kubectl, helm, git, curl, jq and yq.
`00-lab/tools.sh` checks them and downloads the engine CLIs into `.bin/` (nothing is installed
system-wide, and `.bin/` is not part of the repository). It downloads exactly the versions pinned in
`00-lab/versions.env`, checks each download against a SHA-256, and replaces a binary when its pin changes. Tested on macOS (arm64) with Docker 29, kind 0.33 and Kubernetes 1.37 on
30 December 2026.

## Order

```bash
cd chapter15                              # all paths below are relative to chapter15/
00-lab/tools.sh && 00-lab/up.sh           # lab: clusters, Gitea, registry

./01-argocd-bootstrap.sh                  # 10-argocd: hub-and-spoke
10-argocd/demo-1-tour.sh … demo-5-rbac.sh

20-flux/setup-dev.sh && 20-flux/setup-prod.sh   # 20-flux: per-cluster Flux, Git and Gitless
20-flux/demo-1-artifactgenerator.sh … demo-3-helm-lifecycle.sh
./02-flux-bootstrap.sh                    # optional: classic flux bootstrap on an extra cluster

./04-sveltos-register.sh                  # 30-sveltos: fleet manager
30-sveltos/demo-1-labels.sh … demo-6-mcp.sh

40-kargo/setup.sh && 40-kargo/demo-1-promote.sh        # fleet promotion with Kargo + Argo CD
50-argocd-plus-sveltos/setup.sh && 50-argocd-plus-sveltos/demo-1-cache.sh   # kubara pattern
60-openriti/setup.sh && 60-openriti/demo-1-planes.sh … demo-4-mcp.sh       # OpenRiti, operated through Flux
70-mcp/setup.sh && 70-mcp/check.sh        # agents read through MCP, read-only

00-lab/down.sh                            # remove everything
```

Or with `./run-all.sh` (see above), or with make: `make lab`, `make argocd`, `make flux`, `make sveltos`, `make kargo`,
`make stack`, `make openriti`, `make mcp`, `make all`, `make down`. Set `DEMO_PAUSE=1` to pause between steps
when presenting.

Each folder can also run on its own after `00-lab/up.sh`, except `40-kargo` and
`50-argocd-plus-sveltos`, which need Argo CD, and `30-sveltos/demo-5-classifier.sh`, which
looks for clusters with Flux.

## Folders

| Folder | Chapter sections |
|---|---|
| [`00-lab`](00-lab/README.md) | the lab itself |
| [`10-argocd`](10-argocd/README.md) | Argo CD: the application delivery product; bootstrapping; source hydrator |
| [`20-flux`](20-flux/README.md) | Flux CD: the GitOps toolkit; bootstrapping; Gitless GitOps and the air gap |
| [`30-sveltos`](30-sveltos/README.md) | Sveltos: the fleet manager; bootstrapping; MCP; agents and classifiers (below Table 15.7) |
| [`40-kargo`](40-kargo/README.md) | fleet promotion (Table 15.2), unsolved challenges: promotion |
| [`50-argocd-plus-sveltos`](50-argocd-plus-sveltos/README.md) | the two also stack (kubara reference setup) |
| [`60-openriti`](60-openriti/README.md) | OpenRiti: a finished platform for humans and agents; GitOps inside OpenRiti; agents as first-class citizens |
| [`70-mcp`](70-mcp/README.md) | Agent-ready GitOps: MCP support compared; read through MCP, write through Git |

## The same application everywhere

Every engine delivers podinfo into its own namespace on dev and prod, so the engines can run
side by side and you can compare what each one leaves behind:

| Namespace | Delivered by | Helm release on the cluster |
|---|---|---|
| `podinfo-argocd` | Argo CD ApplicationSet (Kustomize) | no |
| `podinfo-hydrated` (dev) | Argo CD source hydrator (Helm, rendered to Git) | no |
| `podinfo-flux` | Flux HelmRelease (chart from OCI) | yes |
| `podinfo-sveltos` | Sveltos ClusterProfile | yes |
| `podinfo-promoted` | Sveltos ClusterPromotion | yes |
| `podinfo-kargo` | Kargo + Argo CD | no |

`20-flux/demo-3-helm-lifecycle.sh` prints this table from the live clusters.
