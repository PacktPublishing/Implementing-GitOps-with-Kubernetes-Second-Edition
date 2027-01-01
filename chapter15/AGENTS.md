# Agent guide: chapter 15 examples (GitOps tools compared)

You are a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini CLI, ...) asked to run, explain, or
change the examples of chapter 15. This file is your entry point. Humans: see [README.md](README.md).

## What this is

A local lab that runs Argo CD, Flux CD, and Sveltos side by side on three kind clusters (`hub`, `dev`,
`prod`), plus Kargo for fleet promotion, Argo CD managing Sveltos (the kubara pattern), and read-only MCP
servers. A Gitea container is the Git server, a `registry:3` container the OCI registry. Every desired-state
change in the demos is a Git commit (or, for Flux on prod, an OCI artifact built from one); the engines apply it.

## Before you start

1. Run `./doctor.sh` (add `--json` for machine-readable output). Fix every `FAIL` before you continue.
   `00-lab/tools.sh` downloads the engine CLIs (flux, argocd, kargo, sveltosctl, flux-operator-mcp) into
   `.bin/`; nothing is installed system-wide. `.bin/` is git-ignored. The versions are pinned in
   `00-lab/versions.env`; every download is SHA-256 verified (release checksums file, or
   `00-lab/checksums.txt` for kargo and sveltosctl). `.bin/.versions` records what is installed, and
   `tools.sh` replaces a binary whose version no longer matches the pin.
   To bump a CLI: change `versions.env`, run `00-lab/tools.sh --update-checksums`, then `00-lab/tools.sh`.
2. No step needs sudo, a cloud account, or an API key.
3. The lab uses the kind cluster names `hub`, `dev`, `prod` (and `classic` for `02-flux-bootstrap.sh`) and the
   containers `gitea` and `kind-registry`. If clusters with those names exist and `doctor.sh` says they are not
   from this lab, stop and ask. Other kind clusters belong to the user: don't stop, delete, or modify them.
4. `00-lab/down.sh` deletes all lab clusters, both containers, and `.work/`. Ask before you run it.

## Run order

```bash
./run-all.sh              # everything, about 35-45 minutes. Or by part:
./run-all.sh 00           # lab: 00-lab/tools.sh, 00-lab/up.sh
./run-all.sh 10           # Argo CD: ./01-argocd-bootstrap.sh, then 10-argocd/demo-1..5
./run-all.sh 20           # Flux: 20-flux/setup-dev.sh, setup-prod.sh, demo-1..3
./run-all.sh 30           # Sveltos: ./04-sveltos-register.sh, then 30-sveltos/demo-1..6
./run-all.sh 40           # Kargo + Argo CD (needs 10)
./run-all.sh 50           # Argo CD + Sveltos (needs 10; run after 30, it takes over Sveltos)
./run-all.sh 60           # OpenRiti on its own cluster openriti (needs only 00; about 3 GB more memory)
./run-all.sh 70           # MCP (needs 10 and 20)
./run-all.sh --list 10-30 # print the commands instead of running them
```

- Working directory: `run-all.sh`, `status.sh`, `doctor.sh` and the paths they print are relative to `chapter15/`. Each part's README
  shows its commands relative to that part's folder (`cd chapter15/10-argocd`). Every script resolves its own paths, so
  any working directory works; prefer calling scripts by their path from `chapter15/`.
- `./status.sh` (or `./status.sh --json`) shows which parts are set up and the next command, so you can resume.
- Step scripts are idempotent, non-interactive (`DEMO_PAUSE=0`, the default), and exit non-zero on failure.
  Most take 1-5 minutes; `00` and `40/setup.sh` take longer (image pulls). Run long steps in the background and poll.
- Some demos take an argument: `10-argocd/demo-3-sync-window.sh [on|off]`,
  `30-sveltos/demo-3-cluster-promotion.sh start|approve|upgrade|status`, `40-kargo/demo-1-promote.sh [6.9.4|approve|reject]`, `60-openriti/demo-3-promote.sh [promote|change|status]`.
