# 02 – GPUs as a shared platform resource

> Chapter section: *GPUs as a shared platform resource* (GPU Operator, sharing modes, Kueue, ownership)

A GPU that one pod holds all day is the most expensive idle resource in the data center. This example shows the two decisions that turn GPUs into a shared platform resource, and that both live in Git:

1. **Capacity and sharing mode.** How many schedulable GPUs a node advertises (exclusive or time-slicing).
2. **Quota.** How many GPUs each team may use, and whether it may borrow idle GPUs from others (Kueue).

Your laptop has no NVIDIA GPU, so the `gpu-simulator` catalog service advertises `nvidia.com/gpu` as an extended resource on the kind node. The scheduler and Kueue treat it exactly like a real GPU. The real GPU Operator entry is included as well, and you can render it locally.

## What happens

| Script | Who | What changes in Git | What you see |
|---|---|---|---|
| `1-platform-gpus-and-quotas.sh` | Platform team | Catalog `ch14-gpu`, `gpu-simulator` (exclusive, 1 GPU) and `kueue` enabled; `values-quotas.yaml` with a ResourceFlavor and two ClusterQueues in the cohort `inference` | Node advertises 1 GPU; ClusterQueues `team-legal` (2 GPUs, never borrows) and `team-research` (1 GPU, may borrow 1) |
| `2-teams-submit-gpu-jobs.sh` | Teams | `teams/legal/` and `teams/research/`, each with a LocalQueue; research adds three one-GPU jobs | Kueue admits **2** jobs (1 own GPU + 1 borrowed from legal's idle quota) and holds the third. The scheduler places only **1** pod, because the node has a single GPU |
| `3-switch-to-time-slicing.sh` | Platform team | `gpu-simulator.config.sharingMode: time-slicing`, `replicas: 4` in `config.yaml` | Node advertises 4 GPUs. The pending pod starts, and the third job still waits, because quota is quota |
| `render-gpu-operator.sh [mode]` | – (local only) | – | The objects the real GPU Operator entry renders for `time-slicing`, `mig`, or `exclusive`, including the time-slicing ConfigMap from the chapter |

```bash
# Run from: chapter14/02-gpu-sharing-and-quotas/
./1-platform-gpus-and-quotas.sh
./2-teams-submit-gpu-jobs.sh
./3-switch-to-time-slicing.sh
./render-gpu-operator.sh time-slicing
```

Expected output of step 2:

```
Kueue view - quota decides admission:
WORKLOAD                      QUEUE   ADMITTED   REASON
job-batch-inference-1-…       gpu     False      WaitingForQuota
job-batch-inference-2-…       gpu     True       QuotaReserved
job-batch-inference-3-…       gpu     True       QuotaReserved

Scheduler view - capacity decides placement:
POD                       PHASE     REASON
batch-inference-2-…       Pending   Unschedulable
batch-inference-3-…       Running   <none>

GPU usage team-research: total=2 borrowed=1
```

Expected output of step 3:

```bash
✓ pushed: platform: time-slicing on the GPU nodes (4 replicas) (7fb8ad3)
NODE                     GPUS   SHARING
ch14-hub-control-plane   4      time-slicing

POD                       PHASE     NODE
batch-inference-1-md67b   Running   ch14-hub-control-plane
batch-inference-2-gd8hd   Running   ch14-hub-control-plane

WORKLOAD                      ADMITTED
job-batch-inference-1-89d40   True
job-batch-inference-2-86f5e   True
job-batch-inference-3-6effe   False
! Time-slicing gives no memory or fault isolation. The quota still caps research at 2 GPUs (1 own + 1 borrowed).
```

## Diagrams

Who decides what. Quota and capacity are two separate gates:

```mermaid
flowchart LR
    accTitle: Quota and capacity as two gates
    accDescr: Kueue ClusterQueues decide admission by quota, the GPU simulator decides node capacity, and the scheduler runs only pods that pass both.
    subgraph PT["platform team"]
        SIM["gpu-simulator<br/>sharingMode, replicas"]
        Q["values-quotas.yaml<br/>ResourceFlavor, ClusterQueues"]
    end
    subgraph TT["team research"]
        J["3 Jobs, 1 GPU each<br/>queue-name: gpu"]
        LQ["LocalQueue gpu"]
    end
    SIM --> NODE["node capacity<br/>nvidia.com/gpu: 1 or 4"]
    Q --> CQ["ClusterQueue team-research<br/>1 GPU + borrow 1 from cohort"]
    J --> LQ --> CQ
    CQ -- "gate 1: quota<br/>admits 2 of 3" --> SCHED["kube-scheduler"]
    NODE -- "gate 2: capacity" --> SCHED
    SCHED --> PODS["running pods"]
```

What the three steps change:

```mermaid
flowchart TB
    accTitle: Effect of the three GPU steps
    accDescr: Exclusive mode runs one pod; Kueue admits two of three jobs; time-slicing with four replicas runs both admitted pods while the third job waits for quota.
    S1["step 1: exclusive, 1 GPU<br/>quotas legal 2, research 1 (+1)"] --> S2
    S2["step 2: research submits 3 jobs<br/>Kueue admits 2, 1 waits for quota<br/>scheduler runs 1, 1 pod Pending"] --> S3
    S3["step 3: time-slicing, 4 replicas<br/>node advertises 4 GPUs<br/>both admitted pods run, 3rd job still waits"]
```

## Who owns what

| Object | Owner | Lives in |
|---|---|---|
| GPU Operator / simulator and the sharing mode | Platform team | catalog + `config.yaml` |
| ResourceFlavor, ClusterQueues, cohort | Platform team | `platform-configs/<hub>/helm/kueue/values-quotas.yaml` |
| LocalQueue and the jobs | Application team | `teams/<team>/` |

## Learnings

- **Quota and capacity are two different gates.** Kueue admitted two jobs that the node could not run. Size quotas against real capacity, and alert on pods that stay `Pending` with `Insufficient nvidia.com/gpu`.
- **Time-slicing multiplies the number, not the GPU.** Four "GPUs" on one card share memory and fail together. Let the data class decide: confidential tenants get MIG or whole GPUs, and development gets time-slicing.
- **Platform config goes into `values-*.yaml` next to the generated values.** kubara's ApplicationSet loads `values.generated.yaml`, `additional-values.yaml`, and every `values-*.yaml` from `platform-configs/<cluster>/helm/<service>/`. That is the place for quotas, not the chart.
- **Don't put `spec.suspend` into Git for Kueue jobs.** Kueue owns that field: it suspends a job on creation and unsuspends it on admission. If Git declares `suspend: true`, Argo CD's self-heal fights Kueue forever.
- **Sync hooks only run on a real sync.** The first version advertised GPUs with a `Sync` hook. Changing only the hook never triggered a sync, because hooks are not part of the diff. The fix is a normal Job whose name contains a hash of its settings: a new setting means a new name, so Argo CD syncs and prunes the old Job.
- **Small details that cost an hour each:** `registry.k8s.io/kubectl` has no shell (use `alpine/kubectl`). Patching `nodes/status` needs `get` as well as `patch`. Kueue's visibility server needs its RoleBinding in `kube-system` (`enableVisibilityAuthReaderRoleBinding: true`), or the controller crash-loops.

## On real hardware

Enable `gpu-operator` instead of `gpu-simulator` on a spoke with NVIDIA GPUs:

```yaml
services:
  gpu-operator:
    status: enabled
    config:
      sharingMode: time-slicing   # exclusive | time-slicing | mig
      replicas: 4
```

> **Enabling alone isn't enough.** `status: enabled` only switches on a service that one of your catalogs provides. The NVIDIA GPU Operator isn't part of kubara's general catalog, so on your own platform `gpu-operator: enabled` has nothing to install until a catalog that contains it is listed under `catalogs` in `config.yaml`. In this example that catalog is `ch14-gpu` ([`catalog/`](catalog): [`services/gpu-operator.yaml`](catalog/services/gpu-operator.yaml) plus an umbrella chart around NVIDIA's Helm chart), and `1-platform-gpus-and-quotas.sh` adds it with `add_catalog`. Copy it, or add the entry to your own catalog first, then enable the service. The entry has `clusterTypes: [spoke]`, so it rolls out to GPU spokes, not to the hub.

The ResourceFlavor's `nodeLabels` then select on the labels that GPU feature discovery sets (for example `nvidia.com/gpu.product`), and the DCGM exporter feeds GPU utilization into the Prometheus from Chapter 11.

## Versions tested

Kueue 0.21.1 (`kueue.x-k8s.io/v1beta2`), NVIDIA GPU Operator chart v26.7.3 (rendered only).
