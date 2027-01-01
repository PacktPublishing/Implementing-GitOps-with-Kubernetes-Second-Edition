# Chapter 11: Observability with GitOps

Here you will find the examples for the chapter.

We start with a simple example that shows how observability and GitOps work together, and build up from there.

The book uses the kubara remote setup on a productive Kubernetes cluster. None of the examples depend on kubara. They are plain Kubernetes resources and fit into any GitOps workflow. This folder adds a local lab, so you can run every example on your laptop with kind.

In kubara, the kube-prometheus-stack from the default catalog also deploys the Blackbox Exporter (catalog version <= 0.17.0). The local lab installs it as a separate Helm release with the same Service name, so the YAML below works unchanged.

> **Coding agents:** start with [AGENTS.md](AGENTS.md). Index for LLMs: [llms.txt](llms.txt).

## Book sections and examples

The book explains the approaches; this folder holds runnable versions and is kept up to date. File names, chart versions and namespaces here may change over time, so the book does not depend on them. This table maps the sections of chapter 11 to the examples.

| Book section | Example in this folder | Notes |
|---|---|---|
| Observing the GitOps engine itself | [example-7-alerts](example-7-alerts), [example-4-export-grafana-dashboard](example-4-export-grafana-dashboard) | Argo CD alert rules; the Argo CD operational dashboard |
| External observability (Blackbox Exporter) | [example-1-blackbox-exporter](example-1-blackbox-exporter) | Probe and alert rules. Uptime Kuma is only in the example 5 catalog (not run by the lab) |
| SLOs as PrometheusRule objects | [example-2-demo-shop](example-2-demo-shop) | SLO rules, promtool tests, the shop outage |
| Connecting SLOs and DORA: the error budget gate | [example-2-demo-shop/promotion-gate](example-2-demo-shop/promotion-gate) | Argo CD PreSync Job that blocks promotion to prod while staging burns its budget |
| DORA metrics from Argo CD | [example-3-dora-metrics](example-3-dora-metrics) | Argo CD signals, plus Argo CD Notifications posting DORA records to a webhook |
| Implementing OpenTelemetry in the GitOps workflow | [example-5-add-otel-to-gitops-workflow](example-5-add-otel-to-gitops-workflow) | Operator, Collector and Tempo as catalog services; the collector as custom resource with image and RBAC in `collector-cr/` |
| Grafana dashboards as code (export, commit) | [example-4-export-grafana-dashboard](example-4-export-grafana-dashboard) | ConfigMap and Kustomize generator |
| Grafana dashboards as code (deploy to many clusters) | [example-6-grafana-dashboard-hub-and-spoke-1](example-6-grafana-dashboard-hub-and-spoke-1) | ApplicationSet with a cluster generator |
| Prometheus alerts and Alertmanager routing as code | [example-7-alerts](example-7-alerts) | Argo CD rules only. Capacity, certificate and collector rules, Alertmanager routing and AlertmanagerConfig are not part of the lab |
| Fleet observability with Thanos | none | Not part of the lab (see [Conclusion](#conclusion)) |

## Run the examples locally

```bash
cd chapter11
./doctor.sh            # preflight checks; fix every FAIL
./run-all.sh           # everything, about 25 minutes (22.5 measured)
./status.sh            # what is set up, and the next command
00-lab/down.sh         # delete the lab (clusters ch11 and ch11-spoke, container ch11-gitea, .work/)
```

What the lab is:

| Part | What |
|---|---|
| kind cluster `ch11` | kube-prometheus-stack, Blackbox Exporter, Traefik, Argo CD (`00-lab/up.sh`) |
| kind cluster `ch11-spoke` | Prometheus and Grafana for example 6 (`00-lab/spoke-up.sh`, started by example 6) |
| container `ch11-gitea` | Git server. The repository `ch11-gitops` holds the example folders; Argo CD applies them |
| `.work/` | kubeconfig, generated passwords, Git clone (git-ignored). Your `~/.kube/config` is not changed |

Each example has a `run.sh` that runs it end to end and checks the result. You can also run one example at a time: `./run-all.sh 00` once, then for example `./run-all.sh 4`. `./run-all.sh validate` runs only the offline checks (promtool, kustomize, helm template, kubara generate) and needs no cluster. Versions are pinned in [00-lab/versions.env](00-lab/versions.env).

| What | URL | Login |
|---|---|---|
| Grafana (hub) | http://127.0.0.1:18602 | `admin` / `GRAFANA_PASS` in `.work/credentials.env` |
| Prometheus | http://127.0.0.1:18603 | none |
| Alertmanager | http://127.0.0.1:18606 | none |
| Argo CD | http://127.0.0.1:18601 | `admin` / `.work/argocd-admin-password` |
| Gitea | http://127.0.0.1:18600 | `ch11` / `GITEA_PASS` in `.work/credentials.env` |
| Demo shop (example 2) | http://127.0.0.1:18604 | none |
| Grafana (spoke, example 6) | http://127.0.0.1:18605 | same as hub Grafana |

Resources: the hub uses about 2.5 GiB without the demo shop and about 5 GiB with it; the spoke about 1.8 GiB. Give Docker at least 8 GiB. The lab needs internet for charts and images, and example 1 probes a public website (https://example.com).

## Example 1: External Observability

We create a Probe and a matching alert rule.

```yaml
apiVersion: monitoring.coreos.com/v1
kind: Probe
metadata:
  name: public-endpoints
  namespace: kube-prometheus-stack
  labels:
    release: kube-prometheus-stack
spec:
  jobName: blackbox-http
  interval: 60s
  module: http_2xx
  prober:
    url: kube-prometheus-stack-prometheus-blackbox-exporter.kube-prometheus-stack.svc:9115
  targets:
    staticConfig:
      static:
        - https://example.com                # answers with 200: probe_success 1
        - https://broken.example.invalid     # .invalid never resolves (RFC 6761): probe_success 0, EndpointDown fires
```

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: public-endpoints-alerts
  namespace: kube-prometheus-stack
  labels:
    release: kube-prometheus-stack
    monitoring.instance: hub-dev
spec:
  groups:
    - name: blackbox-probes
      rules:
        - alert: EndpointDown
          expr: probe_success{job="blackbox-http"} == 0
          for: 5m
          labels:
            severity: critical
          annotations:
            summary: "Endpoint {{ $labels.instance }} is down"
            description: "Blackbox probe for {{ $labels.instance }} has been failing for more than 5 minutes."
        - alert: EndpointSlow
          expr: probe_duration_seconds{job="blackbox-http"} > 2
          for: 10m
          labels:
            severity: warning
          annotations:
            summary: "Endpoint {{ $labels.instance }} is slow"
            description: "Probe duration for {{ $labels.instance }} has been above 2s for 10 minutes."
        - alert: EndpointCertExpiringSoon
          expr: probe_ssl_earliest_cert_expiry{job="blackbox-http"} - time() < 14 * 24 * 3600
          for: 1h
          labels:
            severity: warning
          annotations:
            summary: "TLS certificate of {{ $labels.instance }} expires soon"
            description: "The certificate expires in less than 14 days."
```

Commit the manifests and let GitOps deploy them.

What happens?

The Probe produces the measurements, the PrometheusRule evaluates them. The two are connected through the metrics and the label `job="blackbox-http"`.

1. `jobName` becomes the `job` label in the expression.
   `jobName: blackbox-http` from the Probe turns into the label `job="blackbox-http"` on every metric it produces. The rules filter on exactly that with `probe_success{job="blackbox-http"}`. If you rename the job, no rule finds data anymore and the alerts go silent without any error.

2. `targets` become the `instance` label.
   Every target under `static` shows up as its own `instance` label on the metrics, for example `instance="https://example.com"`. That is why `{{ $labels.instance }}` works in the annotations, and why every additional URL gets its own alerts automatically.

3. `module: http_2xx` defines what `probe_success` means.
   The module is defined in the Blackbox Exporter and decides what counts as success. For `http_2xx` that is an HTTP status code in the 2xx range. The result is `probe_success` 1 or 0, which `EndpointDown` evaluates.

4. The three rules use three metrics from the same Probe:

| Alert | Metric | Condition |
|---|---|---|
| EndpointDown | probe_success | = 0 for 5 minutes |
| EndpointSlow | probe_duration_seconds | > 2 s for 10 minutes |
| EndpointCertExpiringSoon | probe_ssl_earliest_cert_expiry | expires in < 14 days, for 1 hour |

![probe](example-1-blackbox-exporter/blackbox-exporter-probe.png)

![alert](example-1-blackbox-exporter/blackbox-exporter-alert.png)

Because you monitor a resource from the outside, we call this external observability. It is not limited to websites. You can probe a Service inside Kubernetes the same way, as if you ran curl against it from outside. This is useful when you want the status of an internal service, such as a webshop, checked through the same Service that the Ingress routes to.

### Run example 1 locally

```bash
cd chapter11/example-1-blackbox-exporter
./run.sh      # needs 00-lab/up.sh; commits probe.yaml and probe-alert.yaml, Argo CD applies them
```

What to look at:

- Prometheus **Alerts** (http://127.0.0.1:18603/alerts): the group `blackbox-probes` with the three rules.
- Prometheus query `probe_success`: two series with `job="blackbox-http"`. `instance="https://example.com"` is `1`, `instance="https://broken.example.invalid"` is `0`.
- Prometheus **Alerts**: `EndpointDown` is *pending* for `https://broken.example.invalid` and fires after 5 minutes. The second target is broken on purpose: the `.invalid` top-level domain is reserved and never resolves (RFC 6761). So you see one healthy target and one alert in the same run.

Observed in testing (1 Jan 2027): Argo CD synced the Probe and the rule, and Prometheus loaded the group. `probe_success{instance="https://example.com"}` was `1` (42 ms, certificate valid for 52 more days). `probe_success{instance="https://broken.example.invalid"}` was `0`. `EndpointDown` went to *pending* for the broken target only and fired 5 minutes later. It showed up as active in Alertmanager (http://127.0.0.1:18606). That is exactly what the rule is for. Note that the Prometheus target page shows both targets as *UP*: the scrape of the Blackbox Exporter worked. Whether the website answered is in `probe_success`, not in the target state. Without internet, `https://example.com` also shows `0`.

To show the chain works without internet, `run.sh` also applies a lab-only Probe against a Service inside the cluster (Grafana's health endpoint, [local/probe-internal.yaml](example-1-blackbox-exporter/local/probe-internal.yaml)). Observed: `probe_success{job="blackbox-http-internal"} = 1`.

| File | Purpose |
|---|---|
| [probe.yaml](example-1-blackbox-exporter/probe.yaml) | the Probe from the book |
| [probe-alert.yaml](example-1-blackbox-exporter/probe-alert.yaml) | the PrometheusRule from the book |
| [local/probe-internal.yaml](example-1-blackbox-exporter/local/probe-internal.yaml) | lab only: the same Probe against an in-cluster Service |
| [run.sh](example-1-blackbox-exporter/run.sh) | commit, deploy through Argo CD, check |

## Example 2: SLOs as PrometheusRule

The second example combines SLOs with GitOps, based on the OpenTelemetry demo shop.

After the first example you know how to extend the observability stack to watch external systems. Watching alone does not help, though. You need a target that says what good looks like, and an alert that fires when you move away from it too fast. That is what an SLO does.

Basic terms:

- SLI (indicator): the share of failed requests, that is 5xx divided by all requests.
- SLO (objective): 99.5 percent success.
- Error budget: 100 percent minus 99.5 percent = 0.5 percent. That is how many failures you can afford in 30 days.
- Burn rate: how fast you spend the budget. Burn rate 1 means the budget lasts exactly 30 days. Burn rate 10 means it is gone after 3 days.

```
           rate of 5xx requests at the Traefik service
SLI = ───────────────────────────────────────────────
           rate of all requests at the Traefik service
```

The PrometheusRule below implements an availability SLO for the shop: 99.5 percent of requests should be answered without a 5xx error, measured over 30 days. It does not alert on single errors. An alert fires only when the error budget is spent too fast. This is the multi-window, multi-burn-rate method from the Google SRE Workbook.

| Recording rule | Window | Purpose |
|---|---|---|
| slo:sli_error:ratio_rate5m | 5 min | reacts fast, but is noisy |
| slo:sli_error:ratio_rate1h | 1 h | middle ground |
| slo:sli_error:ratio_rate6h | 6 h | slow, but stable |

The data comes from Traefik. `service="shop-shop-80@kubernetes"` is Traefik's name for the Kubernetes Service `shop` in namespace `shop` on port 80. The measurement happens at the ingress, which is what the user experiences.

The basic idea: 0.5 percent errors over 30 days are allowed, that is the error budget. The burn rate tells you by which factor you are currently spending faster than allowed. Everything else is simple arithmetic, starting from the 99.5 percent SLO.

Error budget:

- 100 percent minus 99.5 percent = 0.5 percent = 0.005

Thresholds in the alerts:

- Fast: 14.4 x 0.005 = 0.072 = 7.2 percent
- Slow: 6 x 0.005 = 0.03 = 3 percent

Budget gone in:

- At burn rate 1 the budget lasts exactly 30 days, so:
- Fast: 30 days / 14.4 = about 2.1 days
- Slow: 30 days / 6 = 5 days

Your current burn rates (value / 0.005):

- Fast: 1 / 0.005 = 200
- Slow: 0.1416 / 0.005 = about 28

Where 14.4 and 6 come from (Google SRE Workbook): the factors are chosen so that an alert fires once a defined share of the monthly budget has been burned. 30 days have 720 hours.

Enough theory. Now the implementation.

Define the PrometheusRule and deploy it with GitOps.

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: shop-availability-slo
  namespace: shop
  labels:
    release: kube-prometheus-stack
    monitoring.instance: hub-dev
spec:
  groups:
    - name: shop-slo-recording
      interval: 30s
      rules:
        - record: slo:sli_error:ratio_rate5m
          labels:
            service: shop
          expr: |
            (sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes", code=~"5.."}[5m])) or vector(0))
            /
            sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes"}[5m]))
        - record: slo:sli_error:ratio_rate1h
          labels:
            service: shop
          expr: |
            (sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes", code=~"5.."}[1h])) or vector(0))
            /
            sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes"}[1h]))
        - record: slo:sli_error:ratio_rate6h
          labels:
            service: shop
          expr: |
            (sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes", code=~"5.."}[6h])) or vector(0))
            /
            sum(rate(traefik_service_requests_total{exported_service="shop-shop-80@kubernetes"}[6h]))
        - record: slo:objective:ratio
          labels:
            service: shop
          expr: vector(0.995)
        - record: slo:error_budget:ratio
          labels:
            service: shop
          expr: 1 - 0.995
    - name: shop-slo-alerts
      rules:
        - alert: ShopErrorBudgetBurnFast
          expr: |
            slo:sli_error:ratio_rate5m{service="shop"} > (14.4 * 0.005)
            and
            slo:sli_error:ratio_rate1h{service="shop"} > (14.4 * 0.005)
          for: 2m
          labels:
            severity: critical
            service: shop
          annotations:
            summary: "Shop is burning its 30 day error budget at 14x speed"
            runbook: https://git.example.com/runbooks/shop-slo
        - alert: ShopErrorBudgetBurnSlow
          expr: |
            slo:sli_error:ratio_rate1h{service="shop"} > (6 * 0.005)
            and
            slo:sli_error:ratio_rate6h{service="shop"} > (6 * 0.005)
          for: 15m
          labels:
            severity: warning
            service: shop
          annotations:
            summary: "Shop is burning its 30 day error budget at 6x speed"
```

Two details that differ from a first draft of such a rule:

- `exported_service`, not `service`: kube-prometheus-stack scrapes Traefik through a ServiceMonitor, which sets its own `service` label (the Traefik metrics Service). Traefik's label is therefore renamed to `exported_service`. With `honorLabels: true` on the ServiceMonitor it would stay `service`.
- `or vector(0)` in the numerator: without any 5xx response there is no 5xx series, and the division would return nothing instead of 0. With it, a healthy shop has an error ratio of 0. With no traffic at all, the denominator is empty and the ratio stays empty (no data, no SLI). [tests/slo-rules.test.yaml](example-2-demo-shop/tests/slo-rules.test.yaml) checks these cases and both alerts with `promtool test rules`.

Next, deploy the shop application. Create Helm values like these:

```yaml
prometheus:
  enabled: false
grafana:
  enabled: false
jaeger:
  enabled: false
opensearch:
  enabled: false

components:
  load-generator:
    envOverrides:
      - name: LOCUST_HOST
        value: "https://shop.hub-dev.example.com"
      - name: LOCUST_USERS
        value: "10"
```

The shop is deployed with Helm directly, not through GitOps, because we will scale it to zero on purpose and do not want the GitOps engine to repair the drift.

```bash
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts

helm repo update

helm install otel-demo open-telemetry/opentelemetry-demo \
  --namespace shop --create-namespace \
  --values otel-demo-shop-helm-values.yaml
```

Now expose the shop through an Ingress, so the outage is realistic from the user's point of view.

```yaml
apiVersion: v1
kind: Service
metadata:
  name: shop
  namespace: shop
spec:
  selector:
    opentelemetry.io/name: frontend-proxy
  ports:
    - name: http
      port: 80
      targetPort: 8080
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: shop
  namespace: shop
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  ingressClassName: traefik
  tls:
    - hosts:
        - shop.hub-dev.example.com
      secretName: shop-tls
  rules:
    - host: shop.hub-dev.example.com
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: shop
                port:
                  number: 80
```

Apply it:

```bash
kubectl apply -f otel-demo-shop-service.yaml
```

Now scale the frontend to zero.

```bash
kubectl -n shop scale deploy frontend --replicas=0
```

Wait 5 to 15 minutes.

Fast burn (threshold 7.2 percent, `for: 2m`):

- 5m window: 7.2 percent of 5 min = about 22 s
- 1h window: 7.2 percent of 60 min = about 4.3 min
- Both conditions hold after 4.3 min, plus 2 min `for`, so it fires after about 6.3 min

Slow burn (threshold 3 percent, `for: 15m`):

- 1h window: 3 percent of 60 min = about 1.8 min
- 6h window: 3 percent of 360 min = about 10.8 min
- Both conditions hold after 10.8 min, plus 15 min `for`, so it fires after about 25.8 min

In the Prometheus UI you can see both alerts firing.

![Alerts](example-2-demo-shop/burn-alerts.png)

This setup lets you use GitOps to deliver platform components together with their SLOs and SLIs, so you can watch them the same way on every cluster. Components that are critical get monitored everywhere.

At the same time you can offer this as a self-service. Users of your platform roll out the same kind of rules for their own web applications, so they can meet their SLAs based on SLOs and SLIs.

Because everything is a file in Git, a burn rate that was set too low, or an extra rule that is needed, is one edit away and reaches every affected cluster or namespace with the next sync.

### Run example 2 locally

```bash
cd chapter11/example-2-demo-shop
./run.sh            # deploy rule (Argo CD) and shop (Helm), scale the frontend to 0, wait for the fast-burn alert, repair
./run.sh deploy     # only deploy
./run.sh break      # only the outage; WAIT_SLOW=1 also waits for the slow-burn alert
./run.sh restore    # scale the frontend back to 1
./run.sh gate       # the error budget gate before promotion to prod (see below; no shop needed)
```

Differences to the book, all in the lab only:

- [local/values-local.yaml](example-2-demo-shop/local/values-local.yaml) is applied after the book's values. Locust sends its load to Traefik inside the cluster (`http://traefik.traefik.svc`) instead of the public shop URL, with 5 HTTP users and no headless browser users. Components the SLO does not need are switched off (accounting, fraud-detection, agent, chatbot, mcp, telemetry-docs). The shop then uses about 2.5 GiB instead of more than 5 GiB.
- The Ingress from `otel-demo-shop-service.yaml` is applied without TLS, without the cert-manager annotation and without the host, so every host matches on kind. `run.sh` removes these three fields with `yq` at deploy time; the file stays as printed.
- Traefik is installed by `00-lab/up.sh` with its ServiceMonitor, so `traefik_service_requests_total{exported_service="shop-shop-80@kubernetes"}` exists.

What to look at:

- Prometheus **Alerts** (http://127.0.0.1:18603/alerts): `ShopErrorBudgetBurnFast` and `ShopErrorBudgetBurnSlow`.
- Prometheus queries `slo:sli_error:ratio_rate5m`, `slo:sli_error:ratio_rate1h`, `slo:sli_error:ratio_rate6h`.
- The shop itself at http://127.0.0.1:18604 (it returns 503 while the frontend is scaled to 0).

Observed in testing (otel-demo chart 0.43.1, demo 3.2.0), with the current rule: the healthy shop has an error ratio of `0` (before `or vector(0)` was added it had no value). After `kubectl -n shop scale deploy frontend --replicas=0`, on a shop that had run for about 10 minutes:

```text
  0s  ratio5m=0        ratio1h=0        fast=inactive slow=inactive
 90s  ratio5m=0.2832   ratio1h=0.2832   fast=inactive slow=inactive
120s  ratio5m=0.3321   ratio1h=0.3321   fast=pending  slow=pending
210s  ratio5m=0.5749   ratio1h=0.4886   fast=pending  slow=pending
OK ShopErrorBudgetBurnFast is firing after 240s (ShopErrorBudgetBurnSlow: pending)
```

An earlier run (before the `or vector(0)` change, shop running for about 25 minutes):

```text
  0s  ratio5m=         ratio1h=         fast=inactive slow=inactive
 60s  ratio5m=0.0720   ratio1h=0.0528   fast=inactive slow=pending
 91s  ratio5m=0.1921   ratio1h=0.1284   fast=pending  slow=pending
181s  ratio5m=0.5159   ratio1h=0.2697   fast=pending  slow=pending
OK ShopErrorBudgetBurnFast is firing after 211s (ShopErrorBudgetBurnSlow: pending)
```

The fast-burn alert fired after 3.5 minutes, faster than the 6.3 minutes calculated above. The reason: the shop had only run for about 25 minutes, so the 1h and 6h windows held less history, and the ratios rose faster. On a shop that has run for hours the timing matches the calculation.

`ShopErrorBudgetBurnSlow` went *pending* one minute after the outage started and fired 15 minutes later (`for: 15m`), about 16 minutes after the outage. Both alerts reached Alertmanager (http://127.0.0.1:18606). `./run.sh restore` scales the frontend back.

| File | Purpose |
|---|---|
| [otel-demo-shop-prometheusrule.yaml](example-2-demo-shop/otel-demo-shop-prometheusrule.yaml) | the SLO rules from the book |
| [otel-demo-shop-helm-values.yaml](example-2-demo-shop/otel-demo-shop-helm-values.yaml) | Helm values from the book |
| [otel-demo-shop-service.yaml](example-2-demo-shop/otel-demo-shop-service.yaml) | Service and Ingress from the book (was `otel-demo-shop-service.yam`) |
| [tests/slo-rules.test.yaml](example-2-demo-shop/tests/slo-rules.test.yaml) | promtool unit tests for the SLO rules |
| [local/values-local.yaml](example-2-demo-shop/local/values-local.yaml) | lab only: smaller shop, load through Traefik |
| [run.sh](example-2-demo-shop/run.sh) | deploy, break, wait for the alert, repair |

### The error budget as a promotion gate

The book: *the SLO in staging should be checked before Argo CD promotes to prod.* This is one way to do it with Argo CD alone, without a pipeline. The prod folder contains a PreSync hook Job, [promotion-gate/prod/slo-gate.yaml](example-2-demo-shop/promotion-gate/prod/slo-gate.yaml). Before Argo CD applies a new prod version, the Job asks Prometheus for the burn rate of the staging SLO:

```text
max(slo:sli_error:ratio_rate1h{service="shop"}) / max(slo:error_budget:ratio{service="shop"})
```

If the burn rate is above `MAX_BURN_RATE` (default 1: the budget would be gone before the end of the SLO period), or if there is no SLI data, the Job fails. The sync fails and prod keeps the old version. The prod Application has a `retry` policy, so Argo CD tries again and promotes as soon as staging is healthy. In a fleet, point `PROMETHEUS_URL` at Thanos Query or another global view and add the staging cluster to the selector (`service="shop", cluster="staging"`). Sync windows are the other option the book mentions; they block by time, not by the SLO.

```bash
cd chapter11/example-2-demo-shop
./run.sh gate                  # simulated staging SLO: gate open, gate closed, recovery
GATE_SERVICE=shop ./run.sh gate   # use the shop SLO from above instead (after ./run.sh deploy)
```

In the lab there is one cluster. [promotion-gate/local/staging-sli.yaml](example-2-demo-shop/promotion-gate/local/staging-sli.yaml) simulates the staging SLO with the same recording rule names (service `gate-demo`), so the gate can be shown in 3 minutes without the shop. `run.sh` points the gate's selector at it in the Git clone.

Observed in testing (Argo CD v3.6.7):

```text
staging (simulated): error ratio 0.001, burn rate 0.2
OK prod runs v1; the gate let the first deployment through
gate: GATE OPEN: promoting to prod
staging (simulated): error ratio 0.05, burn rate 10
Git: pushed "prod: promote v2"
gate: staging SLO {service="gate-demo"}: burn rate over 1h = 10 (allowed: 1)
gate: GATE CLOSED: staging burns its error budget too fast
OK promotion blocked: prod still runs v1, Application is OutOfSync
staging (simulated): error ratio 0.001, burn rate 0.2
OK prod runs v2, 101s after the commit; the retry passed the gate
```

| File | Purpose |
|---|---|
| [promotion-gate/prod/storefront.yaml](example-2-demo-shop/promotion-gate/prod/storefront.yaml) | stand-in for the prod deployment; promotion = change `VERSION` in Git |
| [promotion-gate/prod/slo-gate.yaml](example-2-demo-shop/promotion-gate/prod/slo-gate.yaml) | the gate: PreSync Job that queries Prometheus |
| [promotion-gate/local/staging-sli.yaml](example-2-demo-shop/promotion-gate/local/staging-sli.yaml) | lab only: simulated staging SLO |
| [promotion-gate/run.sh](example-2-demo-shop/promotion-gate/run.sh) | open gate, closed gate, recovery |

One more thing to keep in mind: the GitOps engine itself has to be monitored too. And SLAs, SLOs, and SLIs are not the only numbers you will be asked for. When a team introduces GitOps, management often asks what a pull-based deployment approach delivers compared to classic CI/CD, and they want to see numbers.

That is where DORA metrics come in.

## Example 3: DORA metrics from Argo CD

As the book explained:

- Deployment frequency is only a good number while the error budget is intact. When the budget is spent, the team freezes features and the frequency should drop on purpose.
- A rising change failure rate on one Application usually shows up as a burn-rate alert a few minutes later. Looking at both together tells you whether the problem is the change process or the runtime.
- Time to restore is where GitOps shines. A revert in Git and an Argo CD sync is often faster than any manual fix. Measure it, so you can show the number.

A simple web app is enough to try this, but to make the numbers meaningful you would deploy several apps. The test app shows where the delivery signals come from in GitOps. Every action on the app produces one signal:

| Action | Signal | DORA metric |
|---|---|---|
| Push a commit, Argo CD syncs | `argocd_app_sync_total`, a deployment record | Deployment frequency |
| Time between commit and sync | commit date vs. `finishedAt` of the sync | Change lead time |
| Commit a broken image, app goes Degraded | a Degraded record for the same revision | Change fail rate |
| git revert, app is Healthy again | Degraded record to the next Healthy deployment record | Failed deployment recovery time |

The fifth metric of the book, deployment rework rate, needs incident or ticket data and is not part of the lab. Argo CD signals are proxies: precise DORA numbers need the production deployment records joined with Git and incident data.

The glue the book describes is Argo CD Notifications. [argocd-notifications/values.yaml](example-3-dora-metrics/argocd-notifications/values.yaml) adds the chapter's `app-deployed` template and `on-deployed` trigger, a webhook service `dora-collector`, and an `on-health-degraded` trigger for failed deployments. [dora-collector/](example-3-dora-metrics/dora-collector/dora-collector.yaml) is a minimal webhook receiver: it prints each record as one JSON line to stdout (in kubara, Alloy ships that to Loki) and lists the records on `GET /`.

What this adds to observability with GitOps:

1. Delivery and operations data come from the same source. In GitOps every change goes through Git and Argo CD. You see every deployment with no gaps, and nobody has to instrument a CI pipeline or keep a manual log. A `kubectl apply` that bypasses Git shows up as drift.
2. Deployments can be linked to the state of the service. Your SLO tells you the shop is burning, the Argo CD data tells you which deployment ran shortly before. Put the sync events as annotations on the SLO dashboard and you see the cause right next to the symptom.
3. Restore becomes measurable and repeatable through Git. In GitOps, restoring usually means `git revert`. Recovery time then measures how fast a team notices a problem and gets the revert through.
4. Gut feeling turns into numbers. Teams can base retrospectives and improvements on numbers instead of impressions.

### Run example 3 locally

```bash
cd chapter11/example-3-dora-metrics
./run.sh
```

The script deploys the test app and the receiver through Argo CD, applies the Notifications values to the lab's Argo CD (`helm upgrade --reuse-values`), subscribes the Application to both triggers, and then commits a change, a broken image and a `git revert`.

What to look at: the history of `ch11-dora-demo` in Argo CD (http://127.0.0.1:18601), in Prometheus `argocd_app_sync_total{name="ch11-dora-demo"}` and `argocd_app_info{name="ch11-dora-demo"}`, and the receiver's log: `kubectl -n dora-collector logs deploy/dora-collector`.

Observed in testing (Argo CD v3.6.7, third run on the same cluster, so the counters include earlier runs):

```text
OK lead time for changes: 67s from commit to finished sync
OK record from Argo CD Notifications: {"app":"ch11-dora-demo","revision":"feb71c7...","finishedAt":"2027-01-01T00:18:45Z","health":"Healthy","cluster":"<no value>"}
OK health after the sync: Degraded (this deployment counts as a failed change)
OK record: health Degraded for revision cf314bb
OK time to restore: 31s from Degraded to Healthy (measured by the script)
OK time to restore from the records: 30s (Degraded record -> next Healthy deployment record)
argocd_app_sync_total (sum) = 22; Application history entries = 10
deployment frequency (the chapter's query, 7d): 10.80

00:19:42Z  ch11-dora-demo  cf314bb  Healthy    <- broken image, sync finished before the rollout failed
00:20:13Z  ch11-dora-demo  cf314bb  Degraded
00:20:43Z  ch11-dora-demo  45dc496  Degraded   <- the revert, health not yet re-evaluated
00:20:43Z  ch11-dora-demo  45dc496  Healthy
```

Other runs measured 18 to 37 s lead time and 30 to 80 s recovery time; both depend mostly on when Argo CD polls Git (the lab polls every 30 s, `timeout.reconciliation: 30s`; a webhook removes the delay).

Things to know before you build dashboards on these signals:

- `argocd_app_sync_total` rose by 2 per sync (8 after 4 syncs, one series, no duplicate scrape), so the book's `increase(argocd_app_sync_total{phase="Succeeded"}[7d])` counts twice as many deployments as the Application history (`.status.history`) shows. Cross-check with the history, or count records.
- Records reflect the health at the moment the sync finished. `on-deployed` also fired for the broken revision (health was still Healthy before the rollout turned Degraded), and the revert got a Degraded record before its Healthy one. Judge a revision by its last record: a failed change is a revision whose last record is Degraded; recovery ends with the first Healthy record after it.
- Without `oncePer` the receiver got the same record twice; the values add `oncePer: app.status.sync.revision`.
- The template sends `.app.spec.destination.name`. The lab Applications use `destination.server`, so the field shows `<no value>`.

| File | Purpose |
|---|---|
| [app/deployment.yaml](example-3-dora-metrics/app/deployment.yaml) | test app; `progressDeadlineSeconds: 30` makes a broken image turn Degraded quickly |
| [argocd-notifications/values.yaml](example-3-dora-metrics/argocd-notifications/values.yaml) | Argo CD Notifications: webhook, templates, triggers (argo-cd chart values) |
| [dora-collector/dora-collector.yaml](example-3-dora-metrics/dora-collector/dora-collector.yaml) | webhook receiver for the DORA records |
| [run.sh](example-3-dora-metrics/run.sh) | commit, broken image, git revert; prints the signals and the records |

Observability with GitOps has several layers you should take care of. One of them is the evidence for GitOps itself.

## Example 4: Create a Grafana dashboard and deploy it over GitOps

You can create dashboards in the Grafana UI, but they disappear after a restart, or when the platform team rolls out a new Grafana version, because dashboards are injected through a sidecar.

Instead, create a dashboard or import one from the Grafana site, such as the Argo CD dashboard. Export it as JSON and put it in a ConfigMap. That lets you deploy it with GitOps to one or many clusters, for example to every cluster that runs a local observability setup.

The ConfigMap can be deployed with GitOps directly:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-operational-dashboard
  namespace: kube-prometheus-stack
  labels:
    grafana_dashboard: "1"
  annotations:
    grafana_folder: "Argo CD"
data:
  argocd-operational-overview.json: |
    {
      "__inputs": [],
      "__requires": [],
      "annotations": {
        "list": []
        ....
```

Or you create a `kustomization.yaml` and let Kustomize build the ConfigMap from the JSON file:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: kube-prometheus-stack

generatorOptions:
  disableNameSuffixHash: true
  labels:
    grafana_dashboard: "1"
  annotations:
    grafana_folder: "Argo CD"

configMapGenerator:
  - name: argocd-operational-dashboard
    files:
      - argocd-operational.json
```

Then deploy it with Argo CD or any other GitOps engine that supports Kustomize, such as Flux CD or the Sveltos addon controller.

When to use which?

| | ConfigMap directly | Kustomize generator |
|---|---|---|
| Good for | a quick test, one small dashboard | anything permanent, several dashboards |
| Where the JSON lives | embedded in YAML | as a real .json file |
| Updating | copy JSON into YAML, watch the indentation | overwrite the exported file |
| Git diffs | hard to read | clean, directly in the JSON |
| Validation | none | JSON errors show up at build time |

This is a rule of thumb. Use what works for you.

### Run example 4 locally

```bash
cd chapter11/example-4-export-grafana-dashboard
./run.sh      # variant A (configmap.yaml), then variant B (dashboards/, Kustomize), both through Argo CD
```

Both variants create the ConfigMap `argocd-operational-dashboard`, so the script points the same Argo CD Application first at `configmap.yaml` and then at `dashboards/`. The Grafana sidecar in the lab watches all namespaces for the label `grafana_dashboard: "1"` and uses the annotation `grafana_folder` as folder name.

What to look at: Grafana (http://127.0.0.1:18602) → Dashboards → folder **Argo CD** → *ArgoCD / Operational / Overview*. It shows data, because the lab scrapes Argo CD's metrics.

Observed in testing (kube-prometheus-stack 97.3.1, Grafana 13.4.1): both variants were loaded into the folder *Argo CD*; the script checks which file Grafana loaded (`argocd-operational-overview.json` for A, `argocd-operational.json` for B).

About the two formats: [dashboards/argocd-operational.json](example-4-export-grafana-dashboard/dashboards/argocd-operational.json) is what a recent Grafana exports, a resource with `apiVersion: dashboard.grafana.app/v2`. It is cleaned as the book describes: only `apiVersion`, `kind`, `metadata.name` and `spec` are kept (no `uid`, `resourceVersion`, `generation`, `creationTimestamp`, labels or `grafana.app/*` annotations). `metadata.name` is the stable dashboard UID used in the URL. `configmap.yaml` holds the classic JSON model of the same dashboard, which every Grafana version reads. The panels use a data source variable, not a hard-coded data source UID, so no `__inputs` substitution is needed when the sidecar provisions the file.

Tested with Grafana 13.4.1: the sidecar loads the v2 file, `/apis/dashboard.grafana.app/v2/.../dashboards/argo-cd-operational-overview-kask` returns it with 44 elements, and a panel query (`argocd_app_reconcile_bucket`) returns data through the default Prometheus data source. Grafana logs one `[SHOULD NOT HAPPEN] failed to update managedFields` message per load of the v2 file, with or without the server-managed metadata; the dashboard works. Grafana versions that do not know `dashboard.grafana.app/v2` need the classic JSON (use variant A's JSON as the `.json` file).

| File | Purpose |
|---|---|
| [configmap.yaml](example-4-export-grafana-dashboard/configmap.yaml) | variant A: dashboard JSON embedded in the ConfigMap |
| [dashboards/kustomization.yaml](example-4-export-grafana-dashboard/dashboards/kustomization.yaml) | variant B: configMapGenerator |
| [dashboards/argocd-operational.json](example-4-export-grafana-dashboard/dashboards/argocd-operational.json) | the exported dashboard (v2 resource, server-managed metadata removed) |
| [run.sh](example-4-export-grafana-dashboard/run.sh) | deploy A, check, switch to B, check |

As mentioned in the book, the examples run on the kubara framework. For the first four examples you do not need the framework at all. They are simple and fit into any GitOps workflow.

In the next steps we extend the catalog that kubara delivers, but you can recreate everything with ApplicationSets or plain Applications. kubara is not required. It only keeps the setups consistent.

## Example 5: Add Tempo and OTel for more insights

_**Note:** We are not experts in OTel and observability, so do not take this example as education on OTel itself. It shows how to integrate OTel into your workflow to get more insights and to offer self-service auto-instrumentation to your developers._

You can find the extended catalog in the [example 5 folder](example-5-add-otel-to-gitops-workflow). It shows how the components are added to work with kubara. You do not need it, you can integrate the components into your own workflow just as well.

The key points are to add and deploy:

- `opentelemetry-collector` - umbrella Helm chart
- `opentelemetry-operator` - umbrella Helm chart
- `tempo` - umbrella Helm chart
- Grafana configuration, so you can use Tempo as a data source - config change
- Example application `otel-demo`, auto-instrumented so you can see the traces - new Deployment

```text
app (auto-instrumented by the Operator)
  -> OTLP -> OpenTelemetry Collector
                |-> traces  -> Tempo -> Grafana (Explore)
                '-> metrics -> Prometheus (remote write)
```

### 1. Umbrella charts and service definitions

Each component is an umbrella chart in `my-catalog/platform-components/helm/<name>/` with a matching
`ServiceDefinition` in `my-catalog/services/<name>.yaml`.

```yaml
# my-catalog/platform-components/helm/tempo/Chart.yaml
apiVersion: v2
name: tempo
type: application
version: 1.0.0
dependencies:
  - name: tempo
    repository: https://grafana.github.io/helm-charts
    version: 1.24.4
```

```yaml
# my-catalog/services/tempo.yaml
apiVersion: kubara.io/v1alpha1
kind: ServiceDefinition
metadata:
  name: tempo
  annotations:
    kubara.io/category: observability
spec:
  chartPath: tempo
  status: enabled
  clusterTypes:
    - hub
```

The same pattern is used for the other two charts:

| Chart | Upstream repository | Version |
|---|---|---|
| `opentelemetry-collector` | `https://open-telemetry.github.io/opentelemetry-helm-charts` | 0.176.0 |
| `opentelemetry-operator` | `https://open-telemetry.github.io/opentelemetry-helm-charts` | 0.126.1 |
| `tempo` | `https://grafana.github.io/helm-charts` | 1.24.4 |

The Operator uses cert-manager for its admission webhook, which kubara already deploys.

Enable the services in `config.yaml`, then build the dependencies and generate:

```yaml
# config.yaml (excerpt)
services:
  opentelemetry-collector:
    status: enabled
  opentelemetry-operator:
    status: enabled
  tempo:
    status: enabled
```

```bash
helm dependency build my-catalog/platform-components/helm/<chart>

# or

kubara generate --helm --catalog ./my-catalog
```

### 2. Collector: receive OTLP, export to Tempo and Prometheus

```yaml
# my-catalog/platform-components/helm/opentelemetry-collector/values.yaml (excerpt)
opentelemetry-collector:
  config:
    exporters:
      otlp/tempo:
        endpoint: tempo.tempo.svc.cluster.local:4317
        tls:
          insecure: true
      prometheusremotewrite:
        endpoint: http://kube-prometheus-stack-prometheus.kube-prometheus-stack.svc:9090/prometheus/api/v1/write
    service:
      pipelines:
        traces:
          receivers: [otlp]
          processors: [memory_limiter, k8sattributes, resource/platform, batch]
          exporters: [otlp/tempo]
        metrics:
          receivers: [otlp]
          processors: [memory_limiter, k8sattributes, resource/platform, batch]
          exporters: [prometheusremotewrite]
```

The `/prometheus` path comes from the `routePrefix` of the Prometheus in this setup. Adjust it to yours.

### 3. Grafana: add Tempo as data source and enable remote write

Prometheus must accept remote write, and Grafana needs the Tempo data source. A `values-*.yaml` file in the platform config
directory is picked up by Argo CD and is not overwritten by `kubara generate`.

```yaml
# platform-configs/hub/helm/kube-prometheus-stack/values-otel.yaml
kube-prometheus-stack:
  prometheus:
    prometheusSpec:
      enableRemoteWriteReceiver: true
  grafana:
    # Lists are replaced by Helm, so loki from values.generated.yaml is repeated here
    additionalDataSources:
      - access: proxy
        isDefault: false
        name: loki
        type: loki
        url: http://loki-headless.loki.svc.cluster.local:3100
        version: 1
      - access: proxy
        isDefault: false
        name: Tempo
        uid: tempo
        type: tempo
        url: http://tempo.tempo.svc.cluster.local:3200
        version: 1
        jsonData:
          nodeGraph:
            enabled: true
```

Helm replaces lists instead of merging them, so the existing Loki data source is repeated here.

If your ServiceMonitors are selected by a label (here `monitoring.instance: hub-dev`), set it on the new
components too, for example `serviceMonitor.additionalLabels` for Tempo.

### 4. Demo app: auto-instrumentation

The app is in [otel-demo.yaml](example-5-add-otel-to-gitops-workflow/otel-demo.yaml): a small Node.js HTTP server, a load generator and an `Instrumentation` resource.

```yaml
apiVersion: opentelemetry.io/v1alpha1
kind: Instrumentation
metadata:
  name: default
  namespace: otel-demo
spec:
  exporter:
    endpoint: http://opentelemetry-collector.opentelemetry-collector.svc:4318
  env:
    - name: OTEL_EXPORTER_OTLP_PROTOCOL
      value: http/protobuf
  sampler:
    type: parentbased_traceidratio
    argument: "1.0"
```

Developers only add one annotation to their Deployment. The Operator injects the SDK at pod start, no code change needed:

```yaml
spec:
  template:
    metadata:
      annotations:
        instrumentation.opentelemetry.io/inject-nodejs: "otel-demo/default"
```

Other languages use `inject-java`, `inject-python`, `inject-dotnet` and `inject-go`.

```bash
kubectl apply -f otel-demo.yaml
```

### 5. Verify

```bash
# The Operator added the init container
kubectl -n otel-demo get pod -l app=hello -o jsonpath='{.items[0].spec.initContainers[*].name}'
# opentelemetry-auto-instrumentation-nodejs

# The Collector receives and exports without errors
kubectl -n opentelemetry-collector logs deploy/opentelemetry-collector --tail=50
```

In Grafana, open **Explore**, select **Tempo** and run:

```text
{ resource.service.name = "hello" }
```

**Notes:**

- Service names and namespaces in the endpoints depend on your Helm release and namespace names. Check them with `kubectl get svc -A`.
- The sampler `1.0` keeps every trace. Lower it for busy services.

### Run example 5 locally

```bash
cd chapter11/example-5-add-otel-to-gitops-workflow
./run.sh validate   # offline: YAML, helm dependency build + helm template, values-otel.yaml, kubara generate
./run.sh            # validate, then install on the lab cluster, deploy otel-demo.yaml, check traces and metrics
```

Without kubara, the script installs the three umbrella charts from `my-catalog` with Helm, with the release name and namespace kubara would use (the service name: `opentelemetry-collector`, `opentelemetry-operator`, `tempo`). It installs cert-manager first, and applies `values-otel.yaml` to the lab's kube-prometheus-stack with `helm upgrade --reuse-values`. The charts are built in `.work/example-5`, so no `charts/` folder or `Chart.lock` appears in the repository. If the kubara CLI is installed, `validate` also runs `kubara init --local` and `kubara generate --helm --catalog ./my-catalog` in `.work/example-5/kubara` (this pulls kubara's default catalog from ghcr.io).

Lab overrides, in [local/](example-5-add-otel-to-gitops-workflow/local): one collector replica instead of two, the remote write endpoint without the `/prometheus` route prefix (the lab Prometheus serves on `/`), and a 1 GiB Tempo volume.

What to look at: Grafana → **Explore** → data source **Tempo** → `{ resource.service.name = "hello" }`.

Observed in testing (collector chart 0.176.0, operator chart 0.126.1, tempo chart 1.24.4, cert-manager v1.22.0):

```text
OK the Operator added the init container: opentelemetry-auto-instrumentation-nodejs
   trace bea3b71f0ff787b68f9e5c7ddbf3c6b7  GET  102 ms
   trace c2e3cf18f106a34b460e8eeb490d71fc  GET  100 ms
OK traces arrive in Tempo through the Collector
   series from hello: 182, e.g. v8js_memory_heap_limit_bytes
OK metrics arrive in Prometheus
```

The script queries Tempo through Grafana's data source proxy, so it also proves the Tempo data source from `values-otel.yaml` works. The remote-written metrics carry the label `job="otel-demo/hello"` (service namespace and name). The collector logged no errors. `kubara generate --helm --catalog` (kubara v0.19.0) generated the three charts and added them to the Argo CD values; the Argo CD sync through kubara itself was not run, because that needs a kubara-bootstrapped cluster.

Notes from testing:

- The collector chart renders the current component names: `otlp/tempo` becomes `otlp_grpc/tempo` and `k8sattributes` becomes `k8s_attributes` in the generated config. The values above still work.
- The pinned charts are older than the latest releases (collector 0.185.x, operator 0.132.x on 31 Dec 2026). The Grafana `tempo` chart 1.24.4 is the last version in `grafana.github.io/helm-charts`; the chart moved to `grafana-community.github.io/helm-charts` (3.x, Tempo 3). The examples run with the pinned versions.

| File | Purpose |
|---|---|
| [my-catalog/](example-5-add-otel-to-gitops-workflow/my-catalog) | the kubara catalog: `Catalog.yaml`, `services/*.yaml`, umbrella charts in `platform-components/helm/` |
| [platform-configs/hub/helm/kube-prometheus-stack/values-otel.yaml](example-5-add-otel-to-gitops-workflow/platform-configs/hub/helm/kube-prometheus-stack/values-otel.yaml) | remote write receiver and Tempo data source |
| [otel-demo.yaml](example-5-add-otel-to-gitops-workflow/otel-demo.yaml) | Instrumentation, demo app `hello`, load generator |
| `platform-components/`, `platform-configs/` | snapshot of a kubara platform repository after `kubara generate`, for reference; repository URL and e-mail are placeholders (`<your-org>/<your-repo>`, `platform-team@example.com`) |
| [collector-cr/](example-5-add-otel-to-gitops-workflow/collector-cr) | the collector as OpenTelemetryCollector resource, with image, ServiceAccount and RBAC |
| [local/](example-5-add-otel-to-gitops-workflow/local) | lab only: Helm value overrides |
| [run.sh](example-5-add-otel-to-gitops-workflow/run.sh) | validate, install, deploy, check |

### The collector as custom resource: image and RBAC

The book also shows the collector as an `OpenTelemetryCollector` resource of the Operator, and asks you to check the image and the RBAC. [collector-cr/](example-5-add-otel-to-gitops-workflow/collector-cr) has both:

- [otel-collector.yaml](example-5-add-otel-to-gitops-workflow/collector-cr/otel-collector.yaml): the book's pipelines (metrics to Prometheus remote write, logs to Loki over OTLP, traces to Tempo, processors `memory_limiter`, `k8sattributes`, `resource` with `cluster`, `batch`) with `spec.image: otel/opentelemetry-collector-contrib` and `spec.serviceAccount`. The image matters: the Operator's default collector image is the k8s distribution, which has `k8sattributes` and the OTLP exporters but no `prometheusremotewrite` exporter (checked with `docker run --rm ghcr.io/open-telemetry/opentelemetry-collector-releases/opentelemetry-collector-k8s:0.161.0 components`).
- [rbac.yaml](example-5-add-otel-to-gitops-workflow/collector-cr/rbac.yaml): Namespace `observability`, ServiceAccount, and a ClusterRole to get, list and watch pods, namespaces and nodes, and ReplicaSets (for `k8s.deployment.name`). The Operator chart does not create these permissions by default (`manager.createRbacPermissions: false`).

The Service is `otel-collector.observability.svc`, the endpoint the book's `Instrumentation` uses.

```bash
./run.sh collector-cr   # after ./run.sh: Argo CD applies collector-cr/, telemetrygen sends traces and metrics
```

The lab has no Loki, and its Prometheus serves on `/`, so the script removes the logs pipeline, drops the `/prometheus` prefix and sets one replica in the Git clone before the commit. Observed in testing (Operator chart 0.126.1, collector 0.161.0):

```text
OK Argo CD Application ch11-example-5-collector-cr is Synced and Healthy
OK collector image: otel/opentelemetry-collector-contrib:0.161.0, service account: otel-collector
OK traces in Tempo carry cluster=hub (resource processor) and k8s.namespace.name (k8sattributes, RBAC works)
OK metrics in Prometheus: gen cluster=hub k8s_pod_name=telemetrygen-metrics
OK no RBAC errors in the collector logs
```

## Example 6: Grafana dashboard deployed to hub and spoke-1

From [example 4](example-4-export-grafana-dashboard) and the book you know how to export or create a dashboard. You can find a dashboard for the OpenTelemetry Astronomy Shop in the [example 6 folder](example-6-grafana-dashboard-hub-and-spoke-1).

It is a simple dashboard without traces, because the application does not carry the auto-instrumentation annotation. An ApplicationSet deploys it to every cluster with the label `shop=enabled`. If you run several edge locations and need a local dashboard for each store, so it can be accessed on site, this is a clean way to do it.

You only need an ApplicationSet like this:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: shop-observability
  namespace: argocd
spec:
  generators:
    - clusters:
        selector:
          matchLabels:
            shop: enabled
  template:
    metadata:
      name: "shop-observability-{{name}}"
    spec:
      project: hub-dev
      source:
        repoURL: https://github.com/<your-org>/<your-repo>.git
        targetRevision: main
        path: examples/astronomy-shop-observability
      destination:
        name: "{{name}}"
        namespace: shop
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
```

Replace `<your-org>/<your-repo>` with your own Git repository. The `path` points to the folder that holds the dashboard. You can also include the cluster name in the path to deliver a specific version for each edge location.

![Argo CD UI Example](example-6-grafana-dashboard-hub-and-spoke-1/chapter-11-11.png)

### Run example 6 locally

```bash
cd chapter11/example-6-grafana-dashboard-hub-and-spoke-1
./run.sh      # creates the kind cluster ch11-spoke, registers hub and spoke-1, applies the ApplicationSet
```

The lab uses two kind clusters. [00-lab/spoke-up.sh](00-lab/spoke-up.sh) creates `ch11-spoke` with its own Prometheus and Grafana and registers both clusters in Argo CD as cluster Secrets with the label `shop: enabled`: `hub` (the cluster Argo CD runs in) and `spoke-1`. The ApplicationSet is applied as printed, except `repoURL` and `path`, which `run.sh` points to the lab Gitea (`example-6-grafana-dashboard-hub-and-spoke-1/astronomy-shop-observability`). The project `hub-dev` is created by `00-lab/up.sh`.

What to look at: Argo CD shows `shop-observability-hub` and `shop-observability-spoke-1`; both Grafanas (http://127.0.0.1:18602 and http://127.0.0.1:18605) show *Astronomy Shop - Overview* in the folder **Shop**.

Observed in testing: the cluster generator created both Applications, both were Synced and Healthy, and both Grafanas loaded the dashboard into the folder *Shop*. On the hub the panels show data when the shop from example 2 runs in namespace `shop`; the spoke has no shop, so its panels stay empty.

| File | Purpose |
|---|---|
| [astronomy-shop-observability/shop-observability.yaml](example-6-grafana-dashboard-hub-and-spoke-1/astronomy-shop-observability/shop-observability.yaml) | the ApplicationSet from the book |
| [astronomy-shop-observability/kustomization.yaml](example-6-grafana-dashboard-hub-and-spoke-1/astronomy-shop-observability/kustomization.yaml) | configMapGenerator for the dashboard |
| [astronomy-shop-observability/dashboards/shop-overview.json](example-6-grafana-dashboard-hub-and-spoke-1/astronomy-shop-observability/dashboards/shop-overview.json) | the dashboard |
| [run.sh](example-6-grafana-dashboard-hub-and-spoke-1/run.sh) | spoke, ApplicationSet, check both Grafanas |

## Example 7: Alerts

Do not only observe your applications, observe the GitOps engine as well. Engines like Argo CD or the Sveltos addon controller have built-in ways to watch the resources they manage and to notify you when something is wrong.

You can also observe the GitOps engine with the Prometheus stack by creating alert rules and deploying them to the hub. If you run a dedicated or standalone engine per cluster, the same rules watch every instance the same way and alert when something goes wrong.

Here is an example for Argo CD:

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: argocd-gitops-alerts
  namespace: kube-prometheus-stack
  labels:
    release: kube-prometheus-stack
    monitoring.instance: hub-dev
spec:
  groups:
    # ------------------------------------------------------------------
    # 1. Applications: sync and health status
    # ------------------------------------------------------------------
    - name: argocd-applications
      rules:
        # Auto-sync is enabled, yet the cluster differs from Git
        # -> sync keeps failing, a hook is stuck or ignoreDifferences is missing.
        - alert: ArgoAppOutOfSync
          expr: |
            argocd_app_info{sync_status="OutOfSync", autosync_enabled="true"} == 1
          for: 30m
          labels:
            severity: warning
            team: platform
          annotations:
            summary: "{{ $labels.name }} has been OutOfSync for 30 minutes despite auto-sync"
            description: "Application {{ $labels.name }} (project {{ $labels.project }}) does not match Git although auto-sync is enabled. Check the last sync operation and diff in Argo CD."

        # Manual sync: drift is expected, but should not linger forever.
        - alert: ArgoAppOutOfSyncManual
          expr: |
            argocd_app_info{sync_status="OutOfSync", autosync_enabled="false"} == 1
          for: 24h
          labels:
            severity: info
            team: platform
          annotations:
            summary: "{{ $labels.name }} has pending changes from Git for more than 24 hours"
            description: "Application {{ $labels.name }} uses manual sync and has been OutOfSync for 24h. Either sync it or revert the change in Git."

        # Workload is broken (CrashLoop, failed rollout, ...).
        - alert: ArgoAppDegraded
          expr: |
            argocd_app_info{health_status="Degraded"} == 1
          for: 10m
          labels:
            severity: critical
            team: platform
          annotations:
            summary: "{{ $labels.name }} in project {{ $labels.project }} is Degraded"
            description: "Application {{ $labels.name }} (destination namespace {{ $labels.dest_namespace }}) has been Degraded for 10 minutes. Often caused by the last deployment. Check the sync history and consider a git revert."
            ...
```

The rules can be checked with `promtool`. You will find more examples in the [example folder](example-7-alerts).

### Run example 7 locally

```bash
cd chapter11/example-7-alerts
./run.sh check    # promtool only (runs in the prom/prometheus image, no cluster)
./run.sh          # promtool, deploy through Argo CD, check the metrics, trigger ArgoAppDegraded
```

`promtool` checks rule files, not PrometheusRule objects, so the script checks the `spec` part: `yq '.spec' rules-examples.yaml > rules.yaml && promtool check rules rules.yaml`.

What to look at: Prometheus **Alerts**, groups `argocd-applications` and `argocd-operations`.

Observed in testing (Argo CD v3.6.7): `SUCCESS: 12 rules found`. All metrics the rules use exist (`argocd_app_info` with `autosync_enabled`, `argocd_app_sync_total`, `argocd_cluster_connection_status`, `workqueue_depth`, `argocd_app_reconcile_bucket`), except `argocd_notifications_deliveries_total`, which appears only after Argo CD sent a notification (none are configured in the lab). A lab-only Application with a broken image ([local/broken-app.yaml](example-7-alerts/local/broken-app.yaml)) made `ArgoAppDegraded` go *pending*; it fires after `for: 10m` (`KEEP_BROKEN=1 ./run.sh` keeps the app so you can watch it).

| File | Purpose |
|---|---|
| [rules-examples.yaml](example-7-alerts/rules-examples.yaml) | the 12 alert rules |
| [local/broken-app.yaml](example-7-alerts/local/broken-app.yaml) | lab only: an app that turns Degraded |
| [run.sh](example-7-alerts/run.sh) | promtool, deploy, check, trigger |

## Conclusion

The idea of this chapter is not to give you every possible example and every platform setup. That would need a dedicated book. Because of that, we also removed the observability fleet setup with thanos as example.

But hopefully you got the idea: GitOps lets you extend your platform, and especially your fleet, with observability, and platform engineering approaches turn that into a self-service for your developers by providing the right capabilities.

This book does not cover system observability, which you can also deliver with GitOps.

It helps to see a platform in layers:

- External observability, which lets you monitor external services
- Internal observability, which lets you monitor your platform and applications through logs, metrics, traces, or profiles
- System observability, which uses tools like Falco or Kubescape with rules that help you detect malicious activity on your platform
- Alerting, which takes the different layers and combines them with notifications
- Operational resilience, which lets you take these layers, map them to your business requirements with SLAs, SLOs, and SLIs, and improve your platform through SRE

In short: GitOps gives you the capability to deploy a baseline of these layers across the whole fleet. Every time a new cluster is created and registered, GitOps onboards the observability stack it needs and keeps it in sync.
