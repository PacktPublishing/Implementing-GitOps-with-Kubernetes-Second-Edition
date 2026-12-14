# 07 – Putting it together: one request, two data classes

> Chapter section: *Putting it together: one request, two data classes*

The same pull request workflow produces two very different runtime paths. The only input that differs is one field: the data class.

## What happens

`run.sh` uses the software factory from example 06 twice:

**Case A – confidential contract review agent (team `legal`)**

1. The factory writes an AgentClaim with `dataClass: confidential` and asks for `modelTier: public`.
2. CI (server-side dry run) runs the Kyverno guardrails. The claim requests a public model tier, and the policy rejects it.
3. The factory reads the policy message, corrects the claim to `modelTier: onprem`, and passes CI.
4. The commit lands in `teams/legal/`, and Argo CD syncs it.
5. kro composes a kagent `Agent` that uses the platform model `llm-confidential` (listener `:8081`). kagent would refuse `llm-public` from this namespace anyway (`allowedNamespaces`).
6. The agent runs as an Agent Substrate actor on legal's WorkerPool. Its egress is inferred from its model: the confidential listener and nothing else.

**Case B – public documentation agent (team `docs`)**

The same steps with `dataClass: public` and `modelTier: public`. The claim passes on the first try and uses the platform model `llm-public` (listener `:8083`). Behind that listener is the on-premises model, or the external provider you chose with `04-model-gateway-data-classes/optional-external-provider.sh` (OpenAI, Anthropic, Gemini, OpenRouter, ...).

Then `compare.sh` prints where each decision was made, and both agents get a question over A2A, each from its own team namespace through the gateway's A2A listener for its data class (example 05).

```bash
# Run from: chapter14/07-end-to-end-two-data-classes/
./run.sh
./compare.sh      # the comparison table on its own
```

Expected comparison:

```
DECISION               CASE A (legal/nda-review)                      CASE B (docs/docs-helper)                      DECIDED IN
data class             confidential                                   public                                         team.yaml, in Git (CODEOWNERS)
model tier             onprem                                         public                                         AgentClaim, in Git (guardrail-checked)
platform model         llm-confidential -> gateway:8081/v1            llm-public -> gateway:8083/v1                  RGD composition + ModelConfig, in Git
model allowed for      data-class in ["confidential"]                 data-class in ["public","internal"]            ModelConfig allowedNamespaces, in Git
public route backend   -                                              onprem                                         agentgateway values, in Git
actor egress           model only + 0 extra grants (Applied)          model only + 0 extra grants (Applied)          inferred from ModelConfig + egressPolicyRefs, in Git
network                pods: DNS, :8081, kagent, ate-system            no egress restriction                          Kyverno generate policy, in Git
GPU sharing            borrowingLimit=0                               time-slicing                                   Kueue + GPU config, in Git
```

Every row ends in the same column: *in Git*. That is the engine contract from the beginning of the chapter at work.

## Diagram

One request, two runtime paths. The only input that differs is the data class:

```mermaid
flowchart TB
    accTitle: One request, two data classes
    accDescr: The confidential case is rejected, corrected to on-premises and bound to the confidential listener; the public case uses the public listener; every decision is a file in Git.
    REQ["request: an agent for the team"] --> FAC["software factory (example 06)"]
    FAC --> A1 & B1
    subgraph A["A: legal, confidential"]
        A1["claim asks modelTier: public"] --> A2["Kyverno: denied"]
        A2 --> A3["factory corrects to onprem"]
        A3 --> A4["model llm-confidential :8081<br/>allowed only for confidential"]
        A4 --> A5["actor egress: that listener only<br/>pods: NetworkPolicy"]
        A5 --> A6["GPU: MIG / no borrowing"]
    end
    subgraph B["B: docs, public"]
        B1["claim asks modelTier: public"] --> B2["Kyverno: allowed"]
        B2 --> B3["model llm-public :8083"]
        B3 --> B4["actor egress: that listener only<br/>pods: unrestricted"]
        B4 --> B5["backend: on-prem or an external provider"]
    end
    A6 & B5 --> GIT[("every decision: a file in Git")]
```

## Learnings

- **One field drives six enforcement points.** The data class selects the platform model (composition), decides which models a namespace may reference (kagent `allowedNamespaces`), the admission decision (Kyverno), the actor's egress (Substrate, inferred from the model), and the network path of the team's pods (generated NetworkPolicy), and the GPU isolation (quota and sharing mode). None of them is configured by hand per agent.
- **Self-correction is safe because the loop is closed.** The factory may try a wrong claim. The guardrail rejects it before anything is committed, and only a compliant claim reaches Git. An agent that writes agents works under the same rule.
- **The review path follows the data.** In a real repository, CODEOWNERS puts the data owner on every change to `teams/legal/`, so Case A needs the team and the data owner, while Case B needs only the team.

## Prerequisites

Examples 01–06, in order. Case B's answer comes from the on-premises model unless you configured an external provider.
