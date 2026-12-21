# 04 – The model gateway and data classes

> Chapter section: *The model gateway* (data classes as the routing key, agentgateway, enforcing the class in three layers, secrets as references)

The data class is the reason the platform runs on premises. The model gateway is where that decision is enforced, and Git is where it is reviewed. This example puts agentgateway in front of the model endpoint from example 03 and lets two teams with different data classes use it.

## What happens - Overview

![](../images/04-overview.png)


| Script | What it does |
|---|---|
| `1-gateway-and-guardrails.sh` | Platform team: enables `agentgateway` and `ai-guardrails` from the `ch14-gateway` catalog and `kyverno` from kubara's general catalog |
| `2-teams-use-the-gateway.sh` | Adds an `llm-client` to `legal` (confidential, from example 02) and creates team `docs` (public); then runs the routing test |
| `3-test-routing.sh` | From both teams: calls every listener, the model server directly, and the internet |
| `ask.sh <team> [listener] ["message"]` | Sends one prompt from a team's namespace and prints the model's answer, or why it was blocked. Without a listener, the team uses the one for its own data class |
| `optional-external-provider.sh <provider> <model> [host] [port]` | Routes the public listener to an external provider: `openai`, `anthropic`, `gemini`, `openrouter`, or any `openai-compatible` API (Mistral, Groq, DeepSeek, a remote vLLM). The key goes into OpenBao, and Git holds only an `ExternalSecret` that references it. `onprem` switches back |

```bash
# Run from: chapter14/04-model-gateway-data-classes/
./1-gateway-and-guardrails.sh
./2-teams-use-the-gateway.sh
```

Then try it yourself. Same prompt, different team, different result:

```bash
# Run from: chapter14/04-model-gateway-data-classes/
./ask.sh legal                          # confidential team, own listener: answer
./ask.sh legal public                   # confidential team, public listener: blocked
./ask.sh docs public "Hi from docs"     # public team: answer
```

Optional, any one of them:

```bash
# Run from: chapter14/04-model-gateway-data-classes/
LLM_API_KEY=sk-...     ./optional-external-provider.sh openai     gpt-4o-mini
LLM_API_KEY=sk-ant-... ./optional-external-provider.sh anthropic  claude-haiku-4-5
LLM_API_KEY=...        ./optional-external-provider.sh gemini     gemini-2.5-flash
LLM_API_KEY=sk-or-...  ./optional-external-provider.sh openrouter openai/gpt-4o-mini
LLM_API_KEY=...        ./optional-external-provider.sh openai-compatible mistral-small-latest api.mistral.ai
                       ./optional-external-provider.sh onprem     # back to on-premises only
```

In `config.yaml`, the choice is one block:

```yaml
services:
  agentgateway:
    status: enabled
    config:
      publicProvider: anthropic       # onprem | openai | anthropic | gemini | openrouter | openai-compatible
      externalModel: claude-haiku-4-5 # optional; empty passes the client's model through
      # externalHost: api.mistral.ai  # openai-compatible only
```

Agents always speak the OpenAI chat API to the gateway. For the native providers (`anthropic`, `gemini`), agentgateway translates the request. Nothing in a team folder changes when the provider changes.

Expected result of the routing test:

```
team legal (data-class=confidential):
  legal     gateway llm-confidential (:8081)   200
  legal     gateway llm-public (:8083)         blocked
  legal     model server directly              blocked
  legal     internet (https://example.com)     blocked
team docs (data-class=public):
  docs      gateway llm-confidential (:8081)   200
  docs      gateway llm-public (:8083)         200
  docs      model server directly              200
  docs      internet (https://example.com)     200
```

## Diagrams

Which namespace may send a prompt where (red: dropped by the generated NetworkPolicy):

```mermaid
flowchart LR
    accTitle: Routing by data class
    accDescr: The confidential namespace reaches only the 8081 listener; its other paths are blocked by a generated NetworkPolicy. The public namespace reaches the listeners, the model server and the internet. The public listener may route to an external provider such as OpenAI, Anthropic, Gemini or OpenRouter.
    subgraph LEGAL["legal: confidential"]
        LC["llm-client"]
    end
    subgraph DOCS["docs: public"]
        DC["llm-client"]
    end
    subgraph GW["agentgateway"]
        L1[":8081 llm-confidential"]
        L2[":8082 llm-internal"]
        L3[":8083 llm-public"]
    end
    OLL["contract-llm.ml-prod<br/>on-premises model"]
    OR["external provider (optional)<br/>OpenAI, Anthropic, Gemini,<br/>OpenRouter, Mistral, ..."]
    NET["internet"]

    LC --> L1
    LC -. "blocked by NetworkPolicy" .-> L3
    LC -. "blocked" .-> OLL
    LC -. "blocked" .-> NET
    DC --> L1
    DC --> L3
    L1 --> OLL
    L2 --> OLL
    L3 --> OLL
    L3 -. "publicProvider" .-> OR
    linkStyle 1,2,3 stroke:#d33,stroke-width:2px
```

Where the guardrails come from:

