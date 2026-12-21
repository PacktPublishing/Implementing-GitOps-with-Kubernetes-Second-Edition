# 03 – Inference as a service and model promotion

> Chapter section: *Inference as a service* (models as artifacts, promotion with pull requests, evaluation as a quality gate)

A model is a deployable artifact, like a container image. It gets a digest, a pull request, a promotion path, and a gate. This example runs a small model endpoint (`contract-llm`) in three stages on your CPU and promotes a new model version through them, entirely with commits.

## What happens - Overview

![](../images/03-overview.png)

- Each stage is a team folder (`teams/ml-<stage>/`), delivered by the `team-onboarding` ApplicationSet from example 01.
- `model.env` is the only file that differs between stages. A Kustomize `configMapGenerator` turns it into a ConfigMap with a content hash, so a model change rolls the Deployment.
- An init container pulls exactly the model that Git declares before the server starts.
- **The evaluation gate** is an Argo CD `PostSync` hook (`evaluate.yaml`). After every sync it checks that:
  1. the served model has **the digest declared in Git** (tags are mutable; digests are not), and
  2. the model passes a tiny evaluation (two questions with known answers; threshold in `model.env`).

  If either check fails, the sync operation fails and the stage cannot be promoted.

| Script | What it does |
|---|---|
| `1-deploy-model-endpoints.sh` | Commits the base and three stages; waits until all three pass their evaluation |
| `2-new-model-in-dev.sh [model] [digest]` | Plays the bot: a new model version (`qwen2.5:1.5b`) in the dev overlay only |
| `3-promote.sh dev staging` / `3-promote.sh staging prod` | Promotion is a commit that copies the model lines to the next stage. **Gate:** the source stage must be Healthy, and its last evaluation must have passed |
| `4-tag-drift-and-revert.sh` | A bad change in prod (a digest the served model does not have, as after an upstream re-tag). The evaluation fails, and the fix is `git revert` |
| `status.sh` | Shows model, digest, health, and the last evaluation per stage |

```bash
# Run from: chapter14/03-inference-as-a-service/
./1-deploy-model-endpoints.sh      # first run pulls the Ollama image (~2 GB) and the model
./2-new-model-in-dev.sh
./3-promote.sh dev staging
./3-promote.sh staging prod
./4-tag-drift-and-revert.sh
./status.sh
```

Expected output of the step 2:

```bash
 ./2-new-model-in-dev.sh

✓ pushed: ml-dev: new model qwen2.5:1.5b@65ec06548149 (4da09b5)
==> waiting for Argo CD application team-ml-dev
✓ team-ml-dev is Synced/Healthy
STAGE    MODEL          DIGEST     HEALTH     LAST EVALUATION
dev      qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 4da09b5)
staging  qwen2.5:0.5b   a8b0c515   Healthy    PASS (sync 09600f5)
prod     qwen2.5:0.5b   a8b0c515   Healthy    PASS (sync 09600f5)
```

Expected output of the step 3:

```bash
❯ ./3-promote.sh dev staging
✓ gate open: ml-dev is Healthy and its evaluation passed
✓ pushed: promote contract-llm: dev -> staging (qwen2.5:1.5b) (4f6f812)
==> waiting for Argo CD application team-ml-staging
✓ team-ml-staging is Synced/Healthy
STAGE    MODEL          DIGEST     HEALTH     LAST EVALUATION
dev      qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 4da09b5)
staging  qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 4f6f812)
prod     qwen2.5:0.5b   a8b0c515   Healthy    PASS (sync 09600f5)
```

Expected output of the step 4:

```bash
❯ ./3-promote.sh staging prod
✓ gate open: ml-staging is Healthy and its evaluation passed
✓ pushed: promote contract-llm: staging -> prod (qwen2.5:1.5b) (daaff0b)
==> waiting for Argo CD application team-ml-prod
✓ team-ml-prod is Synced/Healthy
STAGE    MODEL          DIGEST     HEALTH     LAST EVALUATION
dev      qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 4da09b5)
staging  qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 4f6f812)
prod     qwen2.5:1.5b   65ec0654   Healthy    PASS (sync daaff0b)
prod     qwen2.5:1.5b   65ec0654   Healthy    PASS (sync 7fb8ad3)
```

## Diagrams

> **Stage promotion, not fleet promotion.** This example promotes a model through stages. Each stage has one endpoint, and one commit switches the whole stage. It doesn't do fleet promotion, where each stage targets a group of clusters and rolls out in waves. In a fleet rollout you might send the new digest to 10% of the dev clusters first, then to all of dev once those are healthy, and only then to staging and prod, with automated verification and a stop on failure at every step. Tools like [Kargo](https://kargo.io) do that orchestration on top of GitOps. Chapter 15 covers it.