- A promotion to prod waits for a pull request in Gitea. `demo-1-promote.sh approve` merges it, `reject` closes it.
  When a human presents the demo, let them merge or close it in the Gitea UI instead.
- After `50-argocd-plus-sveltos/setup.sh`, Sveltos belongs to Argo CD. Don't run `30-sveltos/install.sh` again.
- Contexts for your own `kubectl`: `kind-hub`, `kind-dev`, `kind-prod`, and `kind-openriti` for part 60. The kubeconfig is the default one that kind writes.

## Rules

- **Change desired state only through Git.** Use `git_change <repo> <message> <command...>` from `00-lab/lib.sh`:
  it clones the Gitea repository into `.work/<repo>`, runs the command, commits, and pushes. Don't `kubectl apply`,
  `patch`, or `edit` objects an engine manages; the engine reverts you, and the demo stops being GitOps.
  Reading with `kubectl` is fine. Documented exceptions: cluster labels in `30-sveltos/demo-1`, Sveltos objects
  applied directly in `30-sveltos` (to keep it short; `50-argocd-plus-sveltos` shows the GitOps way), and the
  deliberate manual drift in `30-sveltos/demo-2`.
- Example sources live in each folder's `repo/` (pushed to Gitea by the setup scripts) and `manifests/`. To fix an
  example permanently, change the source there and re-run its setup, so the fix survives a fresh lab.
- Versions are pinned in `00-lab/versions.env`. Change them there, nowhere else.
- Keep scripts compatible with macOS Bash 3.2: no `mapfile`, no associative arrays, no `${var,,}`.
- Use `yq` (mikefarah v4) for YAML edits (`setyaml` in `lib.sh`).
- Never commit `70-mcp/.mcp.json` or `70-mcp/kubeconfig`: they hold an Argo CD API token and cluster credentials.
  They are git-ignored and regenerated by `70-mcp/setup.sh`.
- The MCP servers in `70-mcp` are read-only on purpose. Don't switch off `--read-only` or `MCP_READ_ONLY`; the
  chapter's rule is that agents read through MCP and write through Git. The Sveltos server only has read tools;
  it is reached over HTTP and needs `70-mcp/sveltos-forward.sh` running (start it in the background).

## Endpoints and credentials (lab only)

| What | From the laptop | From inside a cluster | Login |
|---|---|---|---|
| Gitea | http://127.0.0.1:3000 | http://gitea:3000 | `gitops` / `gitops-demo-2026` |
| OCI registry (plain HTTP) | `localhost:5001` | `kind-registry:5000` | none |
| Argo CD (hub) | http://127.0.0.1:8080 | | `admin` / `chapter15`; `alice` / `alice-demo` (project team-a) |
| Kargo (hub) | http://127.0.0.1:8081 | | `admin` / `admin` |
| Sveltos dashboard (hub) | http://127.0.0.1:8082 | | token from `30-sveltos/dashboard-token.sh` |
| Flux Web UI dev / prod | http://127.0.0.1:9080 / :9081 | | none (anonymous, one UI per cluster) |
| OpenRiti portal / API, MCP | http://openchoreo.localhost:8090 / http://api.openchoreo.localhost:8090/mcp | | `admin@openchoreo.dev` / `Admin@123`; MCP client `service_mcp_client` / `service_mcp_client_secret`; needs `60-openriti/forward.sh` running |
| OpenRiti workloads | http://development-default.openchoreoapis.localhost:19080/greeter-http/greeter/greet | | none |

Use `127.0.0.1`, not `localhost`, for the UIs (OpenRiti is the exception: it routes by `*.openchoreo.localhost` host names, which resolve to 127.0.0.1): `localhost` may resolve to IPv6 `::1`, and the ports are published
on IPv4 only. The registry is the exception: Docker and Helm allow plain HTTP only for `localhost`.

