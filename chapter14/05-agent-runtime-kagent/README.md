# 05 – Agent runtimes with kagent 1.0 and Agent Substrate

> Chapter section: *Agent runtimes* (intent versus state, kagent with Agent Substrate, head and hands, keeping runtime objects away from the GitOps engine, hands-on: an AI SRE agent)

Git holds the intent, and the runtime holds the state. This example installs **Agent Substrate** and **kagent 1.0** as kubara catalog services, entirely through Git, and runs agents as Substrate actors in gVisor sandboxes on your laptop. An alert then reaches the AI SRE agent over A2A. Substrate starts its actor on the team's worker pool, the agent calls read-only Kubernetes tools, and it answers.

## What gets installed

| kubara service | Namespace | What it is |
|---|---|---|
| `podcertificate-controller-system` | `podcertificate-controller-system` | The **Substrate bootstrap** Job (CA and JWT pools, trust bundles, API authentication) and the pod-certificate controller |
| `agent-substrate` | `agent-substrate` → installs into `ate-system` | Argo CD Applications for the upstream charts `substrate-crds`, `substrate-atelet`, and `substrate` |
| `kagent` | `kagent` | kagent 1.0.1, its bundled PostgreSQL (certificate logins, no passwords), and **one platform ModelConfig per data class** |
| `agent-pools` | `agent-pools` → objects in team namespaces | One Substrate `WorkerPool` and one `Harness` named `kagent` per team that runs agents |

The team folders then contain only intent:

```yaml
# teams/sre/ai-sre-agent.yaml (abridged)
kind: AgentTemplate            # behaviour: model, instructions, tools
spec:
  modelConfig: {name: llm-internal, namespace: kagent}   # the platform's model for "internal"
  tools: [{mcp: {server: {kind: RemoteMCPServer, name: k8s-tools}}}]
---
kind: Agent                    # the agent: template + Harness
spec:
  template: {ref: {name: ai-sre}}
  harnessRef: {name: kagent}   # kagent's loop on the team's WorkerPool
```

## Diagrams

What the platform commit in step 1 installs (the four kubara services), in the order it converges:

```mermaid
flowchart TB
    accTitle: Agent Substrate and kagent installation
    accDescr: Four kubara services: the bootstrap and pod-certificate controller, the agent-substrate Argo CD applications, kagent with PostgreSQL and platform ModelConfigs, and per-team WorkerPools and Harnesses.
    CFG["config.yaml: 4 services enabled"] --> PC & AS & KA & AP
    subgraph PC["1 podcert service"]
        BJ["bootstrap Job (wave -1)<br/>CA/JWT pools, trust bundles,<br/>auth config, RustFS credentials"]
        PCC["pod-certificate controller"]
        BJ --> PCC
    end
    subgraph AS["2 agent-substrate"]
        A1["Application substrate-crds"]
        A2["Application substrate-atelet"]
        A3["Application substrate<br/>release substrate, ns ate-system"]
    end
    subgraph KA["3 kagent"]
        PG["PostgreSQL<br/>certificate logins"]
        SQL["SQL setup Job"]
        KC["kagent controller, UI, tools"]
        MC["ModelConfigs llm-confidential,<br/>llm-internal, llm-public"]
        PG --> SQL --> KC
    end
    subgraph AP["4 agent-pools"]
        WP["WorkerPool agents + Harness kagent<br/>in legal, docs (later sre)"]
    end
    PCC -- "signs pod certificates" --> PG
    PCC -- "signs pod certificates" --> A3
    A3 --> WP
```

What happens when the alert arrives (step 4). The head runs outside the sandbox, the hands inside it:

```mermaid
sequenceDiagram
    accTitle: Alert to agent sequence
    accDescr: The alert bridge calls kagent over A2A, Substrate places the actor on the team WorkerPool, the sandboxed actor reaches only its model listener and MCP tools through the egress gateway, and other egress is denied.
    autonumber
    participant B as alert-bridge (sre)
    participant K as kagent controller
    participant R as Substrate router (ate-system)
    participant W as worker pod (sre)<br/>actor in gVisor
    participant E as atenet-egress (ate-system)
    participant T as kagent-tools (MCP)
    participant G as model gateway :8082
    B->>K: A2A SendMessage /agents/sre/ai-sre
    K->>R: start or resume actor (ActorTemplate revision)
    R->>W: place actor on the team's WorkerPool
    W->>E: model call (egress inferred from ModelConfig)
    E->>G: allowed: llm-internal listener
    G-->>W: tool_calls
    W->>E: MCP k8s_get_resources
    E->>T: allowed: RemoteMCPServer k8s-tools
    T-->>W: pod list
    W->>E: anything else
    E--xW: denied (no grant)
    W-->>K: answer
    K-->>B: task COMPLETED
```

## What happens

| Script | Who | What changes in Git | What you see |
|---|---|---|---|
| `1-agent-control-plane.sh` | Platform team | Catalog `ch14-agents`; the four services above; `ai-guardrails.kagentPolicies: true`; `values-exclusions.yaml` for Argo CD | Substrate in `ate-system`, kagent in `kagent`, ModelConfigs `llm-confidential`, `llm-internal`, `llm-public`, WorkerPools for `legal` and `docs` |
| `2-teams-declare-agents.sh` | Teams, then platform | `teams/sre/` (RemoteMCPServer, AgentTemplate, Agent, alert bridge), `teams/legal/contract-review-agent.yaml`, a crash-looping `checkout`; then one platform commit adds `sre` to `agent-pools` | Both agents `Ready`; three WorkerPools, one worker pod each |
| `3-policy-rejects-public-model.sh` | Team legal (by mistake) | Attempt 1: its own ModelConfig on the public listener. Attempt 2: a reference to the platform's `llm-public` | Attempt 1 is denied by Kyverno at admission. Attempt 2 is denied by kagent: *reference from namespace "legal" denied by allowedNamespaces* |
| `4-alert-to-agent.sh` | Alertmanager (simulated) | – | A2A `SendMessage` to `/agents/sre/ai-sre`; the script prints the actor's tool calls, their results, and the answer |

