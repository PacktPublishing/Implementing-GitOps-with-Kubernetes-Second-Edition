# 70 – MCP: agents read through MCP, write through Git

Chapter section: *Agent-ready GitOps: MCP support compared* (Table 15.4, Figure 15.4) and the
rule below it: *let the agent read everything and change nothing except Git*. The servers do
not enforce that rule by themselves; this folder shows how to make it real.

## What happens - Overview

![](../images/70-overview.png)

| Engine | Server | Read-only switch used here | Identity behind it |
|---|---|---|---|
| Argo CD | `argocd-mcp` (argoproj-labs) | `MCP_READ_ONLY=true` | Argo CD account `mcp`, bound to `role:readonly` (`10-argocd/manifests/argocd-config.yaml`) |
| Flux | `flux-operator-mcp` (Flux Operator) | `--read-only` | your kubeconfig; in production use `--kube-as` with a read-only service account |
| Sveltos | `mcp-server` in the Sveltos chart, over HTTP | not needed: every tool only reads | the server's own service account in the hub; without a licence a few tools answer, the others need a licence |

## Run

Requires Argo CD (`../01-argocd-bootstrap.sh`) and Flux (`../20-flux/setup-dev.sh`, `setup-prod.sh`).
Sveltos (`../04-sveltos-register.sh`) is optional: without it, `.mcp.json` has no `sveltos` entry.

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/70-mcp`:

```bash
cd chapter15/70-mcp
./setup.sh             # token for account mcp, kubeconfig, .mcp.json with three read-only servers
./check.sh             # talk to all three without an AI client: tools, read-only mode, Sveltos licence boundary
./sveltos-forward.sh   # in a second terminal: makes the Sveltos server reachable on 127.0.0.1:19000
claude                 # or any MCP client that reads .mcp.json
```

Without Node.js on the laptop, `setup.sh` runs the Argo CD server with `docker run node:22-alpine`
on the kind network.

What `check.sh` showed in the lab (30 December 2026):

| Server | Read-only | Full | Removed by read-only mode |
|---|---|---|---|
| Flux | 12 tools | 19 tools | apply, patch, delete resources; reconcile, suspend, resume; install a FluxInstance |
| Argo CD | 11 tools | 16 tools | sync, create, update, delete applications; run resource actions |
| Sveltos | 28 tools | 28 tools | nothing: every tool only reads. Without a licence 6 answered in the lab, the others return `valid Sveltos license is required` |

The Sveltos server is not started by the client as a process like the other two. It runs in
the hub as the Service `mcp-server` (ClusterIP), so `.mcp.json` points at
`http://127.0.0.1:19000/mcp`, and `./sveltos-forward.sh` must be running. According to the Sveltos
maintainers four tools are free, the ones the dashboard calls; in the lab six answered without a
licence (`installation_status`, `list_deployement_errors`, `list_pending_profiles_for_cluster`,
`analyze_profile_deployment`, `analyze_classifier_pipeline`, `analyze_event_deployment_pipeline`).

## Prompts to try

- "Which Argo CD applications are out of sync or degraded, and since when?"
- "Show the resource tree of podinfo-prod and explain why it waited for podinfo-dev." (after `10-argocd/demo-2`)
- "On kind-prod, where does Flux get its desired state from? Is there any Git source?"
- "Trace the HelmRelease podinfo on kind-dev back to its sources."
- "Is Sveltos correctly installed on the hub and the managed clusters?" (Sveltos, free tool)
- "Why is fleet-podinfo deployed or not deployed on prod?" (Sveltos, `analyze_profile_deployment`)
- "Sync podinfo-dev." → the agent has no tool for it. That is the point: it should open a pull request instead.

## The write path

An agent that wants a different desired state changes Git, as every demo in this folder tree
does with `git_change` (see `../00-lab/lib.sh`): clone, edit, commit, push. In a real setup the
push goes to a branch and a pull request, and a human or a policy approves it before the engine
delivers it.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### Two locks on Argo CD, one on Flux, none needed on Sveltos

| | Lock 1: the MCP server | Lock 2: the credential |
|---|---|---|
| Argo CD | `MCP_READ_ONLY=true` removes the write tools | the token belongs to account `mcp` with `role:readonly`: Argo CD would refuse a write even without lock 1 |
| Flux | `--read-only` removes the write tools | the lab kubeconfig holds the kind admin certificate: no second lock |
| Sveltos | no write tools at all | the server's service account in the hub; a licence decides which read tools answer |

In the lab, `--read-only` is the only thing that keeps the Flux MCP server from changing a
cluster. Outside the lab, give it a kubeconfig for a ServiceAccount that can only read, so a
misconfigured server cannot write either.

### What the agent does when it is asked to change something

| Prompt | What happens |
|---|---|
| "Which applications are out of sync?" | the agent calls a read tool and answers |
| "Why did podinfo-prod wait?" | it reads the resource tree and the ApplicationSet status |
| "Sync podinfo-dev." | there is no tool for it; the agent should say so and propose a change in Git |
| "Set replicas to 2 on prod." | the agent edits the file in Git and opens a pull request; the engine applies it after the merge |

That is the split the chapter argues for: agents read through MCP and write through Git, where
review and history already exist.

![Read-only mode and what it removes](../screenshots/mcp-01-readonly-tools.png)
