# Agent guide: chapter 11 examples (Observability with GitOps)

You are a coding agent (Claude Code, Codex, Cursor, Copilot, Gemini CLI, ...) asked to run, explain, or
change the examples of chapter 11. This file is your entry point. Humans: see [README.md](README.md).

## What this is

A local lab for the seven observability examples of the chapter. One kind cluster (`ch11`) runs
kube-prometheus-stack, the Blackbox Exporter, Traefik and Argo CD. A Gitea container (`ch11-gitea`) is the
Git server. Example 6 adds a second kind cluster (`ch11-spoke`) with its own Grafana. The examples are plain
Kubernetes resources: the lab commits them to Gitea and Argo CD applies them. kubara is not needed; only the
optional `kubara generate` check in example 5 uses the kubara CLI.

## Before you start

1. Run `./doctor.sh` (add `--json` for machine-readable output). Fix every `FAIL` before you continue.
2. No step needs sudo, a cloud account, or an API key. The lab needs internet for charts and images.
3. The lab uses only the kind clusters `ch11` and `ch11-spoke`, the containers `ch11-gitea` and `ch11-promtool`
   (short-lived), and host ports 18600-18606. Other kind clusters belong to someone else: don't stop, delete,
   or modify them.
4. The lab writes its own kubeconfig to `.work/kubeconfig`. Your `~/.kube/config` and its current context are
   never changed. For your own `kubectl`: `export KUBECONFIG=$PWD/.work/kubeconfig` (from `chapter11/`) and use
   `--context kind-ch11` or `--context kind-ch11-spoke`.
5. `00-lab/down.sh` deletes both lab clusters, the Gitea container and `.work/`. Ask before you run it.

## Run order

```bash
./run-all.sh              # everything, about 25 minutes (22.5 measured). Or by part:
./run-all.sh 00           # lab: 00-lab/up.sh (cluster ch11, Gitea, kube-prometheus-stack, Blackbox, Traefik, Argo CD)
./run-all.sh 1            # Probe + PrometheusRule via Argo CD (example.com needs internet; broken.example.invalid fails by design)
./run-all.sh 2            # demo shop + SLO rule; breaks the shop and waits for the fast-burn alert (about 10 min);
                          # then the error budget gate before promotion to prod (about 3 min)
./run-all.sh 3            # DORA from Argo CD: commit, broken image, git revert; Notifications post DORA records
./run-all.sh 4            # Grafana dashboard as ConfigMap, then as Kustomize generator, via Argo CD
./run-all.sh 5            # OTel Collector, Operator, Tempo from the kubara catalog; auto-instrumented app;
                          # then the collector as OpenTelemetryCollector resource (image + RBAC, collector-cr/)
./run-all.sh 6            # creates ch11-spoke; ApplicationSet delivers the dashboard to hub and spoke-1
./run-all.sh 7            # promtool check, Argo CD alert rules, ArgoAppDegraded goes pending
./run-all.sh validate     # offline checks only, no cluster (promtool check + test, kustomize, helm template, kubara generate)
./run-all.sh --list 1-3   # print the commands instead of running them
```

- Working directory: `run-all.sh`, `status.sh`, `doctor.sh` and the paths they print are relative to `chapter11/`.
  Every script resolves its own paths, so any working directory works.
- `./status.sh` (or `./status.sh --json`) shows which parts are set up and the next command, so you can resume.
- Every example needs `00`. Example 7's trigger and example 4's data are better after example 3, but nothing else
  depends on another example. Run the examples one at a time: they share one Git clone (a lock serialises the
  commits, but a Prometheus restart in example 5 resets the alert timers that example 2 waits for).
- Step scripts are idempotent, non-interactive (`DEMO_PAUSE=0`, the default; `DEMO_PAUSE=1` pauses between steps),
  and exit non-zero on failure. Run long steps (`00`, `2`, `5`) in the background and poll.
- Arguments: `example-2-demo-shop/run.sh [deploy|break|restore|gate]` (`WAIT_SLOW=1` also waits about 26 minutes
  for the slow-burn alert; `gate` runs `promotion-gate/run.sh`, `GATE_SERVICE=shop` uses the real shop SLO),
  `example-5-add-otel-to-gitops-workflow/run.sh [validate|collector-cr]`,
  `example-7-alerts/run.sh [check]` (`KEEP_BROKEN=1` keeps the broken app so the alert fires after 10 minutes).

## Rules

