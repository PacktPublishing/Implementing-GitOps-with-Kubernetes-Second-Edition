# 00 – The local kubara hub

Every other example in this chapter builds on the setup created here: a kind cluster with Argo CD, bootstrapped by kubara, that reconciles a platform repository hosted on a local Git server.

## What happens

```
┌────────────── your machine ───────────────┐
│                                           │
│  .work/platform  ──git push──►  Gitea     │   http://localhost:3000
│  (platform repo)               (Docker,   │
│   config.yaml                   kind net) │
│   catalogs/                       │       │
│   platform-components/            │ pull  │
│   platform-configs/               ▼       │
│   teams/                ┌─ kind: ch14-hub ─┐
│                         │  Argo CD         │
│                         │  ApplicationSets │
│                         │  OpenBao, ESO    │
│                         │  Traefik, Prom.  │
│                         └──────────────────┘
└───────────────────────────────────────────┘
```

`setup.sh` does three things:

1. **Starts Gitea** as a Docker container in the `kind` network. Argo CD reaches it as `http://ch14-gitea:3000`, and you push to it as `http://localhost:3000`. You don't need a GitHub account, and nothing leaves your machine.
2. **Runs `kubara init --local`** in `.work/platform`. Before the bootstrap it points `spec.gitops.repo` at the Gitea URL.
3. **Runs `kubara bootstrap ch14-hub --local`**. This creates the kind cluster, installs Argo CD and OpenBao, and generates the ApplicationSets. It then commits and pushes the result, which is when Argo CD starts reconciling.

From here on, **every change in this chapter is a commit to `.work/platform`**. The helper functions in [`../lib.sh`](../lib.sh) edit files, run `kubara generate`, commit, and push. None of the examples runs `kubectl apply` against the cluster for platform or team state.

> **Keep Git and Argo CD open while you work.**
>
> Every change in the following examples happens under `.work/platform`, and every change is a Git commit you can inspect: browse the history in Gitea at <http://localhost:3000/kubara/platform>, or run `git -C .work/platform log --stat` from `chapter14/`. Keep an eye on that folder.
>
> As soon as the hub is up, open the Argo CD UI in a second window (see *Run it* below). After each script you'll see the new commit arrive, the affected Applications turn `OutOfSync`, and Argo CD sync them. Nothing reaches the cluster any other way. That loop is what the whole chapter is about.

## Diagram

```mermaid
sequenceDiagram
    accTitle: Local hub setup sequence
    accDescr: setup.sh starts Gitea, runs kubara init and bootstrap, kind gets a LoadBalancer IP from cloud-provider-kind, the repository is pushed and Argo CD syncs the platform services.
    autonumber
    actor You
    participant S as setup.sh
    participant G as Gitea (Docker, kind network)
    participant K as kubara CLI
    participant C as kind cluster ch14-hub
    participant L as cloud-provider-kind (sudo)
    You->>S: ./setup.sh
    S->>G: start container, create user kubara
    S->>K: kubara init --local
    S->>S: set spec.gitops.repo to http://ch14-gitea:3000/...
    S->>K: kubara bootstrap ch14-hub --local
    K->>C: create kind cluster
    K->>C: Traefik LoadBalancer Service
    L-->>C: assign LoadBalancer IP
    K->>C: install OpenBao, Argo CD, ApplicationSets
    S->>G: git push (config.yaml, charts, values)
    C->>G: Argo CD pulls the repository
    C->>C: sync platform services (Traefik, cert-manager, Prometheus, ...)
```

## Run it

```bash
# Run from: chapter14/00-local-hub/

# terminal 1 - kubara asks for this when it needs a LoadBalancer IP
sudo cloud-provider-kind

# terminal 2
./setup.sh
export KUBECONFIG=$PWD/../.work/platform/.local/kind.kubeconfig
kubectl get applications -n argocd
```

Argo CD UI: `https://<dnsName>/argocd`, behind the platform's Traefik ingress. `setup.sh` prints the URL; `dnsName` is in `config.yaml` (for example `192.168.97.4.traefik.me`). The certificate isn't trusted locally, so your browser warns once. The user is `wizard`, and the bootstrap prints the password.

Keep the port-forward as a fallback: `kubectl port-forward svc/argocd-server -n argocd 8080:443`, then open <http://localhost:8080/argocd>. The ingress depends on the platform itself (Traefik, `cloud-provider-kind`, a successful sync). If you forgot to push, a secret doesn't match, or a service doesn't roll out, the port-forward still works, because it goes through the Kubernetes API. That's when you need Argo CD most.

Gitea UI: <http://localhost:3000>, user `kubara` / `kubara-local-123`. Every commit an example makes shows up here.

Clean up everything: `./teardown.sh`.

## Learnings

- **Set the repository URL before the bootstrap.** `kubara bootstrap` writes the repository into the Argo CD AppProject (`sourceRepos`). If you bootstrap with the placeholder URL and change it afterwards, re-run the bootstrap and push the regenerated `values-additional.yaml`.
- **The bootstrap creates state that only becomes real after a push.** It regenerates `config.yaml` (for example, the `traefik.me` DNS name for the LoadBalancer IP) and the Argo CD values. Argo CD syncs from Git, not from your working copy.
- **Labels on the cluster secret select services.** kubara turns `services.<name>.status: enabled` into a label `<name>: enabled` on the Argo CD cluster secret. Each catalog service has an ApplicationSet with a cluster generator on that label. This is how one line in `config.yaml` rolls a service out to every matching cluster.
- **macOS needs `sudo cloud-provider-kind`.** kind has no LoadBalancer implementation of its own. kubara waits until Traefik gets an IP, so start `cloud-provider-kind` in a second terminal when it asks. kubara gives up after 20 minutes (`wait for Traefik LoadBalancer IP: context deadline exceeded`). Re-running `setup.sh` continues where it stopped.
- **Recreating the cluster can leave `cloud-provider-kind` behind.** It runs one `kindccm-*` container per LoadBalancer, and those containers outlive the cluster. A new cluster with the same name then never gets an IP. `teardown.sh` removes them. If it still hangs, restart `sudo cloud-provider-kind`.
- **`.local/` is runtime, not GitOps state.** The kubeconfig, OpenBao values, and the kind config stay out of Git (kubara's `.gitignore` already handles this).

## Versions tested

| Tool | Version |
|---|---|
| kubara | v0.19.0 (general catalog 2026.50.2) |
| kind | v0.33.0 (Kubernetes v1.37.0) |
| Argo CD chart | 10.20.6 (from the kubara bootstrap catalog) |
| Gitea | 1.25.4-rootless |
| Docker Desktop | 29.x on Apple Silicon, 16 GB memory assigned |
