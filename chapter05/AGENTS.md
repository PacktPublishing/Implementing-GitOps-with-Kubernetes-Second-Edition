# Agent guide: chapter 5 examples (GitOps at scale and multitenancy)

You are a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini CLI, ...) asked to run, explain, or
change the examples of chapter 5. This file is your entry point. Humans: see [README.md](README.md).

## What this is

A local lab for chapter 5: Git repository strategies, app of apps, ApplicationSet generators, native
multitenancy with Argo CD projects, a service catalog, and multitenancy with vCluster. It runs on two
kind clusters (`ch05` with Argo CD, `ch05-prod` as a second target). A Gitea container (`ch05-gitea`)
is the Git server: the GitHub and Azure DevOps URLs in the manifests are rewritten to it when a manifest is applied.
A registry container (`ch05-registry`, `localhost:18550`) holds the sample app `simple-webapp`, which `00-lab/up.sh`
builds from `00-lab/simple-webapp/` with the tags the book prints. No example uses an external personal image.

## Before you start

1. Run `./doctor.sh` (add `--json` for machine-readable output). Fix every `FAIL` before you continue.
2. No step needs sudo, a cloud account, a GitHub account, or an API key. The lab needs internet access
   (images, Helm charts, the kubeseal download).
3. The lab owns only the kind clusters `ch05` and `ch05-prod`, the containers `ch05-*` and the local images
   `localhost:18550/simple-webapp:*`. Other kind
   clusters and containers belong to the user: don't stop, delete, or modify them. Always pass
   `--context kind-ch05` (or `kind-ch05-prod`); never change the current kubeconfig context.
4. `00-lab/down.sh` deletes both clusters, the `ch05-*` containers, the simple-webapp images and `.work/`. Ask before you run it.

## Run order

```bash
./run-all.sh              # everything, 7-30 minutes (warm or cold image caches). Or by part:
./run-all.sh 00           # lab: 00-lab/up.sh (clusters, Gitea, registry + simple-webapp build, Argo CD)
./run-all.sh 10           # Git repository strategies (environment branches vs folders)
./run-all.sh 20           # app of apps, ApplicationSet with RollingSync
./run-all.sh 30           # ApplicationSet cluster generators (Traefik on two clusters)
./run-all.sh 40           # native multitenancy: projects, impersonation, SealedSecrets, break-out tests
./run-all.sh 50           # service catalog (deletes the traefik ApplicationSet of 30; its ingress-traefik takes over)
./run-all.sh 60           # vCluster per team (needs 50: catalog chart, Traefik CRDs and NodePort 30444)
./run-all.sh 70           # vKSC: register vcluster-team-a with labels, cert-manager and an Argo CD inside it (needs 60)
./run-all.sh --list 10-30 # print the commands instead of running them
./validate.sh             # offline: YAML, kustomize, Helm renders, script rules; no cluster needed
```

- Working directory: `run-all.sh`, `status.sh`, `doctor.sh`, `validate.sh` and the paths they print are relative
  to `chapter05/`. Each example's `run.sh` lives in its folder (`cd chapter05/<folder> && ./run.sh`); every
  script resolves its own paths, so any working directory works.