- **Change desired state through Git.** `publish <example folder>` in `00-lab/lib.sh` copies an example folder
  into the Gitea repository `ch11-gitops` (clone in `.work/ch11-gitops`), commits and pushes; `argo_application`
  points an Argo CD Application at it. Don't `kubectl apply` or `edit` objects that Argo CD manages; it reverts
  you. Reading with `kubectl` is fine.
- Documented exceptions, as in the chapter: the demo shop is installed with Helm and scaled to zero by hand on
  purpose (example 2); the shop's Service and Ingress, the OTel charts and `otel-demo.yaml` (example 5) are
  applied directly, as the chapter does; the lab-only in-cluster Probe in example 1 and the simulated staging
  SLO of the promotion gate (`example-2-demo-shop/promotion-gate/local/`) are applied directly; the Argo CD
  Notifications values of example 3 are applied with `helm upgrade --reuse-values` (they are platform values).
- The book teaches approaches and is not updated; this folder is. The book must not depend on exact file names,
  versions or byte-identical listings here, so fixes and upgrades are fine. Keep the README table "Book sections
  and examples" correct when you add, rename or remove an example. Lab differences go into `local/` folders or
  are applied by the scripts at deploy time (for example the Gitea `repoURL` in example 6, the lab endpoints of
  `collector-cr/`). To fix an example permanently, change its file and re-run its `run.sh`.
- Versions are pinned in `00-lab/versions.env`. Change them there, nowhere else. Exceptions: the kubara catalog in
  example 5 pins its chart versions in its `Chart.yaml` files; image tags inside example manifests (test apps,
  `collector-cr/otel-collector.yaml`, the gate Job, the DORA webhook receiver) are pinned in those manifests.
- Keep scripts compatible with macOS Bash 3.2: no `mapfile`, no associative arrays, no `${var,,}`.
- Use `yq` (mikefarah v4) for YAML edits.
- Never commit `.work/`: it holds the generated passwords, the kubeconfig and the spoke's client certificate.
  `chapter11/.gitignore` ignores it.

## Endpoints and credentials (lab only)

| What | URL (from the laptop) | Login |
|---|---|---|
| Gitea | http://127.0.0.1:18600 (in-cluster `http://ch11-gitea:3000`) | `ch11` / `GITEA_PASS` in `.work/credentials.env` |
| Argo CD | http://127.0.0.1:18601 | `admin` / `.work/argocd-admin-password` |
| Grafana (hub) | http://127.0.0.1:18602 | `admin` / `GRAFANA_PASS` in `.work/credentials.env` |
| Prometheus (hub) | http://127.0.0.1:18603 | none |
| Demo shop through Traefik (example 2) | http://127.0.0.1:18604 | none |
| Grafana (spoke, example 6) | http://127.0.0.1:18605 | same as hub Grafana |
| Alertmanager (hub) | http://127.0.0.1:18606 | none |

The passwords are generated on the first run of any lab script. All ports are kind NodePort mappings bound to
127.0.0.1; no port-forward is needed. Use `127.0.0.1`, not `localhost` (which may resolve to IPv6 `::1`).

## Where things are

| Path | What |
|---|---|
| `00-lab/lib.sh` | Shared helpers: `publish`, `argo_application`, `wait_argo_app`, `prom_query`/`prom_value`, `alert_state`, `retry` |
| `00-lab/versions.env` | Every lab version in one place |
| `00-lab/up.sh`, `spoke-up.sh`, `down.sh` | Create the hub, create and register the spoke, delete everything of the lab |
| `00-lab/values/` | Helm values of the lab (kube-prometheus-stack, Blackbox Exporter, Traefik, Argo CD, spoke) |
| `00-lab/validate.sh` | Offline checks of all examples |
| `example-*/` | The files the book shows, plus `run.sh` (end to end with checks) and `local/` (lab-only overrides) |
| `example-2-demo-shop/tests/` | promtool unit tests for the SLO rules (run by `00-lab/validate.sh`) |
| `example-2-demo-shop/promotion-gate/` | Error budget gate: prod folder with a PreSync Job that queries Prometheus; simulated staging SLO in `local/` |
| `example-3-dora-metrics/` | Test app, DORA webhook receiver (`dora-collector/`), Argo CD Notifications values (`argocd-notifications/`) |
| `example-5-.../collector-cr/` | OpenTelemetryCollector resource with explicit contrib image, ServiceAccount and RBAC |
| `example-5-.../my-catalog/` | The kubara catalog: umbrella charts and ServiceDefinitions |
| `example-5-.../platform-components/`, `platform-configs/` | Snapshot of a kubara platform repository after `kubara generate` (reference only) |
| `.work/` | kubeconfig, credentials, Git clone, rendered charts; safe to delete when the lab is down |

