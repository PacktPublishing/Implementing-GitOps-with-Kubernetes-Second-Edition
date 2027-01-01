# Agent guide: chapter 14 examples (GitOps for AI workloads)

You are a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini CLI, ...) asked to run or change
the examples of chapter 14. This file is your entry point. Humans: see [README.md](README.md).

## What this is

Eight runnable examples (`00`–`07`) that build a local AI platform on kind with kubara v0.19, Argo CD,
Kueue, Ollama, agentgateway, Kyverno, Agent Substrate, kagent 1.0, and kro. Every change goes through
Git: scripts edit `.work/platform`, run `kubara generate`, commit, and push to a local Gitea; Argo CD applies it.

## Before you start

1. Run `./doctor.sh` (add `--json` for machine-readable output). Fix every `FAIL` before you continue.
2. These steps need a human. Ask for them, don't try to work around them:
   - `sudo cloud-provider-kind` in a separate terminal. kubara waits for a LoadBalancer IP. You can't
     provide sudo, and you must not run it in the background yourself.
   - Optional: an API key for an external model provider (`LLM_API_KEY`) for
     `04-model-gateway-data-classes/optional-external-provider.sh <openai|anthropic|gemini|openrouter|openai-compatible> <model>`.
3. Other kind clusters on the machine belong to the user. Don't stop, delete, or modify them.

## Run order

```bash
./run-all.sh              # everything, about 2 hours. Or by example:
./run-all.sh 00           # 00-local-hub/setup.sh
./run-all.sh 01-03        # a range; 02,04-06 combines a list and a range
./run-all.sh --list 03    # print the commands instead of running them
```

`./run-all.sh --list` prints every command. Step by step, that is:

```bash
00-local-hub/setup.sh
01-engine-contract/{1,2,3,4}-*.sh
02-gpu-sharing-and-quotas/{1,2,3}-*.sh
03-inference-as-a-service/1-deploy-model-endpoints.sh
03-inference-as-a-service/2-new-model-in-dev.sh
03-inference-as-a-service/3-promote.sh dev staging
03-inference-as-a-service/3-promote.sh staging prod
03-inference-as-a-service/4-tag-drift-and-revert.sh
04-model-gateway-data-classes/{1,2,3}-*.sh
05-agent-runtime-kagent/{1,2,3,4}-*.sh
06-software-factory/{1,2}-*.sh
07-end-to-end-two-data-classes/run.sh
```

- Working directory: `run-all.sh`, `status.sh`, `doctor.sh` and the paths they print are relative to `chapter14/`.
  Each example's README shows its commands relative to its own folder (`cd chapter14/03-inference-as-a-service`).
  Every script resolves its own paths, so any working directory works; prefer calling scripts by their path from `chapter14/`.
- Each example needs the ones before it. `./status.sh` (or `./status.sh --json`) shows what is already
  applied and the next command, so you can resume after an interruption. All step scripts are idempotent.
- Scripts are non-interactive and exit non-zero on failure. Run long steps in the background and poll.
  Many steps take 5–20 minutes, and `05/4` and `07` (CPU inference) take about 10 minutes each.
- Some scripts take arguments: `03/3-promote.sh <from> <to>`, `03/2-new-model-in-dev.sh [model] [digest]`,
  `04/ask.sh <team> [listener] ["message"]`, `05/ask-agent.sh <team> <agent> ["message"]`,
  `06/factory.sh <team> <name> <data-class> <model-tier> "<prompt>"`.
- `export KUBECONFIG=$PWD/.work/platform/.local/kind.kubeconfig` before you run `kubectl` yourself.
  The scripts never change your default kubeconfig or its current context.

## Dry run: manifests without a cluster

```bash
./run-all.sh --dry-run              # all examples 00-07
./run-all.sh --dry-run 00,01        # a list; 00-05 is a range; 02,04-06 combines both
<step>.sh --dry-run                 # every step script; CH14_DRY_RUN=1 does the same
```

- Uses `.work/dry-run/platform` (never `.work/platform`), commits locally, never pushes, never calls the cluster.
  `kubectl` is a silent no-op inside the scripts. It needs no human steps and no sudo.
- Output: `.work/manifests/<example>/<step>/<nn>-<commit>/` with `README.txt`, `commit.diff`, `apps/*.yaml`, `crds/*.yaml`.
  A file `apps/<app>.yaml.error.txt` means the chart didn't render; Argo CD would show a `ComparisonError`.
- `run-all.sh --dry-run <sel>` recreates the dry-run repository and replays 00 up to the last selected example,
  writing manifests only for the selected ones (`CH14_NO_EXPORT=1` for the others).
- Use it to check a change to an example source before a real run: change `0*/`, run the dry run, read the manifests.

## Rules

