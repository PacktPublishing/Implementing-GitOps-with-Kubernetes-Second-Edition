# Chapter 2 examples

Companion files for chapter 2, "Navigating Cloud-Native Operations with GitOps". The book explains
the approach; this folder holds the files and is kept up to date. If a version, image or command
here differs from the printed book, the repository is the newer state.

## Book section → example

| Book section | Here | Script |
|---|---|---|
| Installing kind and creating your first cluster | `kind create cluster` (any name; the script uses `ch02-examples`) | `00-lab/up.sh` |
| Declaring your cluster in YAML | [`kind-config.yaml`](kind-config.yaml) (one control plane, two workers) | – |
| Kubernetes manifest | [`hw-gitops-folks-pod.yaml`](hw-gitops-folks-pod.yaml) (echo-server Pod) | `10-hello-world/run.sh` |
| Our first deployment, Port forwarding | [`hello-world-deployment.yaml`](hello-world-deployment.yaml) (`nginxdemos/hello`, NodePort 30007) | `10-hello-world/run.sh` |
| Dockerfile (build, run 1.0) | [`Docker_Hello_World/`](Docker_Hello_World/) (`app.py`, `dockerfile`, `requirements.txt`) | `20-docker-hello-world/run.sh docker` |
| Manual application delivery (2.0, `/datetime`, deploy) | `Docker_Hello_World/app.py` (commented `/datetime` block), `first-cd-pipeline-deployment.yaml` | `20-docker-hello-world/run.sh` |
| Bootstrapping a local GitOps platform with kubara | the upstream kubara release, see [kubara](#kubara-local-evaluation) | `30-kubara-bootstrap/run.sh` |
| Troubleshooting the examples | [two alternative setups](#if-the-kubara-steps-fail-two-alternative-setups) | `30-kubara-bootstrap/from-source.sh` |

If you read the printed book, see [Notes for readers of the printed book](#notes-for-readers-of-the-printed-book)
for the places where the book and the current tools differ.

The numbered folders hold small scripts that run each example end to end on a local kind
cluster. They are optional: the sections below also show the plain commands.

## Using it with a coding agent

The folder is ready for Claude Code, Codex, Cursor, Copilot, or Gemini CLI: start the agent in
`chapter02/` and ask it to run or explain an example. It reads [AGENTS.md](AGENTS.md) (also
through `CLAUDE.md` and `GEMINI.md`) and [llms.txt](llms.txt).

```bash
cd chapter02
./doctor.sh      # preflight checks; --json for agents and CI
./status.sh      # which examples are done, and the next command; --json
./run-all.sh     # everything in order, or a selection: ./run-all.sh 10,20 or 00-40; --list
```

## Requirements

Docker, kind, kubectl and curl for the hello-world examples (10, 20). The kubara example (30)
also needs kubara (tested: v0.19.0, pinned in `00-lab/versions.env`), Helm, yq, git,
`cloud-provider-kind`, and about 8 GB of Docker memory. Alternative setup B below also needs Go.
Tested on macOS (arm64) with Docker 29, kind 0.33, Helm 4.3, kubara 0.19.0 and macOS Bash 3.2
on 1 January 2027.

Everything the scripts create is named `ch02*`: the kind clusters `ch02-examples` and
`ch02-kubara`, the container `ch02-gitea`, and the images `ch02-hello-world-py-app:1.0` and `:2.0`.
The hello-world image is always built locally from `Docker_Hello_World/`; nothing is pulled from
a personal registry account. The scripts write kubeconfigs to `.work/` and never change your
`~/.kube/config` or current context. Host ports are 18200-18204 on 127.0.0.1 (see `00-lab/versions.env`).

## Order

```bash
cd chapter02                     # all paths below are relative to chapter02/
00-lab/up.sh                     # 00: kind cluster ch02-examples, namespace gitops-kubernetes
10-hello-world/run.sh            # 10: hw-gitops-folks-pod.yaml, hello-world-deployment.yaml
20-docker-hello-world/run.sh     # 20: build 1.0, enable /datetime, build 2.0, kind load, first-cd-pipeline-deployment.yaml
30-kubara-bootstrap/run.sh       # 30: kubara init --local, bootstrap --local (needs: sudo cloud-provider-kind)
00-lab/down.sh                   # remove everything the scripts created
```

## Example 10: first manifests

The book creates a cluster named `gitops` and uses its context. Any kind cluster works:

```bash
kind create cluster --name gitops
kubectl apply -f hw-gitops-folks-pod.yaml          # "Kubernetes manifest": a single Pod
kubectl get pod hw-gitops-folks

kubectl create namespace gitops-kubernetes
kubectl apply -f hello-world-deployment.yaml
kubectl -n gitops-kubernetes rollout status deployment/hello-world-deployment
kubectl port-forward deployment/hello-world-deployment --namespace gitops-kubernetes 9000:80
curl http://localhost:9000                         # in a second terminal
```

What to look at (observed output):

```text
NAME                  TYPE       CLUSTER-IP     EXTERNAL-IP   PORT(S)        AGE
hello-world-service   NodePort   10.96.93.180   <none>        80:30007/TCP   4s

<title>Hello World</title>
<p><span>Server&nbsp;address:</span> <span>127.0.0.1:80</span></p>
<p><span>Server&nbsp;name:</span> <span>hello-world-deployment-5689c9458d-lnslx</span></p>
```

- The page shows the pod name. Scale the Deployment and call it a few times to see different pods.
- The Service is a NodePort (30007). On kind the node port is not published to your host, so
  use the port-forward. From inside the node it works:
  `docker exec <cluster>-control-plane curl -s localhost:30007`.
- `registry.k8s.io/e2e-test-images/echoserver:2.5` starts on every architecture, but on arm64
  nodes (Apple Silicon) it answers HTTP requests with an empty reply and logs
  `PANIC: unprotected error in call to Lua API`. The Pod is still `Running`, which is all the
  section needs. For a working echo server on arm64, use
  `registry.k8s.io/e2e-test-images/agnhost:2.68.0` with `args: ["netexec", "--http-port=8080"]`.

## Example 20: Docker hello world and manual delivery

`Docker_Hello_World/app.py` is a Flask app on port 8080 with the routes `/`, `/name/<name>` and `/<name>`
(the book's `curl localhost:8080/[YOUR_NAME_HERE]`). The
`/datetime` route of version 2.0 is in the file as a commented block: uncomment it for the "Local
development" step. The Dockerfile builds on `python:3.14-slim` and runs as the unprivileged user
`appuser`.

Version 1.0, as checked in:

```bash
cd Docker_Hello_World
docker build -t hello-world-py-app:1.0 .
docker run -p 8080:8080 -ti hello-world-py-app:1.0
curl http://localhost:8080/               # Hello, World!      (second terminal)
curl http://localhost:8080/name/GitOps    # Hello, GitOps
curl http://localhost:8080/GitOps         # Hello, GitOps      (book: localhost:8080/[YOUR_NAME_HERE])
```

Version 2.0: uncomment the `/datetime` block in `app.py`, then:

```bash
docker build -t hello-world-py-app:2.0 .
docker run -p 8080:8080 -ti hello-world-py-app:2.0
curl http://localhost:8080/datetime       # 2027-01-01 12:39:50
```

Deploy it. `first-cd-pipeline-deployment.yaml` uses the placeholder image
`yourusername/hello-world-py-app:2.0`. Either push your image and put your account in the file
(the book's way), or skip the registry with `kind load docker-image` (the book's side box):

```bash
# a) through a registry
docker tag hello-world-py-app:2.0 <you>/hello-world-py-app:2.0 && docker push <you>/hello-world-py-app:2.0
sed 's#yourusername/#<you>/#' first-cd-pipeline-deployment.yaml | kubectl apply -f -

# b) without a registry (kind only)
kind load docker-image hello-world-py-app:2.0 --name gitops
sed 's#yourusername/hello-world-py-app:2.0#hello-world-py-app:2.0#' first-cd-pipeline-deployment.yaml | kubectl apply -f -

kubectl -n gitops-kubernetes rollout status deployment/first-cd-pipeline-deployment
kubectl port-forward deployment/first-cd-pipeline-deployment --namespace gitops-kubernetes 8080:8080
curl http://localhost:8080/datetime
kubectl delete -f first-cd-pipeline-deployment.yaml
```

The Service listens on port 80 and forwards to the container port 8080 (NodePort 30008).

What to look at (observed output of `20-docker-hello-world/run.sh`):

```text
==> 1. docker build -t ch02-hello-world-py-app:1.0 Docker_Hello_World/
    user=appuser exposed={"8080/tcp":{}} cmd=["python","app.py"]
    GET /             -> Hello, World!
    GET /name/GitOps  -> Hello, GitOps
    GET /GitOps       -> Hello, GitOps   (book: curl localhost:8080/[YOUR_NAME_HERE])
    GET /datetime     -> Hello, datetime   (no /datetime route yet, so /<name> answers)
==> 2. uncomment the /datetime route (copy in .work/), docker build -t ch02-hello-world-py-app:2.0
    GET /datetime     -> 2026-12-31 23:51:46
==> curl through kubectl port-forward (127.0.0.1:18201 -> service port 80 -> container 8080)
    GET /                 -> Hello, World!
    GET /name/Kubernetes  -> Hello, Kubernetes
    GET /datetime         -> 2026-12-31 23:51:49
```

- The script never edits `Docker_Hello_World/app.py`; it uncomments the block in a copy under `.work/`.
- The image tag is `2.0`, not `latest`, so Kubernetes uses `imagePullPolicy: IfNotPresent` and
  takes the image that `kind load` put on the node. With `latest` it would try a registry.
- Build on Apple Silicon, run on amd64 (or the other way round)? Build a multi-arch image with
  `docker buildx build --platform linux/amd64,linux/arm64 ... --push` (book: "Multi-architecture
  images with buildx").
- The app starts Flask's development server with `debug=True`. That is fine for this demo, but
  never expose it: the Werkzeug debugger can run code.
- The Deployment has no readiness probe. Kubernetes marks the pod Ready before Flask listens, so
  the first request right after a rollout can be refused for a second.

## kubara local evaluation

### The book's flow with the current kubara release

Install kubara with Homebrew (`brew tap kubara-io/tap && brew install kubara`), the installation
script from https://docs.kubara.io, or a release binary (see setup A below). The version the
repository is tested with is `KUBARA_VERSION` in `00-lab/versions.env` (v0.19.0). Newer releases
should work; the kubara docs are the reference, because flags change between releases.

Then work in a clone of an empty Git repository of your own (public is simplest):

```bash
kubara --version                          # kubara version v0.19.0
kubara init --local                       # writes config.yaml, detects the Git remote "origin"
# private repository only: export GITOPS_USERNAME and GITOPS_PASSWORD, or GITOPS_SSH_PRIVATE_KEY_PATH
kubara bootstrap --local test-cluster     # start `sudo cloud-provider-kind` in a second terminal when asked
git status --short                        # review, then commit and push the generated files
kubectl --kubeconfig .local/kind.kubeconfig get applications -n argocd
kubectl --kubeconfig .local/kind.kubeconfig port-forward svc/argocd-server -n argocd 8080:443
# open https://localhost:8080/argocd, user wizard, password from the bootstrap output
```

The Day-2 change: edit `config.yaml`, run `kubara generate --helm`, check `git diff`, commit, push,
and watch Argo CD. Clean up with `kind delete cluster --name test-cluster`.

What `kubara init --local` writes (v0.19.0): `config.yaml` (`apiVersion: kubara.io/v1alpha7`),
`.gitignore` (ignores `.env` and `.local/`), `env.example` (the optional `GITOPS_*` and
`ARGOCD_PASSWORD` variables) and `renovate.json`. The default catalogs of v0.19.0 are
`oci://ghcr.io/kubara-io/catalogs/general:2026.50.2` and `.../bootstrap:2026.50.2`; both are public.

### Example 30: the same flow as a script

`30-kubara-bootstrap/run.sh` runs the flow above against a local Git server, so you need no
GitHub account:

1. It starts Gitea (`ch02-gitea`, http://127.0.0.1:18203) and uses a public repository there.
2. In `.work/kubara-platform` it runs `kubara init --local` with the catalogs from `versions.env`,
   renames the cluster from `test-cluster` to `ch02-kubara` in `config.yaml`, runs
   `kubara generate --helm`, and pushes.
3. It runs `kubara bootstrap --local ch02-kubara`, pushes the result, and waits until all Argo CD
   applications are Synced and Healthy. The wizard password is set through `ARGOCD_PASSWORD`
   and stored in `.work/argocd-password`.

`./run.sh prepare` does steps 1 and 2 and needs no human. `./run.sh ui` starts the Argo CD
port-forward (https://127.0.0.1:18204/argocd). `./run.sh delete` removes the cluster, Gitea and
the platform repository. Observed output of `./run.sh prepare`:

```text
==> kubara init --local (catalogs from versions.env)
==> config.yaml: cluster name test-cluster -> ch02-kubara
==> kubara generate --helm
    config.yaml: kubara.io/v1alpha7, cluster ch02-kubara, repo http://ch02-gitea:3000/kubara/platform.git
    catalogs: oci://ghcr.io/kubara-io/catalogs/general:2026.50.2, bootstrap: oci://ghcr.io/kubara-io/catalogs/bootstrap:2026.50.2
    enabled: cert-manager external-secrets homer-dashboard kube-prometheus-stack metrics-server traefik
    ok pushed: kubara init --local (ch02-kubara) (b5dc4c8)
```

The full bootstrap needs `sudo cloud-provider-kind`; see the test status in [AGENTS.md](AGENTS.md).

## If the kubara steps fail: two alternative setups

kubara moves fast. If the steps above fail with the kubara you installed, use one of these two
setups. Both use the tested version from `00-lab/versions.env` (`KUBARA_VERSION`, and the catalogs
`KUBARA_GENERAL_CATALOG_REF` and `KUBARA_BOOTSTRAP_CATALOG_REF`). Then follow the book's flow, or
run `30-kubara-bootstrap/run.sh`.

### Setup A: the tested release binary with the catalogs pinned

Download the release for your platform from GitHub and check it:

```bash
V=0.19.0; OS=darwin; ARCH=arm64          # OS: darwin, linux; ARCH: amd64, arm64 (Windows: .zip)
curl -fsSLO https://github.com/kubara-io/kubara/releases/download/v$V/kubara_${V}_${OS}_${ARCH}.tar.gz
curl -fsSLO https://github.com/kubara-io/kubara/releases/download/v$V/kubara_${V}_checksums.txt
grep "_${OS}_${ARCH}.tar.gz$" kubara_${V}_checksums.txt | shasum -a 256 -c
tar xzf kubara_${V}_${OS}_${ARCH}.tar.gz kubara && ./kubara --version
```

Pass the tested catalogs explicitly, so a newer default catalog cannot change the result:

```bash
./kubara --catalog oci://ghcr.io/kubara-io/catalogs/general:2026.50.2 \
  init --local --bootstrap-catalog oci://ghcr.io/kubara-io/catalogs/bootstrap:2026.50.2
```

kubara writes both references into `config.yaml` (`spec.hub.catalogs`, `spec.bootstrapCatalog`),
so `generate` and `bootstrap` use them too. With the script: `KUBARA_BIN=$PWD/kubara 30-kubara-bootstrap/run.sh`
(it always passes the catalogs from `versions.env`).

### Setup B: build kubara from source and keep the catalogs on disk

`30-kubara-bootstrap/from-source.sh` builds kubara from the upstream source at the tested tag and
pulls the two catalogs once into `.work/catalogs/`. After that, `kubara init` and
`kubara generate` need no registry. It needs git and Go. What it runs:

```bash
git clone --depth 1 --branch v0.19.0 https://github.com/kubara-io/kubara .work/kubara-src
(cd .work/kubara-src/src && CGO_ENABLED=0 go build -ldflags "-X main.version=v0.19.0" -o ../../bin/kubara .)
.work/bin/kubara catalog pull oci://ghcr.io/kubara-io/catalogs/general:2026.50.2
.work/bin/kubara catalog unpackage oci://ghcr.io/kubara-io/catalogs/general:2026.50.2 .work/catalogs/general
# the same for oci://ghcr.io/kubara-io/catalogs/bootstrap:2026.50.2 -> .work/catalogs/bootstrap
```

The Go module is in the `src/` folder of the kubara repository, so
`go install github.com/kubara-io/kubara@v0.19.0` does not work. Use the clone.

Use the local catalogs (absolute paths, or paths relative to the working directory):

```bash
kubara --catalog /path/to/catalogs/general init --local --bootstrap-catalog /path/to/catalogs/bootstrap
kubara generate --helm
```

With the script:

```bash
30-kubara-bootstrap/run.sh delete        # start from an empty platform repository
KUBARA_BIN=$PWD/.work/bin/kubara KUBARA_GENERAL_CATALOG=$PWD/.work/catalogs/general \
  KUBARA_BOOTSTRAP_CATALOG=$PWD/.work/catalogs/bootstrap 30-kubara-bootstrap/run.sh
```

Tested on 1 January 2027: the build takes about 15 s, and `kubara init --local` and
`kubara generate --helm` with the local catalogs worked with all network access blocked and an
empty kubara cache. The bootstrap itself still downloads container images and Helm charts.

## Notes for readers of the printed book

The printed chapter was written with an older kubara release. Where it differs from the current
tools, this repository is the newer state.

| Page | The book | Now |
|---|---|---|
| 15 | `registry.k8s.io/e2e-test-images/echoserver:2.5` | On arm64 nodes (Apple Silicon) the Pod runs but answers with an empty reply. For a working echo server use `registry.k8s.io/e2e-test-images/agnhost:2.68.0` with `args: ["netexec", "--http-port=8080"]` |
| 28 | `curl localhost:8080/[YOUR_NAME_HERE]` | Works: the image you build from `Docker_Hello_World/` answers on `/<name>` and on `/name/<name>` |
| 36 | `kubara version v0.14.0` | Tested with v0.19.0 (see `00-lab/versions.env`). A newer kubara prints a newer version |
| 37 | Steps 1-2: `kubara init --prep --local`, then edit `.env` | kubara v0.18.0 removed `--prep` (`in v0.18.0+, the --prep flag was removed in favor of just using 'kubara init'`). Skip both steps and run `kubara init --local`. It reads the Git URL from the remote `origin`. For a private repository, export `GITOPS_USERNAME`/`GITOPS_PASSWORD` or `GITOPS_SSH_PRIVATE_KEY_PATH` before the bootstrap. The wizard password is generated and printed by the bootstrap (or set `ARGOCD_PASSWORD`) |
| 37 | "Never commit secrets": `.env` and `.local/` | There is no `.env` by default any more. `.local/` still holds the kubeconfig; kubara's `.gitignore` ignores both |
| 38 | Step 9: "the repository configured in .env" | The repository is in `config.yaml` (`spec.gitops.repo.git`) |
| 39 | `http://localhost:8080/argocd` | `https://localhost:8080/argocd`: the port-forward goes to the HTTPS port 443 |
| 40 | `kubectl get ingress -A` | `kubectl --kubeconfig .local/kind.kubeconfig get ingress -A` (the kind kubeconfig is not in `~/.kube/config`) |
| 41 | Troubleshooting: "two alternative setups" | [If the kubara steps fail: two alternative setups](#if-the-kubara-steps-fail-two-alternative-setups) |

## Files

| Path | What |
|---|---|
| `kind-config.yaml` | Multi-node kind cluster ("Declaring your cluster in YAML") |
| `hw-gitops-folks-pod.yaml` | Single Pod ("Kubernetes manifest") |
| `hello-world-deployment.yaml` | Deployment and NodePort Service ("Our first deployment") |
| `Docker_Hello_World/` | Flask app (version 1.0, `/datetime` commented), `dockerfile`, `requirements.txt`, `first-cd-pipeline-deployment.yaml` (placeholder image) |
| `00-lab/` | `versions.env` (all versions, names and ports), `lib.sh` (helpers), `up.sh`, `down.sh` |
| `10-*`, `20-*`, `30-*/run.sh` | One script per example |
| `30-kubara-bootstrap/from-source.sh` | Alternative setup B: kubara from source, catalogs on disk |
| `doctor.sh`, `status.sh`, `run-all.sh` | Preflight, progress, run everything |
| `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `llms.txt` | Entry points for coding agents |
| `.work/` | Local state: kubeconfigs, platform repository, passwords, kubara source build, catalogs. Git-ignored |

## Cleanup

```bash
00-lab/down.sh               # clusters ch02-*, containers ch02-*, the images, port-forwards, .work/
00-lab/down.sh --keep-work   # the same, but keep .work/
```
