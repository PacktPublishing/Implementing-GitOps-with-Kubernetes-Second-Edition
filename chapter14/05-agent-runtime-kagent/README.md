# 05 – Agent runtimes with kagent 1.0 and Agent Substrate

> Chapter section: *Agent runtimes* (intent versus state, kagent with Agent Substrate, hands and keys, keeping runtime objects away from the GitOps engine, hands-on: an AI SRE agent)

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

What happens when the alert arrives (step 4). The hands run inside the sandbox, the keys stay outside it:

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
| `2-teams-declare-agents.sh` | Teams, then platform | `teams/sre/` (RemoteMCPServer, AgentTemplates `ai-sre` and its sub-agent `runbook-author`, Agent, alert bridge), `teams/legal/contract-review-agent.yaml`, the new team `teams/marketing/` (public, agent `campaign-writer` on `llm-public` with its sub-agent `translator`), a crash-looping `checkout`; then one platform commit adds `sre` and `marketing` to `agent-pools` | Three agents `Ready`, one per data class; four WorkerPools, one worker pod each |
| `3-policy-rejects-public-model.sh` | Team legal (by mistake) | Attempt 1: its own ModelConfig on the public listener. Attempt 2: a reference to the platform's `llm-public` | Attempt 1 is denied by Kyverno at admission. Attempt 2 is denied by kagent: *reference from namespace "legal" denied by allowedNamespaces* |
| `4-alert-to-agent.sh` | Alertmanager (simulated) | – | A2A `SendMessage` to `/agents/sre/ai-sre`; the script prints the actor's tool calls, their results, and the answer |
| `ask-agent.sh <team> <agent> ["message"]` | Any team | – | One A2A message from a pod in the team's namespace; prints the ModelConfig, its model, and the answer |

```bash
# Run from: chapter14/05-agent-runtime-kagent/
./1-agent-control-plane.sh        # first run: 10-20 minutes (images, bootstrap, database)
# optional, if 04 routes the public listener to an external provider:
# PUBLIC_MODEL=gpt-4o-mini ./1-agent-control-plane.sh
./2-teams-declare-agents.sh
```

The agents then show up in the kagent UI:

![kagent UI with the agents of all teams](../images/05-kagent-ui.png)

```bash
./3-policy-rejects-public-model.sh
./4-alert-to-agent.sh             # CPU inference: about 10 minutes
```

Expected output of `4-alert-to-agent.sh` (abridged):

```
$ ./4-alert-to-agent.sh
==> sending the alert over A2A (CPU inference: expect several minutes with qwen2.5:1.5b)

==> what the actor did (runtime state - kept by kagent and Substrate, not in Git):

==> answer (TASK_STATE_COMPLETED):
- Cause: The pod is in a crash loop state.
- Evidence: The pod is not in the Running state.
- Proposed fix: Update the deployment manifest to ensure the pod is configured correctly and the workload is scaled appropriately to prevent the crash loop.

Runbook: Update the deployment manifest to ensure the pod is configured correctly and the workload is scaled appropriately to prevent the crash loop.

==> raw reply saved to $TMPDIR/ch14-last-a2a-reply.json
```

The agent `ai-sre`, created from the manifests in the namespace `sre`, shows up in the UI under **Agents**:

![The ai-sre agent in the kagent UI](../images/05-kagent-ui-ai-sre.png)

The UI also shows that it runs on Agent Substrate:

![The ai-sre agent running on Agent Substrate](../images/05-kagent-ui-ai-sre-ate.png)

```bash
# talk to the agents yourself, one per data class:
./ask-agent.sh marketing campaign-writer "Write a tagline for a GitOps platform for AI workloads."
./ask-agent.sh legal contract-review "Clause: This NDA stays in force forever."
./ask-agent.sh sre ai-sre "Which pods in payments are not running?"
echo "https://kagent.$(yq '.spec.hub.dnsName' ../.work/platform/config.yaml)"   # the kagent UI
```

## Hands and keys, in this example