```bash
./1-agent-control-plane.sh        # first run: 10-20 minutes (images, bootstrap, database)
./2-teams-declare-agents.sh
./3-policy-rejects-public-model.sh
./4-alert-to-agent.sh             # CPU inference: about 10 minutes
kubectl port-forward -n kagent svc/kagent-ui 8082:8080   # the kagent UI at http://localhost:8082
```

## Head and hands, in this example

- **The hands** run in a gVisor sandbox on the team's worker pod: the agent loop and its tool calls. The actor holds no provider key.
- **The head** is everything outside the sandbox: Substrate's egress gateway (`atenet-egress`), the credential provider, kagent's controller.
- **Egress is closed by default.** kagent infers the actor's egress policy from the AgentTemplate: its ModelConfig's listener and its MCP server. Nothing else is reachable. A confidential agent can reach `llm-confidential`, and only that.

## Intent versus state

| Dimension | Declared in Git | Runtime state, not in Git |
|---|---|---|
| Model | Platform `ModelConfig` per data class, `allowedNamespaces` by namespace label | Tokens and responses |
| Tools | `RemoteMCPServer` + tool list in the `AgentTemplate` | Tool call results |
| Sandboxing and egress | `WorkerPool` with sandbox class `gvisor`; egress inferred from model and tools | Running sandboxes |
| Harness | `Harness` (kagent loop, snapshot location) | The agent loop, sessions (kagent's database) |
| Pause, resume, snapshots | Snapshot location `s3://ate-snapshots/kagent/` (RustFS) | Actors and snapshots, in Substrate's API and object store |
| Engine scope | `resource.exclusions` for Kueue `Workload`s | Actors are not Kubernetes objects at all |

## Learnings

- **Agent Substrate runs locally on kind, even on Apple Silicon.** Pod certificates (`PodCertificateRequest`, `ClusterTrustBundle`) are on by default in Kubernetes 1.37, and the gVisor worker image runs under Docker Desktop.
- **The bootstrap is the only imperative part, and it runs in the cluster.** Substrate needs CA and JWT pools that its charts mount but don't render. The Job generates them with openssl, writes them with kubectl, and never rotates an existing pool, because a new root would orphan every certificate issued from it. Key material never touches Git. The approach is adapted from the Giant Swarm Agent Platform and kagent's installer (both Apache 2.0).
- **Some charts need fixed release names, and kubara doesn't let you choose one.** The Substrate chart names its objects plainly (`api`, `atenet-router`, `idp`) only when its release is called `substrate`, and the worker binary has the namespace `ate-system` built in. kubara names every release and namespace after the service. The service `agent-substrate` therefore delivers Argo CD Applications that install the upstream charts with exactly those names, still in one commit. (A first attempt with a service named `substrate` produced the namespace `substrate`, and the workers couldn't find `ate-system/api`.)
- **Two charts can't share an umbrella if they define the same template.** `substrate` and `substrate-atelet` both define `substrate.storage.env`, and inside one umbrella chart one silently overrides the other. As separate Applications, they work.
- **Ordering across services is eventual, not declared.** The kagent service first failed to create Substrate's connection Secrets because the namespace didn't exist yet. The fix was ownership: those Secrets now belong to the Substrate service. Everything else converges through Argo CD's retries (pods wait for Secrets and certificates).
- **Sandboxed actors resolve names without search domains.** `http://model-gateway.agentgateway.svc:8082` failed inside the sandbox with *no such host*. ModelConfigs and MCP servers that actors call must use fully qualified names (`.svc.cluster.local`).
- **Two enforcement points for one rule.** Kyverno rejects a team's own ModelConfig on the wrong listener at admission. kagent rejects a reference to a shared model the namespace may not use (`allowedNamespaces`). Substrate makes sure the actor can't reach anything else at run time.
- **A WorkerPool per team namespace.** kagent resolves an Agent's Harness and WorkerPool in the Agent's namespace, so each team that runs agents gets one, via the `agent-pools` service. That is the chapter's *one pool per data class*. Each pool costs a worker pod, so the example keeps them small.
- **The hands really are in the sandbox.** In one run the agent also called kagent's built-in `edit_file` tool to "fix" a manifest. The write went to the actor's own workspace (`/data/workspace/...`) inside its gVisor sandbox and failed there. It never touched the cluster or the Git repository. Changes still have to go through a pull request.
- **Small models on a CPU are still the weak spot.** The flow works end to end: A2A, actor, tool calls over MCP, model through the gateway, answer. But `qwen2.5:1.5b` sometimes passes a placeholder (`<pod name>`) instead of the real pod name, and one request takes about 10 minutes. A larger model behind the same listener fixes the reasoning without changing a file in `teams/sre/`.

## Versions tested

kagent 1.0.1 (`api.kagent.dev/v1alpha3`), Agent Substrate 1.0.0 (`ate.dev/v1`, worker image `ateworker-gvisor:v1.0.0`), PostgreSQL 18 (bundled, certificate logins), kind with Kubernetes 1.37 on Docker Desktop (Apple Silicon).
