# 60 – OpenRiti: a finished platform, operated through GitOps

Chapter sections: *OpenRiti: a finished platform for humans and agents*, with *The core:
controllers and abstractions*, *GitOps inside OpenRiti* and *Agents as first-class citizens*.

## What happens - Overview

![](../images/60-overview.png)

Architecture shown here: **one control plane holds the intent, Git holds the control plane's
desired state**. Flux, OpenRiti's default GitOps module, applies the Platform API (what the
platform team writes) and the Developer API (what teams and agents write) from Gitea. The
control plane turns a Component into an immutable ComponentRelease and delivers it through a
ReleaseBinding to the data plane, whose cluster agent connects outbound. A promotion to
production is a commit.

OpenRiti 1.3.5 runs on its own kind cluster, `openriti`, with control plane and data plane side
by side, as in the project's single-cluster quick start. The workflow plane (builds) and the
observability plane are left out to keep the setup short; the component uses a published image.

## Run

Requires `00-lab/up.sh` (Gitea). Independent of the other parts. Needs about 3 GB of extra
memory for Docker and takes 7-10 minutes on the first run.

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/60-openriti`:

```bash
cd chapter15/60-openriti
./setup.sh                     # cluster openriti, control plane, data plane, Flux, repo openriti-platform
./forward.sh                   # second terminal: portal and gateways on 8090 and 19080
./demo-1-planes.sh             # two APIs, Flux as the module, the data plane connects outbound
./demo-2-deploy.sh             # Component + Workload in Git -> release -> running service in development
./demo-3-promote.sh            # promotion to production is a commit (pinned release, replicas 2)
./demo-3-promote.sh change     # developer change in Git: only development follows
./demo-3-promote.sh            # promote the new release
./demo-4-mcp.sh                # an agent reads the same API through MCP
```

Re-running `setup.sh` resets the repository `openriti-platform` to the content of `repo/`, like the other parts.
Remove it with `kind delete cluster --name openriti` (or `00-lab/down.sh`, which removes the whole lab).

## What to look at

| Step | What it shows | Chapter |
|---|---|---|
| demo 1, step 1 | ClusterComponentType, Environment, DeploymentPipeline (Platform API) next to Project, Component, Workload (Developer API) | the core: controllers and abstractions |
| demo 1, step 2 | every object carries the label of a Flux Kustomization: the GitOps engine is one module | modular by design; GitOps inside OpenRiti |
| demo 1, step 3 | the cluster agent dials `wss://cluster-gateway…:8443/ws`; ClusterDataPlane stores a client CA, no kubeconfig | the control plane holds the declared intent; pull-style topology |
| demo 2 | 2 files in Git become a ComponentRelease, a ReleaseBinding, and Deployment, Service, HTTPRoute in a project namespace on the data plane; `curl` answers `Hello, GitOps!` | golden paths as CRDs |
| demo 3 | development runs v2, production stays on the pinned v1 release until a commit moves it; production has 2 replicas from its binding | a promotion is a DeploymentPipeline step, triggered by a commit |
| demo 4 | 130 MCP tools (69 read, 59 write) behind a ThunderID token; the client's role comes from a ClusterAuthzRoleBinding (lab default: `admin`); `list_components` returns what Git declared | agents as first-class citizens |
| portal :8090 | the same component, both environments, the release per environment | the portal is one consumer among four |

## Files

| File | Purpose |
|---|---|
| `setup.sh` | kind cluster, prerequisites (Gateway API, cert-manager, External Secrets, kgateway, OpenBao), ThunderID, control plane, data plane, Flux, repository |
| `forward.sh` | port-forwards the control plane gateway (8090) and the data plane gateway (19080) |
| `demo-1-planes.sh` … `demo-4-mcp.sh` | the demos above |
| `flux-sync.sh` | waits until Flux has applied the current commit and development runs the newest release (used by `setup.sh` and demo 3) |
| `kind.yaml` | the cluster `openriti` |
| `manifests/values-*.yaml` | Helm values vendored from the OpenRiti 1.3 k3d install, with port 8080 moved to 8090 |
| `manifests/clusterdataplane.yaml` | registers the data plane; `setup.sh` fills in the agent's client CA |
| `manifests/fluxinstance.yaml` | Flux with source- and kustomize-controller only |
| `repo/` | content of the Gitea repository `openriti-platform`, structured like the project's `sample-gitops` |

`repo/` in detail:

| Path | Written by | Holds |
|---|---|---|
| `flux/` | platform team | GitRepository and four Kustomizations: `platform-shared` → `namespaces` → `platform` → `projects` |
| `platform-shared/` | platform team | ClusterComponentType `service`, ClusterProjectType `default` (from the OpenRiti samples) |
| `namespaces/default/platform/` | platform team | Environments `development` and `production`, DeploymentPipeline `standard` |
| `namespaces/default/projects/shop/` | developers (or agents) | Project, ProjectReleaseBindings, Component `greeter` and its Workload; `demo-3` adds `release-bindings/greeter-production.yaml` |