- `./status.sh` (or `./status.sh --json`) shows which parts are set up and the next command, so you can resume.
- Every `run.sh` is idempotent, non-interactive (`DEMO_PAUSE=0`, the default), exits non-zero on failure,
  and supports `./run.sh clean` (the service catalog's clean keeps its Applications: Argo CD manages itself). Most take 1-4 minutes; `00`, `50` and `60` take longer (image pulls).
  Run long steps in the background and poll.
- Parts 10-50 need only `00`. Part 60 needs 50, part 70 needs 60. Parts 30 and 50 both own `in-cluster-traefik`:
  whichever runs last deletes the other's ApplicationSet (run 50 after 30).
- Contexts for your own `kubectl`: `kind-ch05`, `kind-ch05-prod`. The kubeconfig is the default one kind writes.

## Rules

- **Change desired state through Git.** Use `git_change <owner/repo> <branch> <message> <command...>` from
  `00-lab/lib.sh`: it clones the Gitea repository into `.work/clones/`, runs the command, commits and pushes.
  Don't `kubectl apply`, `patch` or `edit` objects Argo CD manages; it reverts you. Reading with `kubectl` is fine.
  Documented exceptions: the lab applies the example Application, ApplicationSet and tenant files with
  `apply_local` (that is how the chapter bootstraps them), and part 60 creates a test Deployment inside a vCluster.
- **Keep the example files clean.** The manifests in `chapter-5-*/` are the maintained versions of the book's
  (shortened, illustrative) listings; they may differ from the print and may evolve. Don't put lab URLs,
  NodePorts or other laptop settings into them. Lab-only changes go to `00-lab/overlay/` (merged into the Gitea
  copy) or are done by `localize`. Lab-only additions live in clearly named folders (`argocd/`, `lab-team-repo/`,
  `lab-tests/`). To fix an example permanently, change the file in its folder and re-run its `run.sh`.
- **The repository follows the printed book.** The printed chapter can't change any more. Keep file names, resource
  names, image tags and variables as printed; when the repository must differ, add a row to *Notes for readers of the
  printed book* in README.md instead of silently changing it.
- **Images.** Use `localhost:18550/simple-webapp:<tag>` with a tag from `SIMPLE_WEBAPP_TAGS` in `00-lab/versions.env`
  (`validate.sh` checks it). Add a tag there if an example needs a new one. Don't use personal registries.
- **No tight coupling to the book.** Don't add comments like `# book: <value>` to example files, and keep the
  section-to-folder table in README.md current when you add, rename or move an example.
- Versions: lab versions are pinned in `00-lab/versions.env`; chart versions of the examples in their
  `Chart.yaml` (Argo CD reads them there). `ARGOCD_CHART_VERSION` must equal the version in
  `chapter-5-building-a-service-catalog-for-kubernetes/system/argocd/Chart.yaml`; `doctor.sh` checks it.
- Keep scripts compatible with macOS Bash 3.2: no `mapfile`, no associative arrays, no `${var,,}`. `validate.sh` checks it.
- Use `yq` (mikefarah v4) for YAML edits (`setyaml` in `lib.sh`).
- Never commit `.work/`: it holds generated passwords, sealed secrets and vCluster kubeconfigs. It is git-ignored.
- Host ports are 18530, 18543, 18550, 18580 on 127.0.0.1. Docker containers you add must be named `ch05-*`.

## Endpoints and credentials (lab only)

| What | From the laptop | From inside a cluster | Login |
|---|---|---|---|
| Argo CD | http://127.0.0.1:18580 | `argocd-server.argocd` | `admin` / `ARGOCD_PASS` in `.work/credentials.env` |
| Gitea | http://127.0.0.1:18530 | http://ch05-gitea:3000 | `gitops` / `GITEA_PASS` in `.work/credentials.env` |
| Registry | `localhost:18550` (push, `curl http://127.0.0.1:18550/v2/_catalog`) | image names stay `localhost:18550/...`; containerd maps them to http://ch05-registry:5000 | none |
| Team repositories (private) | http://127.0.0.1:18530/dev-team-a/application | http://ch05-gitea:3000/dev-team-a/application | `dev-team-a-bot` / `TEAM_A_PASS` (read only); same for b |
| Traefik websecure (after 50) | https://127.0.0.1:18543 | | none; routes by SNI, e.g. `vcluster-a.example.com` |
| vCluster kubeconfigs (after 60) | `.work/vcluster/kubeconfigs/vcluster-team-*.yaml` | | use with `--server https://127.0.0.1:18543 --tls-server-name vcluster-a.example.com` |

Use `127.0.0.1`, not `localhost`: the ports are published on IPv4 only.

## Where things are

| Path | What |
|---|---|
| `00-lab/lib.sh` | Shared helpers: `localize`, `apply_local`, `push_book`, `push_dir`, `git_change`, `setyaml`, `wait_app`, `refresh`, `deploy_table` |
| `00-lab/versions.env` | Lab versions in one place, including the simple-webapp tags |
| `00-lab/simple-webapp/` | Source of the sample app (Python standard library + Dockerfile) |
| `00-lab/overlay/` | Lab-only values merged into the Gitea copy of the book repository ([00-lab/README.md](00-lab/README.md)) |
| `chapter-5-effective-git-repository-strategies/` | 10: `environment-branches/`, `folders-for-environments/`, lab ApplicationSets in `argocd/` |
| `chapter-5-the-app-of-apps-approach/` | 20: `app-of-app/`, `app-of-apps/`, `applicationsets/` |
| `chapter-5-scale-with-applicationset-generators/` | 30: Traefik umbrella chart and ApplicationSet |
| `chapter-5-native-multitenancy-with-argo-cd/` | 40: `dev-team-a/`, `dev-team-b/` (book), `lab-team-repo/`, `lab-tests/` (lab) |
| `chapter-5-building-a-service-catalog-for-kubernetes/` | 50: umbrella charts, per-cluster values in `cluster/`, `applicationsets/` |
| `chapter-5-multitenancy-with-vcluster-and-argo-cd/` | 60: one Application per team, `bonus/connect_vcluster_fleet.sh` |
| `chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/` | 70: vKSC guide (README), two ApplicationSets (`env=vdev`), `run.sh` |
| `.work/` | Credentials, clones, the Gitea copy (`book-repo/`), sealed secrets, kubeseal binary; safe to delete when the lab is down |

## Troubleshooting (seen during testing)

| Symptom | Cause and fix |
|---|---|
| Apps of the `default` project fail: `no matching service account found for destination server ...` | Impersonation is on and enforced. The lab sets `application.sync.impersonation.enforced: "false"` (overlay `system/argocd/values.yaml`); re-run `00-lab/up.sh` |
| `test-escalation`: `error running kubectl auth reconcile: ... nil pointer dereference` | Argo CD 3.6.7 with client-side apply of RBAC objects under impersonation. Use the sync option `ServerSideApply=true` to see the real `forbidden` error |
| Traefik Application stays `Progressing` | Service type LoadBalancer on kind. The lab overlay sets `service.spec.type: NodePort` (Traefik chart 43 has `service.spec.type`, not `service.type`) |
| Traefik: `at '/service': additional properties 'type' not allowed` | Chart 43 moved the type to `service.spec.type` |
| vCluster pod `CreateContainerConfigError`: `container's runAsUser breaks non-root policy` | The chart sets `runAsUser: 0` on the container. `optimization/vcluster/values.yaml` now sets 12345 |
| external-dns: `missing property 'policy'` | Chart 1.21+ needs `policy`; set in `dns/external-dns/values.yaml` |
| Kyverno: `does not support running with 0 replicas` | Fixed in `security/kyverno/values.yaml` (1 per controller) |
| A catalog app: `Missing value file` | The ApplicationSets set `ignoreMissingValueFiles: true`; check you applied the current files |
| `vcluster connect ... -- kubectl apply -f -` fails with `control characters are not allowed` | The CLI prints log lines to stdout. Use `-s` (silent) and don't pipe YAML through it |
| `vcluster connect` starts a Docker container `vcluster_...` | That is the background proxy. The lab passes `--background-proxy=false` (container names must start with `ch05-`) |
| Team workload rejected in `dev-team-*` | Pod Security `restricted` and a quota on limits: numeric `runAsUser`, `runAsNonRoot`, seccomp, drop ALL, resource limits |
| `ErrImagePull` for `localhost:18550/simple-webapp`: `dial tcp [::1]:18550: connection refused` | containerd ignores `/etc/containerd/certs.d`: the clusters were created before the registry setting in `00-lab/kind/*.yaml`. Run `00-lab/down.sh` and `00-lab/up.sh` (ask first) |
| A vKSC app: `x509: certificate is valid for … vcluster-team-a.vcluster-team-a, not vcluster-team-a.vcluster-team-a.svc` | Register the vCluster as `https://<name>.<namespace>:443`; then hard-refresh the app (Argo CD caches the failed state) |
| `in-cluster-traefik` belongs to the wrong ApplicationSet | Parts 30 and 50 both generate it. Run part 50 again (`./status.sh` says so) |
| `connection refused` on the API server after Docker restarted | `kind export kubeconfig --name ch05` changes the current context; save and restore it, or use `kind get kubeconfig --name ch05` |

## Deeper references

- This chapter's docs index for LLMs: [llms.txt](llms.txt)
- Argo CD: https://argo-cd.readthedocs.io (ApplicationSet, apps in any namespace, impersonation, progressive syncs) ·
  vCluster: https://www.vcluster.com/docs · Sealed Secrets: https://github.com/bitnami/sealed-secrets ·
  External Secrets: https://external-secrets.io
