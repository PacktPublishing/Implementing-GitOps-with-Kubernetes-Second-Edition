# 00 – The lab

Three kind clusters, a Git server and an OCI registry, all on the Docker network `kind`.

## What happens - Overview

![](../images/00-overview.png)

| Component | From the laptop | From inside a cluster |
|---|---|---|
| `kind-hub` | context `kind-hub` | `https://hub-control-plane:6443` |
| `kind-dev` | context `kind-dev` | `https://dev-control-plane:6443` |
| `kind-prod` | context `kind-prod` | `https://prod-control-plane:6443` |
| Gitea (`gitops / gitops-demo-2026`) | http://127.0.0.1:3000 | http://gitea:3000 |
| OCI registry (no TLS) | `localhost:5001` | `kind-registry:5000` |

UIs: Argo CD http://127.0.0.1:8080 · Kargo http://127.0.0.1:8081 · Sveltos dashboard
http://127.0.0.1:8082 · Flux Web UI dev http://127.0.0.1:9080 · prod http://127.0.0.1:9081.

## Scripts

Run from this folder:

```bash
cd chapter15/00-lab
./tools.sh    # check tools, download engine CLIs into chapter15/.bin
./up.sh       # clusters, registry, Gitea
./down.sh     # remove clusters, containers and chapter15/.work: no confirmation
```

| Script | Purpose |
|---|---|
| `tools.sh` | checks docker, kind, kubectl, helm, git, curl, jq, yq; downloads flux, argocd, kargo, sveltosctl and flux-operator-mcp into `chapter15/.bin` |
| `up.sh` | creates clusters, registry and Gitea; checks that pods reach both by name |
| `down.sh` | deletes everything, including `chapter15/.work` |
| `lib.sh` | shared helpers: `push_repo`, `git_change`, `wait_for`, `internal_kubeconfig` |
| `versions.env` | every version in one place |

## How the demos change the desired state

Every demo folder keeps its Git content in `repo/`. The setup script pushes it to Gitea with
`push_repo`. Demo steps never `kubectl apply` a change to an engine-managed object; they call
`git_change <repo> <message> <command>`, which clones the repository into `.work/`, runs the
command, commits and pushes. The engines pick the change up from Git, as they would in
production. Exceptions are labelled in the scripts: cluster labels for Sveltos (demo 1) and
Sveltos objects applied directly in `30-sveltos` to keep that demo short (`50-argocd-plus-sveltos`
shows the GitOps way).

## Lab-only shortcuts

Fixed passwords, plain HTTP for Gitea and the registry, admin client certificates for the
spokes, anonymous Flux Web UI, Kargo allowed to send credentials over HTTP. None of this
belongs outside a laptop.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### Why everything has two addresses

The laptop and the pods sit in different networks. The laptop reaches the containers through
ports that Docker publishes on `127.0.0.1`. The pods reach them by container name on the Docker
network `kind`. So the same server has two names:

| Server | Your browser, `git push`, `helm push` | A pod, Argo CD, Flux, Kargo |
|---|---|---|
| Gitea | `http://127.0.0.1:3000` | `http://gitea:3000` |
| OCI registry | `localhost:5001` | `kind-registry:5000` |

Example: a script pushes the podinfo chart to `localhost:5001/charts/podinfo`. Flux on dev pulls
the same chart from `oci://kind-registry:5000/charts/podinfo`. It is one registry, seen from two
sides. `up.sh` ends with a pod that calls both names, so a broken network shows up before the
first demo, not in the middle of one.

### Why `127.0.0.1` and not `localhost` for the UIs

On many laptops `localhost` resolves to the IPv6 address `::1` first. Docker publishes the lab
ports on IPv4 only, so `http://localhost:8080` can fail while `http://127.0.0.1:8080` works.
The registry is the exception: Docker and Helm allow plain HTTP without extra settings only for
a host called `localhost`, so it keeps that name.

### What `git_change` does for you

A demo step such as "set replicas to 2 on prod" becomes four Git operations:

1. clone `http://127.0.0.1:3000/gitops/<repo>.git` into `chapter15/.work/<repo>`
2. run the edit, for example a `yq` command on one file
3. commit with a message that says what changed
4. push to `main`

From there, the engine finds the new commit at its next poll and applies it. No demo step
writes to a cluster that an engine manages, apart from the exceptions listed above.
