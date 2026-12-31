# 30 – Sveltos: the fleet manager

Chapter sections: *Sveltos: the fleet manager*, *Bootstrapping: Sveltos*,
*Agent-ready GitOps* (Sveltos MCP server), Table 15.2 (*Fleet promotion*, *Reacting to events*,
*Values from live resources*), and the explanation of agents and classifiers below Table 15.7.

## What happens - Overview

![](../images/30-overview.png)

Architecture shown here: **one hub, label selectors, and nothing of Sveltos on the managed
clusters**. Sveltos runs in agentless mode (Mode 2): the `sveltos-agent` and
`drift-detection-manager` for each cluster run on the hub and watch the cluster's API server. Next to them on the hub: addon-controller,
event-manager, classifier-manager, the MCP server and the dashboard. On `kind-dev` and
`kind-prod` you find only what the profiles deploy.

## Run

Run every command from this folder. The scripts find their own paths, so they also work from elsewhere, but the relative paths below assume `chapter15/30-sveltos`:

```bash
cd chapter15/30-sveltos
../04-sveltos-register.sh            # install Sveltos + dashboard, register dev and prod
./demo-1-labels.sh                   # 05-clusterprofile.yaml: a label decides who gets the baseline
./demo-2-templating-drift.sh         # one add-on profile, values per cluster, drift repaired from the hub
./demo-3-cluster-promotion.sh start  # ClusterPromotion: dev first ...
./demo-3-cluster-promotion.sh approve   # ... prod after approval
./demo-3-cluster-promotion.sh upgrade   # new chart version: again dev only, then approve
./demo-4-events.sh                   # label a namespace as tenant: guardrails appear (self-service)
./demo-4-events.sh cleanup           # remove the label: the guardrails are withdrawn
./demo-5-classifier.sh               # classifier labels clusters with Flux; a profile follows the label
./demo-6-mcp.sh                      # MCP server: 28 tools, and the licence boundary for external tools
```

Dashboard: http://127.0.0.1:8082, token from `./dashboard-token.sh` (user `platform-operator`,
role `sveltos-dashboard-editor`).

## What each demo shows

| Demo | Unique strength from the chapter | What to look at |
|---|---|---|
| register | the lightest bootstrap: install the hub, register clusters, nothing on the spokes | `kubectl get sveltosclusters -A --show-labels`; no Sveltos pod on dev or prod |
| 1 labels | *Label-driven fleet matching* | relabel `dev` to `env=prod` and back: the baseline arrives and is withdrawn, no Git change per cluster |
| 2 templating, drift | templated values from each cluster; *drift detection* | message and replicas differ per cluster from one profile; a manual change to the pod template is reverted. In our test a change of `spec.replicas` alone was not reverted |
| 3 ClusterPromotion | *Fleet promotion as an object* | stage status *Paused: Awaiting Manual Approval*; prod changes only after `approve`. Free for two ClusterPromotion objects |
| 4 events | *Events that become self-service* | EventSource (CEL) → EventReport → generated ClusterProfile → quota, limits, isolation in the new namespace |
| 5 classifier | *Classification and events* | label `flux=present` set by the classifier; this needs the `sveltos-agent`. Profiles on labels you set yourself (like `env`) do not |
| 6 MCP | *Sveltos ships an integrated MCP server* | `tools/list` returns 28 tools; the free `installation_status` answers, the licensed `list_cluster_promotions` returns `valid Sveltos license is required` |

Agents in this setup: the `sveltos-agent` runs as soon as a Classifier or EventSource needs
it; the `drift-detection-manager` runs for clusters with a `ContinuousWithDriftDetection`
profile. Both run on the hub here (`kubectl -n projectsveltos get deploy`), one of each per
managed cluster. Agent grouping (one agent for many clusters) is an enterprise feature and
not used in the lab.

Tested in the lab on 31 December 2026, without a licence: the dashboard's built-in MCP client
works. *Verify Installation* on the overview page reports "Sveltos is correctly installed", and
*Debug* on a cluster page runs the diagnosis ("nothing to debug"). See
`../screenshots/sveltos-13-dashboard-mcp-verify.png` and `sveltos-14-dashboard-mcp-debug-cluster.png`.
Whether that stays free in later releases is the open `[TBD]` in the chapter.

The licence boundary is per tool, not per client. According to the Sveltos maintainers, four
tools are free and the dashboard calls them (every *Debug* button is a call to the mcp-server);
the other 20+ need a licence. Called from an external client without a licence on 31 December
2026, these tools answered: `installation_status`, `list_deployement_errors`,
`list_pending_profiles_for_cluster`, `analyze_profile_deployment`, `analyze_classifier_pipeline`
and `analyze_event_deployment_pipeline`. All others returned `valid Sveltos license is required`.
The difference between four and six is open with the maintainers.

## Files

| Path | Purpose |
|---|---|
| `install.sh` | Sveltos chart in agentless mode, dashboard chart, dashboard user |
| `../05-clusterprofile.yaml` | `prod-baseline`, the profile from the chapter, with its content |
| `manifests/fleet-podinfo.yaml` | Helm add-on with templated values and drift detection |
| `manifests/cluster-promotion.yaml` | ClusterPromotion dev → prod with manual approval |
| `manifests/event-tenant-namespace.yaml` | EventSource, EventTrigger and the guardrail template |
| `manifests/classifier.yaml` | Classifier `has-flux` and the profile that uses its label |
| `manifests/dashboard-values.yaml`, `manifests/dashboard-user.yaml` | NodePort 30082 and the login identity; the user may edit profiles and approve promotions |