- **Change the platform only through Git.** Edit files in `.work/platform` (or the example folders),
  then use `commit_and_push` from `lib.sh`. Don't `kubectl apply` platform or team state. Reading with `kubectl` is fine.
- Example sources live in `0*/`. The scripts copy them into `.work/platform`. To fix an example, change the
  source in `0*/` and re-run its step, so the fix survives a fresh run.
- Never commit secrets. Keys go to OpenBao (see `optional-external-provider.sh`). Git holds references only.
- Keep scripts compatible with macOS Bash 3.2: no `mapfile`, no `${var,,}`, no `=~` with empty alternatives.
- Use `yq` (mikefarah v4) for YAML edits, as `lib.sh` does.
- `00-local-hub/teardown.sh` removes only `ch14-hub`, its Gitea, and `.work/`. Ask before you run it.

## Endpoints and credentials (lab only)

| What | From the laptop | From inside the cluster | Login |
|---|---|---|---|
| Gitea (platform repository) | http://localhost:3000/kubara/platform | http://ch14-gitea:3000/kubara/platform.git | `kubara` / `kubara-local-123` |
| Argo CD | `https://<dnsName>/argocd` (`dnsName` in `.work/platform/config.yaml`); fallback `kubectl port-forward svc/argocd-server -n argocd 8080:443` | | `wizard`; `kubara bootstrap` prints the password |
| kagent UI (after 05) | `https://kagent.<dnsName>`; fallback `kubectl port-forward -n kagent svc/kagent-ui 8082:8080` | | none (no login: lab only) |
| Model gateway (after 04) | | `http://model-gateway.agentgateway.svc:8081` / `:8082` / `:8083` (confidential / internal / public) | none; the data class decides |
| Kubeconfig | `.work/platform/.local/kind.kubeconfig` | | |

The certificate on `*.traefik.me` is self-signed: the browser warns once. Fixed passwords and an open kagent UI
are fine on a laptop. None of this belongs outside one.

## Where things are

| Path | What |
|---|---|
| `lib.sh` | Shared helpers: `add_catalog`, `set_service`, `copy_into_repo`, `commit_and_push`, `revert_and_push`, `wait_app`, `wait_synced`, `terminate_op`; dry run: `dry_run`, `runtime_only`, `export_manifests` |
| `.work/dry-run/platform/`, `.work/manifests/` | Repository and rendered manifests of a dry run |
| `0*/catalog/` | kubara catalogs (ServiceDefinitions, umbrella charts, value templates) |
| `0*/teams/` | Team folders. `team.yaml` is a ConfigMap with `team` and `dataClass` |
| `.work/platform/` | The generated platform repository (Git remote: Gitea at `http://localhost:3000`, user `kubara` / `kubara-local-123`). It has its own `AGENTS.md`, created by `kubara agents` |
| `0*/README.md` | What each step does, diagrams, and learnings |

## Troubleshooting (seen during testing)

| Symptom | Cause and fix |
|---|---|
| `wait for Traefik LoadBalancer IP: context deadline exceeded` | `cloud-provider-kind` isn't running or is stale. Ask the human to restart it, then re-run `setup.sh` |
| `connection to the server 127.0.0.1:<port> was refused` after Docker restarted | kind maps the API server to a new port. Run `kind export kubeconfig --name ch14-hub --kubeconfig .work/platform/.local/kind.kubeconfig` |
| Argo CD `ComparisonError` | A chart failed to render. Read the message; `wait_app` prints it and stops |
| Sync keeps retrying after a revert | `terminate_op <app>` from `lib.sh` stops the old operation |
| Kyverno `ClusterPolicy` rejected | Kyverno 1.20 accepts only `policies.kyverno.io/v1` kinds |
| Agent actor: `no such host` | Actors need fully qualified names (`*.svc.cluster.local`) |
| A2A call to `kagent-controller:8083` times out | Intended after example 05: A2A goes through the gateway, `a2a_url <ns> <agent>` in `lib.sh` (`:9081`/`:9082`/`:9083` per data class), from a namespace of the same data class |
| AgentClaim RGD `Inactive`, "breaking changes detected" | kro refuses to remove schema fields. Add a new API version |
| `03/1-deploy-model-endpoints.sh`: `model.env: no such file or directory` | The repository's top-level `.gitignore` ignores `*.env`. `chapter14/.gitignore` un-ignores `03-inference-as-a-service/teams/*/model.env`; make sure the three files exist |
| `./status.sh` says `todo` right after a step finished | Argo CD reports `Progressing` for a few seconds after a sync. Wait a minute and run it again |

## Deeper references

- kubara docs index for LLMs: https://docs.kubara.io/v0.19.0/llms.txt
- This chapter's docs index for LLMs: [llms.txt](llms.txt)
