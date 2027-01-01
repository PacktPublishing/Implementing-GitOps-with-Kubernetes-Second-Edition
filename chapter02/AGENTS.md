# Agent guide: chapter 2 examples (first steps: Kubernetes, Docker, kubara)

You are a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini CLI, ...) asked to run, explain, or
change the examples of chapter 2. This file is your entry point. Humans: see [README.md](README.md).

## What this is

Three groups of examples:

- `kind-config.yaml` (multi-node kind cluster) and `hw-gitops-folks-pod.yaml` (single echo-server Pod).
- `hello-world-deployment.yaml`: a Deployment and NodePort Service for `nginxdemos/hello`.
- `Docker_Hello_World/`: a Flask app (version 1.0; the `/datetime` route of 2.0 is a commented block),
  its Dockerfile, and `first-cd-pipeline-deployment.yaml` (image placeholder `yourusername/hello-world-py-app:2.0`).
- The kubara local evaluation with the upstream kubara release (tested: v0.19.0, `KUBARA_VERSION` in
  `00-lab/versions.env`; no `init --prep`, no `.env`, credentials from `GITOPS_*` env vars). kubara is
  not vendored: install it (`brew tap kubara-io/tap && brew install kubara`). The catalogs are pinned
  as OCI references in `versions.env`. `30-kubara-bootstrap/from-source.sh` is the alternative:
  build kubara from source at the pinned tag and pull the catalogs into `.work/catalogs/`.

The numbered folders (`00`–`30`) hold one script per example. They run everything on local kind clusters.
The hello-world image is always built locally from `Docker_Hello_World/` and loaded with `kind load`.
Never use personal images or accounts; manifests keep the placeholder `yourusername/...`.

## Before you start

1. Run `./doctor.sh` (add `--json` for machine-readable output). Fix every `FAIL` before you continue.
   `WARN` lines only matter for the examples they name.
2. This step needs a human. Ask for it, don't try to work around it:
   - `sudo cloud-provider-kind` in a separate terminal, for `30-kubara-bootstrap` only. kubara waits for a
     LoadBalancer IP. You can't provide sudo, and you must not run it in the background yourself.
     Check with `pgrep -x cloud-provider-kind` (not `pgrep -f`: that also matches shells that mention the name).
     Without it, `30-kubara-bootstrap/run.sh` exits with code 2; `./run.sh prepare` still works.
3. Everything this chapter creates starts with `ch02`: kind clusters `ch02-examples` and `ch02-kubara`, the
   container `ch02-gitea`, the images `ch02-hello-world-py-app:1.0` and `:2.0`. Other kind clusters and containers
   belong to the user. Don't stop, delete, or modify them.
4. The scripts never change `~/.kube/config` or the current context. Kubeconfigs live in `.work/`.
5. `00-lab/down.sh` deletes all `ch02*` clusters, containers, the images, port-forwards, and `.work/`. Ask before you run it.
6. kubara comes from upstream. If `./doctor.sh` reports kubara missing or older than `KUBARA_VERSION`, tell the
   human how to install it (the doctor prints the command), or use `30-kubara-bootstrap/from-source.sh`.

## Run order

```bash
./run-all.sh              # everything, about 1 minute for 00-20 with cached images, plus 10-20 minutes for 30. Or by part:
./run-all.sh 00           # 00-lab/up.sh: kind cluster ch02-examples, namespace gitops-kubernetes
./run-all.sh 10           # 10-hello-world/run.sh (Pod, Deployment, Service)
./run-all.sh 20           # 20-docker-hello-world/run.sh (build 1.0, uncomment /datetime in a copy, build 2.0, kind load, deploy)
./run-all.sh 30           # 30-kubara-bootstrap/run.sh (needs kubara and the human step)
./run-all.sh 00-20        # everything that needs no human
./run-all.sh --list 10-30 # print the commands instead of running them
30-kubara-bootstrap/run.sh prepare   # everything of 30 before the bootstrap; no human needed
```

- Working directory: `run-all.sh`, `status.sh`, `doctor.sh` and the paths they print are relative to `chapter02/`.
  Every script resolves its own paths, so any working directory works.
- `./status.sh` (or `./status.sh --json`) shows which examples are done and the next command. State `human`
  means the next step needs a person.