## Lab-only settings

- The default logins of the OpenRiti install are used: portal `admin@openchoreo.dev` / `Admin@123`,
  MCP client `service_mcp_client` / `service_mcp_client_secret` (bound to the role `admin`). They are
  published defaults.
- Port 8090 instead of 8080 (the hub publishes Argo CD on 8080). The URLs in the vendored values
  were changed accordingly.
- k3d rewrites `*.openchoreo.localhost` with a `coredns-custom` ConfigMap. kind has no such
  hook, so `setup.sh` adds the same rewrite to the CoreDNS Corefile.
- No LoadBalancer in kind: the gateways are reached with `forward.sh`. `*.localhost` resolves
  to 127.0.0.1 in browsers and in curl.
- The 1.3.5 charts, CRDs (`openchoreo.dev`) and portal still carry the name OpenChoreo; release
  1.4 brings the OpenRiti name into the APIs.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### Two APIs and who writes them

OpenRiti splits its resources by author, and the repository follows that split:

| API | Examples | Who writes it | Effect |
|---|---|---|---|
| Platform API | ClusterComponentType `service`, Environment, DeploymentPipeline, ClusterDataPlane | platform team | defines what a "service" becomes and where it may run |
| Developer API | Project, Component, Workload, ReleaseBinding | application teams and agents | says what to run, with which image and endpoints |

The developer never writes a Deployment, Service or HTTPRoute. The ClusterComponentType
`service` is a template with a schema (`replicas`, `resources`, `imagePullPolicy`) and rules,
for example "an external endpoint needs an external gateway". If the platform team changes the
template, every Component of that type follows on its next release.

### From two files to a running service

| Step | Object | Where | Written by |
|---|---|---|---|
| 1 | Component `greeter`, Workload `greeter-workload` | Git → control plane | developer, applied by Flux |
| 2 | ComponentRelease `greeter-7968684486` | control plane | the controller: an immutable snapshot of Component, type and Workload |
| 3 | ReleaseBinding `greeter-development` | control plane | the controller, because `autoDeploy: true` |
| 4 | Deployment, Service, HTTPRoute in `dp-default-shop-development-…` | data plane | the cluster agent, on behalf of the control plane |

![The component in the portal: both environments, the relation to the ClusterComponentType](../screenshots/openriti-01-portal-greeter.png)

### Promotion is a commit

`autoDeploy: true` moves every new release into the first environment of the pipeline. Production
is different: the ReleaseBinding `greeter-production` is a file in Git with a fixed
`releaseName`. The timeline of demo 3:

| Commit in Git | development | production |
|---|---|---|
| setup | release …486 (v1) | not deployed |
| `promote greeter …486 to production` | …486 (v1) | …486 (v1), 2 replicas |
| `greeter: GREETING_VERSION v1 -> v2` | new release …75c (v2) | still …486 (v1) |
| `promote greeter …75c to production` | …75c (v2) | …75c (v2), 2 replicas |

One release, several environments: production runs exactly the snapshot that was tested in
development. Environment-specific settings, here `replicas: 2`, live in the binding, not in the
release. A rollback is a commit that sets the previous `releaseName`.

![Deploy view: development and production, the release per environment](../screenshots/openriti-02-portal-deploy.png)

![demo-3 status: development and production on the same release](../screenshots/openriti-03-promotion-status.png)

The portal also has *Promote* and *Undeploy* buttons. In this setup Git is the source of
intent: Flux reverts a binding that someone changed in the portal back to what the repository
says. In the project's own GitOps setup, the build workflows open pull requests with the
release and binding files instead.

### Where the GitOps engine sits

Flux applies to one cluster: the control plane. It does not know the data plane. The control
plane's own reconciliation delivers to the data planes through the cluster gateway. With several
data planes, each Environment points to another ClusterDataPlane, and the control plane still
holds intent rather than a copy of every object, which is the lesson of the load test in the
chapter. Argo CD or Sveltos could take Flux's place, because the resources are ordinary custom
resources; OpenRiti 1.3 ships a released integration only for Flux.

### Agents use the same door

The control plane MCP server serves the whole API as 130 tools, read and write. The token
decides what an agent may call. A ClusterAuthzRoleBinding maps a claim of the token to a role,
exactly as for portal users (group `developers` → role `developer`):

| Token claim | Role (lab defaults) |
|---|---|
| group `admins`, `developers`, `platform-engineers`, `sres` | `admin`, `developer`, `platform-engineer`, `sre` |
| client `service_mcp_client` | `admin` |

The install binds the MCP try-out client to `admin`, which is convenient and the opposite of the
chapter's rule. For an agent, bind its client to a reader role such as `cluster-reader`, keep the
binding in Git with the other Platform API resources, and let the agent change the platform
through a pull request to `openriti-platform`.