- **The hands** run in a gVisor sandbox on the team's worker pod: the agent loop and its tool calls. The actor holds no provider key.
- **The keys** stay outside the sandbox, with everything that holds them: Substrate's egress gateway (`atenet-egress`), the credential provider, kagent's controller.
- **Egress is closed by default.** kagent infers the actor's egress policy from the AgentTemplate: its ModelConfig's listener and its MCP server. Nothing else is reachable. A confidential agent can reach `llm-confidential`, and only that.

## Agents talking to agents

Agents work together in two ways, and both stay inside one data class.

**Sub-agents, inside one runtime.** An agent lists another `AgentTemplate` of its namespace as a tool (`tools: - subAgent: ...`). kagent compiles it into the parent's runtime: same actor, same Harness, no network call. It is a **handoff**, not a function call: the parent's model routes the conversation with `transfer_to_agent`, and the sub-agent answers. The binding's `description` tells the parent when to route. Sub-agents must live in the same namespace, so delegation never leaves the team's data class.

`marketing/campaign-writer` writes English and hands German requests to its sub-agent `translator`, which marks its answers:

```
$ ./ask-agent.sh marketing campaign-writer "Translate into German: Ship AI agents safely, one commit at a time."
calls:  transfer_to_agent
  Versenden Sie KI-Agenten sicher, ein Commit nach dem anderen. (translator)
```

Routing is the model's decision. With `gpt-4o-mini` behind `llm-public`, translations were routed reliably. A request to *write* German copy was sometimes routed and then handed back. `sre/ai-sre` has the same pattern with `runbook-author`, but the small CPU model (`qwen2.5:1.5b`) didn't route to it in our tests.

**A2A, between agents and their callers.** Every agent has an A2A endpoint, `/agents/<namespace>/<name>`. These calls go through the model gateway, on one A2A listener per data class:

| Listener | Accepts callers from | Routes to agents in |
|---|---|---|
| `a2a-confidential` :9081 | `data-class=confidential` namespaces | `legal` |
| `a2a-internal` :9082 | `data-class=internal` namespaces | `sre`, `payments`, ... |
| `a2a-public` :9083 | `data-class=public` namespaces | `marketing`, `docs` |

Kyverno generates the route for each team namespace from its `data-class` label (`a2a-route-per-team`). A NetworkPolicy on the gateway lets each A2A listener accept only its own data class, and a second one closes kagent's A2A port (`8083`) to team namespaces (`ai-guardrails/templates/a2a.yaml`, switched on with `kagentPolicies`). `ask-agent.sh`, the alert bridge, and example 07 all call through the gateway.

![](../images/05-ns-legal-allowed-traffic.png)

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