- Scripts are idempotent, non-interactive, and exit non-zero on failure. 10 and 20 take under a minute
  once images are cached; `30 prepare` takes a few seconds; the bootstrap in 30 takes 10-20 minutes.
  Run 30 in the background and poll.
- Extra arguments: `20-docker-hello-world/run.sh [docker|delete]`, `10-hello-world/run.sh [delete]`,
  `30-kubara-bootstrap/run.sh [prepare|check|ui|delete]`, `30-kubara-bootstrap/from-source.sh [delete]`.
- Overrides for 30 (environment): `KUBARA_BIN` (another kubara binary), `KUBARA_GENERAL_CATALOG`,
  `KUBARA_BOOTSTRAP_CATALOG` (OCI reference or absolute directory). `from-source.sh` prints the full command.
- Your own `kubectl`: `kubectl --kubeconfig .work/kind.kubeconfig --context kind-ch02-examples ...` for 00-20,
  `kubectl --kubeconfig .work/kubara-platform/.local/kind.kubeconfig --context kind-ch02-kubara ...` for 30.

## Rules

- The book shows the approach; this folder is the maintained state. Keep the manifests and `Docker_Hello_World/*`
  close to the book's listings (names, namespace, ports 80/8080, NodePorts 30007/30008) so readers recognise them,
  but versions and images may move on. Script-only adaptations (the image swap and the `/datetime` uncomment in 20,
  the cluster rename in 30) happen in the scripts, never in the checked-in files.