## Where things are

| Path | What |
|---|---|
| `00-lab/lib.sh` | Shared helpers: `push_repo`, `clone_repo`, `git_change`, `setyaml`, `wait_for`, `internal_kubeconfig`, `say`/`info`/`pause` |
| `00-lab/versions.env` | Every version in one place |
| `01-`…`05-` (top level) | The listings the chapter prints (`chapter15/01-argocd-bootstrap.sh`, …) |
| `<part>/README.md` | What each demo shows, mapped to the chapter section, and what was observed in testing |
| `<part>/repo/` | Content of that part's Gitea repository |
| `images/` | One overview diagram per part (`NN-overview.png`); source `images/chapter15-overviews.drawio`. Update the source when a part's architecture changes |
| `screenshots/` | 62 screenshots of the UIs and demo output, indexed in `screenshots/README.md`; `shot.py` retakes them (Playwright) |
| `.work/` | Clones made by `git_change`, browser sessions; safe to delete |

## Troubleshooting (seen during testing)

| Symptom | Cause and fix |
|---|---|
| UI does not open in the browser | Use `http://127.0.0.1:<port>`, not `localhost` and not `https` |
| `connection refused` on the API server after Docker restarted | kind maps the API server to a new port: `kind export kubeconfig --name <hub\|dev\|prod>` |
| Kargo `open-pr` step: `invalid user` | The Gitea API refuses the password. `40-kargo/setup.sh` stores a Gitea API token in the Secret `kargo-demo-repo`; re-run it |
| Kargo `helm-template`: `chart requires kubeVersion` | helm-template assumes Kubernetes 1.20 unless `kubeVersion` is set in the PromotionTask `render` |
| Kargo promotion to prod stays *Running* | Intended: it waits for the pull request (*Waiting for PR Approval*). Merge or close it |
| Kargo promotion `Errored`: `could not read Username` | Kargo refuses credentials over plain HTTP. `40-kargo/setup.sh` sets `controller.allowCredentialsOverHTTP=true` for the lab Gitea; re-run it |
| Kargo: `Freight ... is not available to Stage "prod"` | Intended: prod accepts only Freight that dev has. Promote to dev first |
| Kargo Warehouse picks a much newer podinfo | The constraint is pinned to `<=6.9.3`; `demo-1-promote.sh 6.9.4` widens it on purpose |
| Flux Web UI NodePort not reachable | kind enforces NetworkPolicy; `20-flux/manifests/flux-web-access.yaml` adds the allow rule |
| Helm upgrade conflicts after a `kubectl patch` | Helm 4 uses server-side apply. Change Helm values and upgrade with `--force-conflicts`, don't patch |
| Sveltos drift demo: a `replicas`-only change is not reverted | Observed behaviour; a pod-template change is reverted. The demo uses an env change |
| Sveltos MCP `tools/call`: `valid Sveltos license is required` | Intended: the licence is per tool. A few tools are free (the ones the dashboard's Debug buttons call, e.g. `installation_status`); the other 20+ need a licence |
| OpenRiti portal or `curl` to `*.openchoreo.localhost:8090` refused | `60-openriti/forward.sh` is not running. Its demos start a temporary port-forward themselves |
| OpenRiti: a change made in the portal (Promote, Undeploy) disappears | Intended: Flux applies `openriti-platform` and reverts it. Change the files in Git (`demo-3-promote.sh`) |
| `argocd login` fails | `argocd login 127.0.0.1:8080 --plaintext --grpc-web --username admin --password chapter15` |

## Deeper references

- This chapter's docs index for LLMs: [llms.txt](llms.txt)
- Argo CD: https://argo-cd.readthedocs.io · Flux: https://fluxcd.io/flux/ and https://fluxoperator.dev/docs/ ·
  Sveltos: https://projectsveltos.github.io/sveltos/ · Kargo: https://docs.kargo.io