- **The harness brings its own tools.** Asked for its tools, the agent listed `transfer_to_agent`, `read_file`, `write_file`, `edit_file`, `list_files`, `grep_file`, `bash`, and `ask_user`, besides the MCP tools you bind. The file and shell tools work in the actor's sandbox workspace (`/data/workspace`), not on the cluster, and the actor's egress stays limited to its model and MCP servers. *Read-only* in the AI SRE's prompt means read-only for Kubernetes, not inside the sandbox.
- **Agents are data paths too.** The first version protected only the way to the models. Any pod could still call any agent at `kagent-controller:8083/agents/<ns>/<name>`: `legal` (confidential) got `HTTP 200` from a public agent in `marketing`, whose model can be an external provider. That is a way out for confidential data, with one hop in between. A NetworkPolicy sees ports, not paths, so it can't tell agents apart on kagent's single port. The fix treats A2A like model calls: through the gateway, one listener per data class, with routes generated from the namespace label.
- **Inline template or AgentTemplate: shared behaviour decides.** An agent takes its model, prompt, and tools either inline (`spec.template.inline`) or from an `AgentTemplate` (`spec.template.ref`). The examples use both on purpose. `contract-review` and `campaign-writer` are one-off agents, so everything sits in the `Agent`. `ai-sre` is behaviour you want more than once (one AI SRE per team or cluster), so model, prompt, and tools live in the `AgentTemplate`, and the `Agent` only names it. The software factory in example 06 renders inline agents, because kro composes each one from a claim.
- **The kagent UI sits behind the platform ingress, like every other platform UI.** It runs on its own host, `kagent.<dnsName>`, set by the catalog's value template from the cluster's `dnsName` (`uiIngress: false` in `config.yaml` turns it off). The UI has no login of its own, and anyone who reaches it can talk to agents that have cluster tools. Locally only your machine reaches the LoadBalancer IP. In production, put authentication in front, for example kubara's `oauth2-proxy` middleware on Traefik. If the ingress itself is broken, `kubectl port-forward -n kagent svc/kagent-ui 8082:8080` still works.
- **Agent Substrate runs locally on kind, even on Apple Silicon.** Pod certificates (`PodCertificateRequest`, `ClusterTrustBundle`) are on by default in Kubernetes 1.37, and the gVisor worker image runs under Docker Desktop.
- **The bootstrap is the only imperative part, and it runs in the cluster.** Substrate needs CA and JWT pools that its charts mount but don't render. The Job generates them with openssl, writes them with kubectl, and never rotates an existing pool, because a new root would orphan every certificate issued from it. Key material never touches Git. The approach is adapted from the Giant Swarm Agent Platform and kagent's installer (both Apache 2.0).
- **Some charts need fixed release names, and kubara doesn't let you choose one.** The Substrate chart names its objects plainly (`api`, `atenet-router`, `idp`) only when its release is called `substrate`, and the worker binary has the namespace `ate-system` built in. kubara names every release and namespace after the service. The service `agent-substrate` therefore delivers Argo CD Applications that install the upstream charts with exactly those names, still in one commit. (A first attempt with a service named `substrate` produced the namespace `substrate`, and the workers couldn't find `ate-system/api`.)
- **Two charts can't share an umbrella if they define the same template.** `substrate` and `substrate-atelet` both define `substrate.storage.env`, and inside one umbrella chart one silently overrides the other. As separate Applications, they work.
- **Ordering across services is eventual, not declared.** The kagent service first failed to create Substrate's connection Secrets because the namespace didn't exist yet. The fix was ownership: those Secrets now belong to the Substrate service. Everything else converges through Argo CD's retries (pods wait for Secrets and certificates).
- **Sandboxed actors resolve names without search domains.** `http://model-gateway.agentgateway.svc:8082` failed inside the sandbox with *no such host*. ModelConfigs and MCP servers that actors call must use fully qualified names (`.svc.cluster.local`).
- **`llm-public` names its model explicitly.** All ModelConfigs use the on-premises model by default. If you routed the public listener to an external provider in example 04 (`optional-external-provider.sh openai gpt-4o-mini`), set the same model for `llm-public`: `PUBLIC_MODEL=gpt-4o-mini ./1-agent-control-plane.sh` (`publicModel` in the kagent config). The script warns if the gateway routes to an external provider and `llm-public` still names the on-premises model. Confidential and internal stay on the on-premises model.
- **Two enforcement points for one rule.** Kyverno rejects a team's own ModelConfig on the wrong listener at admission. kagent rejects a reference to a shared model the namespace may not use (`allowedNamespaces`). Substrate makes sure the actor can't reach anything else at run time.
- **A WorkerPool per team namespace.** kagent resolves an Agent's Harness and WorkerPool in the Agent's namespace, so each team that runs agents gets one, via the `agent-pools` service. That is the chapter's *one pool per data class*. Each pool costs a worker pod, so the example keeps them small.
- **The hands really are in the sandbox.** In one run the agent also called kagent's built-in `edit_file` tool to "fix" a manifest. The write went to the actor's own workspace (`/data/workspace/...`) inside its gVisor sandbox and failed there. It never touched the cluster or the Git repository. Changes still have to go through a pull request.
- **Small models on a CPU are still the weak spot.** The flow works end to end: A2A, actor, tool calls over MCP, model through the gateway, answer. But `qwen2.5:1.5b` sometimes passes a placeholder (`<pod name>`) instead of the real pod name, and one request takes about 10 minutes. A larger model behind the same listener fixes the reasoning without changing a file in `teams/sre/`.

## Versions tested

kagent 1.0.1 (`api.kagent.dev/v1alpha3`), Agent Substrate 1.0.0 (`ate.dev/v1`, worker image `ateworker-gvisor:v1.0.0`), PostgreSQL 18 (bundled, certificate logins), kind with Kubernetes 1.37 on Docker Desktop (Apple Silicon).