```mermaid
flowchart TB
    accTitle: Origin of the guardrails
    accDescr: team.yaml sets the namespace label, a Kyverno GeneratingPolicy creates the NetworkPolicy, and an external provider's API key flows from OpenBao through an ExternalSecret to the gateway backend.
    TY["teams/legal/team.yaml<br/>dataClass: confidential"] --> NS["namespace label<br/>data-class=confidential"]
    NS --> GP["Kyverno GeneratingPolicy"]
    GP --> NP["NetworkPolicy confidential-egress<br/>DNS, :8081, kagent, ate-system"]
    KEY["provider API key"] -- "bao kv put" --> BAO[("OpenBao")]
    BAO --> ES["ExternalSecret in Git<br/>(a reference, not the key)"]
    ES --> SEC["Secret external-llm-secret"]
    SEC --> BE["AgentgatewayBackend external<br/>openai, anthropic, gemini, openai-compatible"]
```

## The three enforcement layers

| Layer | Where | In this repository |
|---|---|---|
| 1. One listener per data class | agentgateway `Gateway`, `HTTPRoute`, `AgentgatewayBackend` | `catalog/platform-components/helm/agentgateway/templates/gateway.yaml` |
| 2. Admission policy | Kyverno `ValidatingPolicy` checks kagent `ModelConfig`s (`api.kagent.dev/v1alpha3`) in confidential namespaces | `ai-guardrails/templates/kagent.yaml`, switched on in example 05 (it needs kagent's CRDs). In example 05, kagent's `allowedNamespaces` and Substrate's inferred egress add two more checks for agents |
| 3. Network policy | Kyverno `GeneratingPolicy` creates a NetworkPolicy in every namespace labeled `data-class=confidential` | `ai-guardrails/templates/network.yaml` |

The gateway also has one **A2A listener per data class** (`a2a-confidential` :9081, `a2a-internal` :9082, `a2a-public` :9083) for agent-to-agent calls. They stay empty until example 05, which generates their routes and policies.

The namespace label comes from `teams/<team>/team.yaml` (example 01), so changing a team's data class is a reviewed commit.

Layers 2 and 3 both run in the cluster. After this example you see only layer 3 (`kubectl get generatingpolicies,networkpolicies -A`). The `ValidatingPolicy` of layer 2 appears after `05/1-agent-control-plane.sh`. There's no real CI pipeline here: examples 05 and 06 stand in for one with `kubectl apply --dry-run=server`, which runs the admission policies without storing anything. A real pipeline runs the same policy with the Kyverno CLI (`kyverno apply`) against the pull request.

## Learnings

- **Kyverno 1.20 removed the legacy `kyverno.io/v1` ClusterPolicy.** kubara's general catalog ships Kyverno 1.20, and its admission webhook rejects `ClusterPolicy` objects: *"Kyverno v1.20 removed execution of legacy kyverno.io policy types … Migrate to ValidatingPolicy, MutatingPolicy, GeneratingPolicy or ImageValidatingPolicy (policies.kyverno.io)"*. All policies in this repository use the CEL-based `policies.kyverno.io/v1` kinds. kubara's own `kyverno-policies` chart is a good reference for the syntax.
- **Agents never call a model server directly.** The routing test shows why: from `docs`, the model server is reachable directly, with no policy point, no telemetry, and no switch. From `legal`, only the gateway listener for its class works.
- **Network policy is the backstop.** A wrong manifest that slips through review still can't send a prompt anywhere else. kind's default CNI (kindnet) enforces NetworkPolicies, so you can watch this locally.
- **Kyverno only generates what it is allowed to.** Generating NetworkPolicies needs an aggregated ClusterRole for Kyverno's background controller (`rbac.kyverno.io/aggregate-to-background-controller`). Without it, the policy is accepted, but nothing is generated.
- **Secrets are references in Git.** kubara's local setup already runs OpenBao with a `ClusterSecretStore`. An external provider's key never touches the repository: `optional-external-provider.sh` writes it to OpenBao (`kv/agentgateway/<provider>`), and the `ExternalSecret` in the chart pulls it into the cluster.
- **The provider is a value, not an architecture.** OpenAI, Anthropic, and Gemini are native agentgateway providers. Everything with an OpenAI-compatible API (OpenRouter, Mistral, Groq, DeepSeek, a vLLM in another data center) uses the same `openai` shape with `host` and `path`. Switching providers is one commit to `config.yaml`, and only the public listener ever changes.
- **Kubernetes uses the `openai` provider shape for Ollama.** agentgateway's Kubernetes API has no dedicated Ollama provider. An OpenAI-compatible `host`/`port`/`path` works, and the client's `model` field passes through.
- **Gateway API versions:** kubara's bootstrap already installs Gateway API v1.6.1 CRDs (for Traefik). agentgateway v1.8.1 runs on them. Don't install a second copy of the CRDs.

## Versions tested

agentgateway v1.8.1 (`agentgateway.dev/v1alpha1`), Gateway API v1.6.1, Kyverno from kubara's general catalog 2026.50.2.
