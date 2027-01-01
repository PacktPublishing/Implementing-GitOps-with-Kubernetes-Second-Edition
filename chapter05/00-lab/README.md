# 00 – The chapter 5 lab

```bash
cd chapter05/00-lab
./up.sh      # create or repair the lab (idempotent, about 3 minutes)
./down.sh    # delete ch05, ch05-prod, the ch05-* containers, the simple-webapp images and ../.work/
```

## What `up.sh` creates

| Object | Name | Notes |
|---|---|---|
| kind cluster | `ch05` (context `kind-ch05`) | Argo CD runs here. Ports 18580 (Argo CD UI, NodePort 30080) and 18543 (Traefik websecure, NodePort 30444) on 127.0.0.1 |
| kind cluster | `ch05-prod` (context `kind-ch05-prod`) | Second cluster for the cluster generators, registered with label `env=prod` |
| container | `ch05-gitea` | Git server on the Docker network `kind`: http://127.0.0.1:18530, from the clusters http://ch05-gitea:3000 |
| container | `ch05-registry` | OCI registry on the Docker network `kind`: push to `localhost:18550`. Each node has `/etc/containerd/certs.d/localhost:18550/hosts.toml`, which points to http://ch05-registry:5000, so the image name `localhost:18550/...` works on the laptop and in both clusters |
| images | `localhost:18550/simple-webapp:1.0.1-stable`, `:1.1.5-new-ui`, `:1.1.4-feature-login` | Built from [`simple-webapp/`](simple-webapp/README.md); the tags are the ones the book prints (`SIMPLE_WEBAPP_TAGS` in `versions.env`) |
| Helm release | `argocd` in namespace `argocd` | Chart `argo-cd` (same chart and release name as the service catalog, so Argo CD can manage itself later) |
| cluster secrets | `cluster-in-cluster`, `cluster-ch05-prod` | Labels for the generators: in-cluster `env=dev`, `core-basic=enabled`, `security-basic=enabled`; ch05-prod `env=prod` |
| Gitea repository | `gitops/Implementing-GitOps-with-Kubernetes-Second-Edition` | This folder under the path `chapter05/`, plus the overlay below |
| file | `../.work/credentials.env` | Generated passwords for Gitea, Argo CD admin and the team bots (git-ignored) |

`up.sh` never changes your current kubeconfig context (kind switches it on create; the script switches back).

## Files

| File | Purpose |
|---|---|
| `lib.sh` | Shared helpers: `localize`, `apply_local`, `push_book`, `push_dir`, `git_change`, `setyaml`, `wait_app`, `refresh`, `deploy_table` |
| `versions.env` | Lab versions (kind node image, argo-cd chart, sealed-secrets, ESO chart, Gitea, registry, Python base image, simple-webapp tags). Chart versions of the examples are in their `Chart.yaml` |
| `kind/ch05.yaml`, `kind/ch05-prod.yaml` | kind cluster configs (ports; containerd reads `/etc/containerd/certs.d` for the registry) |
| `simple-webapp/` | Source of the sample app and its Dockerfile |
| `overlay/` | Lab-only changes, merged into the Gitea copy of the book repository |

## The overlay: local changes against the book

`push_book` copies `chapter05/` to `.work/book-repo/chapter05/` and merges every YAML file under
`overlay/` into the file with the same path (yq deep merge), or adds it when it does not exist.
The files in the example folders contain no lab settings.

| Overlay file | Why |
|---|---|
| `chapter-5-building-a-service-catalog-for-kubernetes/cluster/in-cluster/system/argocd/values.yaml` | Lab Argo CD settings: NodePort, plain HTTP, RollingSync, apps in any namespace, impersonation. `up.sh` installs Argo CD from its `argo-cd` part; the catalog keeps the same settings when Argo CD manages itself. Turns the Argo CD Ingress off (no DNS, no Let's Encrypt) |
| `.../cluster/in-cluster/networking/traefik/values.yaml` | kind has no load balancer: NodePort 30444 for websecure, smaller CPU request |
| `.../cluster/in-cluster/dns/external-dns/values.yaml` | No DNS provider account: in-memory provider |
| `chapter-5-scale-with-applicationset-generators/traefik-applicationset-example/custom/traefik/values.yaml` | NodePort instead of LoadBalancer, so the Applications become Healthy |

The URLs are rewritten on the way to the cluster by `localize` in `lib.sh`:

| In the book | In the lab |
|---|---|
| `https://github.com/PacktPublishing/Implementing-GitOps-with-Kubernetes-Second-Edition.git` | `http://ch05-gitea:3000/gitops/Implementing-GitOps-with-Kubernetes-Second-Edition.git` |
| `https://dev.azure.com/ORGA-X/<team>/_git/<repo>` | `http://ch05-gitea:3000/<team>/<repo>` |

A demo that commits to the Gitea copy (part 10 does) is undone by the next `push_book`, which every
`run.sh` calls. To change an example for good, change the file in its folder.
