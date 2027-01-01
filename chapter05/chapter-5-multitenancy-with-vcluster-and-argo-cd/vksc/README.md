# Guide: building a virtual service catalog (vKSC)

This guide covers steps 3 and 4 of *Exploring multitenancy with vCluster and Argo CD*. Steps 1 and 2
(deploy a vCluster per team, reach its API) are in the [parent folder](../). The lab part is `70`:

```bash
cd chapter05/chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc
./run.sh           # step 3: register vcluster-team-a with labels, deploy cert-manager into it
./run.sh argocd    # step 3 + step 4: also an Argo CD inside vcluster-team-a
./run.sh clean     # remove the vKSC ApplicationSets, what they created, and the registration
```

It needs parts 50 and 60 (`./run-all.sh 50,60`).

## The idea

A vCluster is a normal Kubernetes API for Argo CD. Once it is registered as an Argo CD cluster, the
same tools as for physical clusters apply: cluster labels, the Cluster generator, and the umbrella
charts of the service catalog. The virtual service catalog (vKSC) is the set of services that every
virtual cluster gets. It uses its own label value (`env=vdev`), so it never mixes with the catalog for
physical clusters (`env=dev`, `env=prod`).

```
host cluster (Argo CD)
├── Secret cluster-vcluster-team-a   labels: env=vdev, core-basic=enabled, security-basic=enabled
├── ApplicationSet vksc-cert-manager  selects env=vdev + core-basic + security-basic
│     └── Application vcluster-team-a-cert-manager  ->  cert-manager inside vcluster-team-a
└── ApplicationSet vksc-argocd        selects env=vdev + core-basic + argocd=enabled (step 4)
      └── Application vcluster-team-a-argocd        ->  Argo CD inside vcluster-team-a
```

## Step 3: register the vCluster and point it at the catalog

### 1. Register the vCluster with labels

With the CLI, as the book shows. The context name depends on how you connected: `vcluster connect`
creates contexts such as `vcluster_<name>_<namespace>_<host-context>`, so check it with
`kubectl config get-contexts` first.

```bash
vcluster connect vcluster-team-a -n vcluster-team-a --server=https://vcluster-team-a.example.com
argocd cluster add <vcluster-context> --label env=vdev --label core-basic=enabled \
  --label security-basic=enabled --upsert --name vcluster-team-a
```

`argocd cluster add` creates a ServiceAccount `argocd-manager` inside the vCluster and stores its token
in an Argo CD cluster Secret. The declarative form is that Secret itself. The lab writes it from the
admin kubeconfig that the vCluster chart keeps in the host Secret `vc-vcluster-team-a`:

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: cluster-vcluster-team-a
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    env: vdev
    core-basic: enabled
    security-basic: enabled
stringData:
  name: vcluster-team-a
  server: https://vcluster-team-a.vcluster-team-a:443
  config: |
    {"tlsClientConfig": {"caData": "<base64>", "certData": "<base64>", "keyData": "<base64>"}}
```

Notes:

- The server address must stay reachable for the Argo CD application controller. A `localhost`
  port-forward from `vcluster connect` is not enough. When Argo CD runs in the host cluster, the
  in-cluster Service works as `https://<name>.<namespace>`. Use exactly that form: the vCluster
  certificate is valid for `<name>.<namespace>`, but not for `<name>.<namespace>.svc`. From another cluster, use the TLS passthrough host name (`vcluster-a.example.com` in part 60).
- The Secret holds credentials. Don't commit it in plain text: seal it (Sealed Secrets) or create it
  from a secret store (External Secrets), as in the native multitenancy example.
- Check the result with `argocd cluster list` or
  `kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=cluster --show-labels`.

### 2. Reuse the catalog with label selectors

The vKSC ApplicationSets are the catalog ApplicationSets with a different selector. They use the
same umbrella charts and the same `cluster/<cluster name>/...` values layout, so a vCluster can have
its own override file, exactly like a physical cluster. Example:
[`cert-manager-applicationset.yaml`](cert-manager-applicationset.yaml) selects `env=vdev`,
`core-basic=enabled` and `security-basic=enabled`, and deploys
`chapter-5-building-a-service-catalog-for-kubernetes/security/cert-manager` to `{{name}}`.

Two ways to organise it:

| Option | How | When |
|---|---|---|
| Separate vKSC folder (this lab) | One ApplicationSet per service with `env: vdev` | Virtual clusters get a different, smaller set of services than physical ones |
| Extend the catalog | Add a third generator with `env: vdev` to the catalog ApplicationSets | Virtual and physical clusters get the same services |

Opt-in works as in the catalog: a label on the cluster Secret adds a service; removing the label
removes the Application. Add more vKSC services (monitoring, policies) the same way.

### 3. What the lab shows

- `vcluster-team-a-cert-manager` is Synced and Healthy. Its destination is the vCluster.
- The cert-manager CRDs exist in `vcluster-team-a` but not in `vcluster-team-b`. Each virtual cluster
  has its own API server and CRD registry, so teams can run different CRD versions.
- The cert-manager pods run inside the vCluster. On the host they appear as synced pods in the
  namespace `vcluster-team-a`, subject to its ResourceQuota and LimitRange.

## Step 4 (optional): Argo CD inside each vCluster

The host Argo CD deploys an Argo CD into every vCluster that has the label `argocd=enabled`:
[`argocd-applicationset.yaml`](argocd-applicationset.yaml) uses the catalog's `system/argocd` chart,
and [`cluster/vcluster-team-a/system/argocd/values.yaml`](../../chapter-5-building-a-service-catalog-for-kubernetes/cluster/vcluster-team-a/system/argocd/values.yaml)
makes it smaller (one replica per component, no Ingress). Patch the values per vCluster, as for any
catalog service.

Result: the host Argo CD (platform team) owns the vCluster and its base services. The team's Argo CD
inside the vCluster deploys the team's applications, with its own UI, CLI, projects and RBAC. Reach it
with a port-forward through the vCluster:

```bash
vcluster connect vcluster-team-a -n vcluster-team-a -- kubectl -n argocd port-forward svc/argocd-server 8080:80
```

For real use, expose it with an Ingress or an IngressRouteTCP and a host name, and connect it to your
identity provider (Dex or OIDC).

## What to watch out for

- Delete order: remove the vKSC Applications before you delete a vCluster, or Argo CD keeps trying to
  reach a cluster that is gone. `../run.sh clean` calls `./run.sh clean` first.
- `run.sh clean` does not delete the cert-manager or Argo CD objects through Argo CD (the generated
  Applications have no resources finalizer). It deletes the namespaces and CRDs inside the vCluster
  directly.
- Each service inside a vCluster costs host resources. Size the ResourceQuota of the host namespace
  (`cluster/vcluster-team-*/optimization/vcluster/values.yaml`) for the vKSC, not only for the team's
  workloads.
