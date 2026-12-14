# 06 – Software factories and golden paths

> Chapter section: *Software factories and golden paths* (raw custom resources vs. a platform API, the pull request loop, guardrails as code)

A software factory is just another platform user. It gets a Git workflow, not cluster access. This example builds the **AgentClaim** platform API with kro and puts a factory in front of it that only ever commits files.

## What happens

```
request ──► factory.sh ──► AgentClaim YAML ──► CI: kubectl apply --dry-run=server ──► commit to teams/<team>/
                                                  (CRD schema + Kyverno guardrails)        │
                                                         │ rejected?                       ▼
                                                         └──► nothing is committed      Argo CD ──► kro ──► kagent Agent ──► Substrate actor
```

**The platform API** (`catalog/.../agentclaim-rgd.yaml`, a kro `ResourceGraphDefinition`):

```yaml
apiVersion: kro.run/v1alpha1
kind: AgentClaim
metadata: {name: nda-review, namespace: legal}
spec:
  team: legal
  dataClass: confidential      # must match the namespace's data class
  modelTier: onprem            # onprem | public
  instructions: "…"
```

The composition turns it into one kagent 1.0 `Agent` with an inline template. The defaults live in one place: which platform ModelConfig belongs to which data class and tier (`llm-public` for the public tier, otherwise `llm-<dataClass>`), and which Harness runs it (the team's `kagent` Harness on its Substrate WorkerPool, from example 05). The claim holds no model URL and no key. Switching the agent runtime later means changing the composition, not every agent.

**What a team can ask for.** A claim has two choices: `dataClass` (it must match the team's namespace) and `modelTier`. Together they pick the platform ModelConfig from example 05:

| `dataClass` | `modelTier` | ModelConfig | Result |
|---|---|---|---|
| `confidential` | `onprem` | `llm-confidential` (:8081) | ✓ the only option for confidential teams (`legal`) |
| `confidential` | `public` | – | ✗ rejected by the guardrail *Confidential stays on premises* |
| `internal` | `onprem` | `llm-internal` (:8082) | ✓ default for internal teams (`sre`) |
| `internal` | `public` | `llm-public` (:8083) | ✓ an internal team may choose the public model |
| `public` | `public` or `onprem` | `llm-public` (:8083) | ✓ public teams (`marketing`, `docs`) always use the public listener |

What answers behind `llm-public` is the platform's decision, not the claim's: the on-premises model, or an external provider if you configured one in example 04 (and set `PUBLIC_MODEL` in example 05).

**Guardrails as code** (`agentclaim-guardrails`, a Kyverno `ValidatingPolicy` with CEL expressions):

| Guardrail | Rule |
|---|---|
| Confidential stays on premises | `dataClass: confidential` requires `modelTier: onprem` |
| Data class matches the namespace | `spec.dataClass` must equal the namespace label from `team.yaml` |
| Maximum agents per team | At most `maxAgentsPerTeam` (default 3) AgentClaims per namespace |
| Owner and data class present | `spec.team` set, `spec.dataClass` one of confidential / internal / public |

| Script | What it does |
|---|---|
| `1-platform-api.sh` | Enables `kro` and `agent-platform-api` from the `ch14-factory` catalog |
| `factory.sh <team> <name> <dataClass> <modelTier> "<instructions>"` | The factory. Renders a claim, runs the CI check, and commits only if it passes. `FACTORY_AUTOFIX=1` lets it correct a rejected `modelTier`, as an agent would after reading the policy message |
| `2-factory-creates-agents.sh` | One accepted claim (`sre/runbook-writer`) and one rejected claim (`public` in an `internal` namespace) |

```bash
# Run from: chapter14/06-software-factory/
./1-platform-api.sh
./2-factory-creates-agents.sh

# your own claims:
./factory.sh sre my-agent internal onprem "Explain Kubernetes events in plain language."
./factory.sh marketing tagline-writer public public "Write one short, friendly tagline for the product the user describes."
./factory.sh sre release-notes internal public "Turn merged pull requests into three short release-note bullets."
./factory.sh legal leak-test confidential public "Summarize the contract."   # rejected, nothing is committed

# talk to an agent the factory created:
../05-agent-runtime-kagent/ask-agent.sh marketing tagline-writer "A GitOps platform that runs AI agents safely."
```

## Diagrams

```mermaid
sequenceDiagram
    accTitle: Software factory sequence
    accDescr: The factory renders an AgentClaim, runs a server-side dry run with Kyverno; a rejected claim is never committed, a valid one is committed, synced by Argo CD, composed by kro into a kagent Agent.
    autonumber
    participant F as factory.sh
    participant API as Kubernetes API (dry run)
    participant KY as Kyverno ValidatingPolicy
    participant G as Git (teams/team/)
    participant A as Argo CD
    participant KR as kro (RGD agentclaim)
    participant KG as kagent + Substrate
    F->>F: render AgentClaim
    F->>API: kubectl apply --dry-run=server
    API->>KY: admission check
    alt claim breaks a guardrail
        KY-->>F: denied (message)
        Note over F: nothing is committed
    else claim is valid
        KY-->>F: allowed
        F->>G: commit + push agent-NAME.yaml
        G->>A: sync team folder
        A->>KR: AgentClaim
        KR->>KG: Agent (inline template,<br/>platform model, Harness kagent)
        KG-->>KR: Ready
    end
```

What the platform owns and what the claim says:

```mermaid
flowchart LR
    accTitle: Claim, guardrails and composition
    accDescr: The team writes a five-field AgentClaim; platform guardrails check it; the platform composition picks the model and Harness and creates the Agent.
    subgraph CLAIM["AgentClaim (team)"]
        C1["team, dataClass,<br/>modelTier, instructions"]
    end
    subgraph RGD["composition"]
        R1["model = modelTier public ? llm-public : llm-dataClass"]
        R2["harness = kagent (team's WorkerPool)"]
    end
    subgraph GR["guardrails"]
        G1["confidential needs onprem"]
        G2["dataClass equals namespace label"]
        G3["max 3 agents per team"]
    end
    CLAIM --> GR --> RGD --> AG["kagent Agent"]
```

## Learnings

- **The factory never needs cluster write access.** It needs `create --dry-run` for the CI check (in a real pipeline, the policies run with the Kyverno CLI against the pull request) and push access to one path in Git. Everything else is the GitOps engine's job.
- **A platform API decouples authors from the runtime.** Without it, every author (human or agent) must get a `ModelConfig`, an `Agent`, the listener, and the secret right. With it, five fields are enough, and the platform team owns the mapping.
- **A platform API is an API: don't remove fields, version it.** When this example moved from kagent 0.10 to 1.0, the composition no longer needed the claim's `model` field. kro refused the change: *cannot update CRD agentclaims.kro.run: breaking changes detected: Property model was removed*. The RGD stayed `Inactive` until the old CRD was deleted, which is only acceptable when no claims exist. In a real platform, add `v1alpha2` next to `v1alpha1` and migrate the claims.
- **CEL makes cross-object checks short.** The namespace's data class is `namespaceObject.metadata.labels['data-class']`, and the per-team count is `size(resource.List('kro.run/v1alpha1', 'agentclaims', namespace).items)`. With Kyverno 1.20, the legacy `ClusterPolicy` syntax (`deny.conditions`, `apiCall`) is no longer accepted.
- **Run guardrails twice.** The same Kyverno policies run in the factory's CI step and at admission. Most mistakes never reach a commit, and the ones that do are stopped when Argo CD applies them.
- **kro needs explicit permission for what it composes, and for its own instances.** With `rbac.mode: aggregation` (least privilege), kro may only manage kinds that a ClusterRole labeled `rbac.kro.run/aggregate-to-controller: "true"` grants. That includes the generated `agentclaims` kind itself. Without it, the RGD shows `KindReady` but stays `Inactive` with *cache sync timeout for kro.run/v1alpha1, Resource=agentclaims*. The catalog ships that ClusterRole next to the RGD.
- **Policies on kinds that a controller creates at runtime need ordering.** The AgentClaim CRD appears only after kro has processed the RGD. The policy has a later sync wave and `SkipDryRunOnMissingResource`, and Argo CD's retry covers the gap.
- **Who builds the factory?** Here it's a script. In the chapter it's an agent on layer 2 with its own claim, data class, and model, created through a normal pull request, with write access to one Git path and nothing in the cluster. `factory.sh` shows exactly the steps such an agent would take.

## Versions tested

kro 0.10.0 (`kro.run/v1alpha1`), Kyverno from kubara's general catalog, kagent 1.0.1 (`api.kagent.dev/v1alpha3`) on Agent Substrate 1.0.0.