- `Docker_Hello_World/app.py` answers on `/<name>` (the book's `curl localhost:8080/[YOUR_NAME_HERE]`) and on
  `/name/<name>`. `chapter03/app.py` must stay identical (`chapter03/doctor.sh` checks it).
- Keep the commented `/datetime` block in `Docker_Hello_World/app.py` (readers uncomment it). `20-docker-hello-world/run.sh`
  finds it by its first line `# from datetime import datetime` and its last line `#     return now.strftime`.
- Don't vendor kubara or its catalogs into the repository. To move to a newer kubara, change
  `KUBARA_VERSION` and the two `*_CATALOG_REF` lines in `versions.env` (use the defaults of the new release:
  `strings $(command -v kubara) | grep -o 'oci://ghcr.io/kubara-io/catalogs/[a-z]*:[0-9.]*'`), re-run 30, update the README.
- Don't run `kubara init` directly in `chapter02/`: it writes `config.yaml`, `.gitignore`, `platform-*` there.
  Use a directory under `.work/` (30 uses `.work/kubara-platform`).
- Never commit secrets. The Gitea and Argo CD passwords live in `.work/` (git-ignored).
- In 30, change the platform through Git: edit `.work/kubara-platform`, commit, push to Gitea. Argo CD applies it.
  Don't `kubectl apply` objects Argo CD manages. Reading with `kubectl` is fine.
- Versions, names and ports are in `00-lab/versions.env`. Change them there, nowhere else.
- Host ports: only 18200-18299, bound to 127.0.0.1.
- Keep scripts compatible with macOS Bash 3.2: no `mapfile`, no associative arrays, no `${var,,}`.
  With `set -o pipefail`, don't pipe into `grep -q` or `head` from a long producer (SIGPIPE fails the pipe);
  capture the output in a variable first, as `cluster_exists` in `00-lab/lib.sh` does.
- Start port-forwards with `port_forward` from `lib.sh` and pass the `kubectl` binary, not a shell function,
  so `stop_port_forward` can kill the real process.

## Endpoints and credentials (lab only)

| What | Address | Login |
|---|---|---|
| hello-world-service (10) | http://127.0.0.1:18200 while `10-hello-world/run.sh` runs its port-forward; NodePort 30007 inside the node | none |
| first-cd-pipeline-service (20) | http://127.0.0.1:18201 (port-forward to service port 80); NodePort 30008 inside the node | none |
| Flask container (20, `docker`) | http://127.0.0.1:18202 | none |
| Gitea (30) | http://127.0.0.1:18203; from the cluster `http://ch02-gitea:3000/kubara/platform.git` | `kubara` / password in `.work/gitea-password` |
| Argo CD (30) | https://127.0.0.1:18204/argocd after `30-kubara-bootstrap/run.sh ui` (self-signed); ingress `https://<LB-IP>.traefik.me/argocd` | `wizard` / password in `.work/argocd-password` |

Use `127.0.0.1`, not `localhost`: `localhost` may resolve to IPv6 `::1`, and the ports are bound to IPv4 only.

## Where things are

| Path | What |
|---|---|
| `00-lab/versions.env` | Every version, name and port in one place |
| `00-lab/lib.sh` | Helpers: `k` (kubectl for ch02-examples), `cluster_exists`, `port_forward`/`stop_port_forward`, `node_curl`, `randpw`, `version_ge`, `kubara_version`, `say`/`ok`/`die` |
| `00-lab/up.sh`, `00-lab/down.sh` | Create the example cluster; remove everything `ch02*` |
| `10-*`, `20-*`, `30-*/run.sh` | One script per example; the header comment says what it does and needs |
| `30-kubara-bootstrap/from-source.sh` | Alternative setup B: kubara from source at the pinned tag, catalogs in `.work/catalogs/` |
| `.work/kubara-platform/` | Platform repository of 30 (pushed to Gitea); `.local/` holds kind config and kubeconfig |
| `.work/kubara-src/`, `.work/bin/kubara`, `.work/catalogs/` | Created by `from-source.sh` only |

## Troubleshooting (seen during testing)

| Symptom | Cause and fix |
|---|---|
| `kubara init --prep --local`: `in v0.18.0+, the --prep flag was removed` | The printed book shows the old flow. Run `kubara init --local`; there is no `.env` step any more |
| `kubara bootstrap`: `cluster "<name>" not found in config file` | The name must match `spec.hub.name` in `config.yaml` (`test-cluster` by default; 30 sets `ch02-kubara`) |
| `kubara init`: `pull catalog ... 401: unauthorized` or `not found` | Use the public catalogs pinned in `versions.env`, or `from-source.sh` and the local catalogs |
| `go install github.com/kubara-io/kubara@v0.19.0` fails (`verifying module ... 404`) | The Go module is in `src/` of the repository. Use `30-kubara-bootstrap/from-source.sh` (clone and `go build`) |
| 10: `the Pod is Running, but echoserver:2.5 sent no HTTP answer` | Known on arm64 nodes (Lua PANIC in the image). Only a warning; the book only creates the Pod. `agnhost:2.68.0 netexec --http-port=8080` works on arm64 |
| `curl` refused right after a rollout in 20 | The Deployment has no readiness probe; Flask needs a second to listen. `port_forward` retries |
| Port 18200 or 18201 in use after a failed run | A leftover port-forward. `kill $(cat .work/pf-<name>.pid)` or `00-lab/down.sh` |
| `wait for Traefik LoadBalancer IP: context deadline exceeded` (30) | `cloud-provider-kind` isn't running or is stale. Ask the human to restart it, then re-run `30-kubara-bootstrap/run.sh` |
| Argo CD apps `Unknown`/`ComparisonError` right after the bootstrap (30) | They read Git before the bootstrap result was pushed. The script pushes and hard-refreshes; re-run `./run.sh check` |
| `connection to the server 127.0.0.1:<port> was refused` after Docker restarted | kind maps the API server to a new port: `kind export kubeconfig --name ch02-examples --kubeconfig .work/kind.kubeconfig` |

## Test status (1 January 2027)

- 00-20 ran end to end with macOS Bash 3.2 (`./run-all.sh 00-20`, about 40 s including the cluster).
- 30 with kubara v0.19.0 (Homebrew): `./run.sh prepare` ran (Gitea, `kubara init --local` with the pinned
  catalogs, cluster rename, `kubara generate --helm`, push). `from-source.sh` built v0.19.0 from source
  and `./run.sh prepare` worked with that binary and the local catalogs. Without `cloud-provider-kind`,
  `./run.sh` and `./run-all.sh 30` exit with code 2 as designed.
- The bootstrap itself has **not** been run with v0.19.0: `cloud-provider-kind` was not started during
  testing. Not verified yet: that `KUBECONFIG` pointing to `.work/` keeps `~/.kube/config` untouched during
  `kubara bootstrap --local`, and that `ARGOCD_PASSWORD` sets the wizard password. The first full run needs
  a human; record the result here afterwards.

## Deeper references

- This chapter's docs index for LLMs: [llms.txt](llms.txt)
- kubara docs: https://docs.kubara.io · kind: https://kind.sigs.k8s.io · cloud-provider-kind: https://github.com/kubernetes-sigs/cloud-provider-kind