Promotion is a chain of commits with a gate after each sync:

```mermaid
flowchart LR
    accTitle: Model promotion with gates
    accDescr: A new model digest moves from ml-dev to ml-staging to ml-prod; each promotion is a commit allowed only after a healthy sync and a passed evaluation.
    NEW["new model digest<br/>(bot pull request)"] --> DEV
    subgraph DEV["ml-dev"]
        D1["model.env"] --> D2["sync + PostSync eval"]
    end
    DEV -- "gate: Healthy + PASS<br/>3-promote.sh dev staging" --> STG
    subgraph STG["ml-staging"]
        S1["model.env"] --> S2["sync + PostSync eval"]
    end
    STG -- "gate: Healthy + PASS<br/>3-promote.sh staging prod" --> PRD
    subgraph PRD["ml-prod"]
        P1["model.env"] --> P2["sync + PostSync eval"]
    end
```

What the evaluation hook checks, and what happens when a bad digest reaches prod:

```mermaid
sequenceDiagram
    accTitle: Evaluation hook and revert
    accDescr: A wrong digest in prod fails the PostSync evaluation and closes the gate; git revert restores the old digest and the evaluation passes again.
    autonumber
    participant G as Git (teams/ml-prod/model.env)
    participant A as Argo CD
    participant O as Ollama (contract-llm)
    participant E as evaluate Job (PostSync)
    G->>A: commit: MODEL_DIGEST=0000... (broken)
    A->>O: sync Deployment (new ConfigMap hash)
    A->>E: run PostSync hook
    E->>O: GET /api/tags
    O-->>E: served digest 65ec0654...
    E-->>A: FAIL - served model is not the digest in Git
    Note over A: sync operation failed, gate closed
    G->>A: git revert
    A->>E: run PostSync hook again
    E->>O: digest check + two questions
    E-->>A: PASS (job deleted: HookSucceeded)
```

## Learnings

- **A revert does not stop a sync that is already failing.** Argo CD retries a failed automated sync (up to 5 times, with backoff), and each retry runs the evaluation against the broken commit again. Until that operation ends, the revert waits. `4-tag-drift-and-revert.sh` therefore terminates the running operation (`terminate_op` in `lib.sh`, the same as *Terminate* in the Argo CD UI). After that, the next automated sync uses the reverted commit. In production, alert on sync operations that keep retrying.
- **Pin models by digest, not by tag.** `qwen2.5:0.5b` is a tag that can point to new weights tomorrow. Ollama reports the manifest digest in `/api/tags`, and you can compute it up front with `curl -s -H "Accept: application/vnd.docker.distribution.manifest.v2+json" https://registry.ollama.ai/v2/library/qwen2.5/manifests/0.5b | shasum -a 256`. The gate compares both.
- **An evaluation score is a quality gate, like an error budget is a reliability gate.** Here it's two questions. In practice, it's an evaluation suite whose result is posted to the pull request.
- **Hook jobs need care with re-used names.** With only `BeforeHookCreation`, Argo CD once read the *previous* successful job's status and reported the broken prod sync as successful. `BeforeHookCreation,HookSucceeded` deletes a passed job right away, so there is never a stale success to read, and a failed job stays for its logs. Kustomize doesn't support `generateName`, which would be the other fix.
- **"Synced and Healthy" doesn't mean "done".** A PostSync hook runs *after* the app reports Healthy. The helper `wait_app` also waits for the sync operation to finish and for Argo CD to have compared the commit you just pushed.
- **Plan for CPU speed.** On a laptop, `qwen2.5:0.5b` answers in seconds and `1.5b` in tens of seconds. The evaluation is built to tolerate that. vLLM or KServe on a GPU is the production equivalent.

## How this maps to production

| Here | In production |
|---|---|
| Ollama `Deployment` + `Service` | KServe `InferenceService` (with vLLM), or llm-d for large models |
| `model.env` with `MODEL`/`MODEL_DIGEST` | `storageUri` with an OCI artifact digest or an object-storage path with a content hash |
| `PostSync` evaluation hook | Evaluation job in CI that posts a result to the pull request, plus a canary with traffic split through the model gateway |
| `3-promote.sh` | A bot or a person opening the next pull request after the gate passed |
| Fleet of one cluster | Modelplane `ModelDeployment` placing replicas across GPU clusters |

SLOs for inference (time to first token, error rate) follow the pattern from Chapter 11. vLLM exports the needed histograms (`vllm:time_to_first_token_seconds`). Ollama does not export Prometheus metrics, which is one more reason it stays a local stand-in.

## Versions tested

Ollama 0.40.21, models `qwen2.5:0.5b` (digest `a8b0c515…`) and `qwen2.5:1.5b` (digest `65ec0654…`).