Argo CD managing Sveltos from Git (the kubara pattern) is in `../50-argocd-plus-sveltos`.

## Explained (optional)

Read this if a step above is not obvious. Nothing here needs to be run.

### Labels decide, not lists of clusters

A ClusterProfile names no cluster. It names labels. `prod-baseline` selects `env=prod`. Demo 1
changes one label on the hub:

| Step | Labels of `dev` | `prod-baseline` on dev |
|---|---|---|
| start | `env=dev` | not there |
| relabel to `env=prod` | `env=prod` | Sveltos deploys it shortly after |
| relabel back to `env=dev` | `env=dev` | Sveltos removes it |

Nothing changed in Git and no profile was edited. With a hundred clusters, putting a cluster
into the prod baseline is still one label.

![Registered clusters with their labels](../screenshots/sveltos-02-clusters.png)

### Templating: one profile, different values per cluster

`fleet-podinfo` fills its Helm values from each cluster's own object:

```yaml
replicaCount: {{ if eq (index .Cluster.metadata.labels "env") "prod" }}2{{ else }}1{{ end }}
ui:
  message: "{{ .Cluster.metadata.name }} ({{ index .Cluster.metadata.labels "env" }}, ...)"
```

| Cluster | `replicaCount` | message |
|---|---|---|
| dev | 1 | `dev (dev, ...): delivered by Sveltos` |
| prod | 2 | `prod (prod, ...): delivered by Sveltos` |

Without templating this would be two profiles, or two values files per cluster.

### Drift detection: what is reverted, and what was not

`syncMode: ContinuousWithDriftDetection` makes Sveltos watch the objects it deployed. Demo 2
changes the Deployment on prod by hand:

| Manual change on prod | Result in our test |
|---|---|
| an environment variable in the pod template | reverted within seconds |
| only `spec.replicas` | not reverted |

So drift detection covers what Sveltos wrote, but do not count on it for every field. Check
the fields that matter to you.

![fleet-podinfo with drift detection](../screenshots/sveltos-03b-profile-detail.png)

### ClusterPromotion: one object, two stages, one approval

The ClusterPromotion holds the configuration once and lists the stages in order. The dev stage
has a manual trigger with `approved: false`:

| Command | dev | prod |
|---|---|---|
| `start` | podinfo 6.9.3 deployed | *Waiting for approval* |
| `approve` (sets `approved: true`) | 6.9.3 | 6.9.3 is deployed |
| `upgrade` (chart version 6.9.4) | 6.9.4 | stays on 6.9.3, waits again |
| `approve` | 6.9.4 | 6.9.4 |

`approved` resets itself after each promotion, which is why the upgrade waits again.
prod changes only after dev is fully deployed and someone approves.

In the dashboard, approving needs `patch` on `clusterpromotions`. The role
`sveltos-dashboard-editor` from the Sveltos chart can only read them, so without the extra role
`sveltos-promotion-approver` in `manifests/dashboard-user.yaml` the dashboard refuses the
approval without saying which permission is missing. Who may approve is Kubernetes RBAC: give
the approver role only to the people who decide about prod. Compare with Kargo in
`../40-kargo`, which does the same with a separate tool.

![dev done, prod waiting for approval](../screenshots/sveltos-05-promotion-awaiting-approval.png)

![New version: again dev first, prod waits](../screenshots/sveltos-07-promotion-upgrade-awaiting.png)

### Events: a label on a namespace becomes guardrails

A team creates a namespace on dev and labels it `platform.example.io/tenant=true`. Then:

1. The **EventSource** `tenant-namespace` checks every namespace with a CEL rule and matches this one.
2. The `sveltos-agent` for dev (running on the hub, agentless mode) reports the match to the hub (an EventReport).
3. The **EventTrigger** `tenant-guardrails` creates a profile for this namespace (`oneForEvent: true`:
   one per namespace) from the template in the ConfigMap, with the namespace name filled in.
4. Sveltos deploys it to dev:

| Object | Content |
|---|---|
| ResourceQuota `tenant-quota` | at most 10 pods, 1 CPU and 2 GiB memory requested |
| LimitRange `tenant-defaults` | defaults per container: request 50m / 64Mi, limit 200m / 256Mi |
| NetworkPolicy `tenant-isolation` | ingress only from pods in the same namespace |

The team asked for nothing but a label. The platform team wrote the template once. The guardrails
stay until the label is removed (`./demo-4-events.sh cleanup`); then Sveltos withdraws them.

![labelled namespace → quota, limits, network policy](../screenshots/sveltos-10-events-terminal.png)

### Classifier: labels that Sveltos sets itself

`env` is a label you set. `flux=present` is set by Sveltos: the Classifier `has-flux` checks
whether a cluster has the Flux CRD `kustomizations.kustomize.toolkit.fluxcd.io`. dev and prod
have it (from `20-flux`), so both get the label, and the profile `flux-readers` deploys a
read-only ClusterRole for Flux objects there. The check runs in the `sveltos-agent`; profiles
that only use labels you set yourself do not need the agent.

![Classifier has-flux on two clusters](../screenshots/sveltos-11-classifiers.png)