## Troubleshooting (seen during testing)

| Symptom | Cause and fix |
|---|---|
| Example 1: `probe_success` is 0, `EndpointDown` pending | Expected for `https://broken.example.invalid`: the `.invalid` top-level domain never resolves (RFC 6761), so this target fails by design. If `https://example.com` is also 0, the cluster has no internet access. The in-cluster probe (`local/probe-internal.yaml`) shows the chain works either way |
| Alert state `unknown` right after a rule was loaded | Prometheus 3 reports `unknown` until the first evaluation (30 s in the lab). The scripts wait for it |
| Example 2: `slo:sli_error:ratio_rate5m` has no value | Fixed with `or vector(0)` in the numerator: a healthy shop gives 0. Still empty when there is no traffic at all (no denominator); check that Traefik metrics for `exported_service="shop-shop-80@kubernetes"` exist |
| Example 2 gate: the prod Application stays OutOfSync with "waiting for completion of hook" | Expected while the gate is closed: the PreSync Job failed and Argo CD retries every 20 s (limit 20). `kubectl -n shop-prod logs job/slo-gate` shows the burn rate |
| Example 2: the shop answers but no Traefik metrics | The load goes to `http://traefik.traefik.svc` (lab values). The Ingress in the book has a host and TLS; the lab removes both, so every host matches |
| Example 3: `argocd_app_sync_total` grows faster than the number of commits | Observed: +2 per sync with Argo CD v3.6.7 (8 after 4 syncs; one series, no duplicate scrape). The Application's `.status.history` has one entry per revision; use it to cross-check |
| Example 3: a broken revision also has a `Healthy` record, the revert a `Degraded` one | Records carry the health at the moment the sync finished, before the rollout. Judge a revision by its last record. Without `oncePer` the same record came twice |
| Example 3 re-run: negative lead time or no Degraded state | Fixed: the script writes a new `VERSION` value on every run (re-using an old pod template re-used an old ReplicaSet and no sync operation ran). Don't run other example scripts at the same time: a commit from another script makes Argo CD sync a later revision |
| Example 3: `"cluster": "<no value>"` in the records | The template uses `.app.spec.destination.name`; the lab Applications set `destination.server` |
| Example 4: Grafana logs `[SHOULD NOT HAPPEN] failed to update managedFields` | Logged by Grafana 13.4 for every v2 dashboard file (`dashboard.grafana.app/v2`), also after removing the server-managed metadata. The dashboard loads and works. Grafana without the v2 API needs the classic JSON (the one in `configmap.yaml`) |
| Example 5 `collector-cr`: you removed `spec.image` and the collector does not start | The Operator's default collector image (k8s distribution 0.161.0) has no prometheusremotewrite exporter (`docker run --rm <image> components`). Keep the contrib image |
| Example 5: the rendered collector config says `otlp_grpc/tempo`, `k8s_attributes` | The collector chart 0.176.0 renames components to the current names. The catalog values keep the names the book prints |
| Example 5: no metrics in Prometheus | The catalog uses `/prometheus/api/v1/write` (routePrefix of the book's Prometheus). The lab overrides it in `local/values-collector-local.yaml` |
| `helm upgrade` fails with `additional properties 'type' not allowed` (Traefik) | Traefik chart 43 moved `service.type` to `service.spec.type` |
| A lab script says `lock .work/.repo.lock held` | Another example script is committing. If none runs, remove the directory |
| `connection refused` on the API server after Docker restarted | `kind export kubeconfig --name ch11 --kubeconfig .work/kubeconfig` (same for `ch11-spoke`) |

## Deeper references

- This chapter's docs index for LLMs: [llms.txt](llms.txt)
- Prometheus Operator (Probe, PrometheusRule): https://prometheus-operator.dev ·
  Blackbox Exporter: https://github.com/prometheus/blackbox_exporter ·
  Google SRE Workbook, alerting on SLOs: https://sre.google/workbook/alerting-on-slos/ ·
  OpenTelemetry Operator: https://opentelemetry.io/docs/platforms/kubernetes/operator/ ·
  Argo CD metrics: https://argo-cd.readthedocs.io/en/stable/operator-manual/metrics/ ·
  kubara: https://github.com/kubara-io/kubara
