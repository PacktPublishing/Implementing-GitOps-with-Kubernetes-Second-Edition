# Chapter 5 examples: GitOps at scale and multitenancy

Companion examples for *Chapter 5* of *Implementing GitOps with Kubernetes, 2nd edition*:
Git repository strategies, the app of apps approach, ApplicationSet generators, native
multitenancy with Argo CD projects, multitenancy with vCluster, and a service catalog.

Every example runs on a local lab: two kind clusters, Argo CD, a Gitea container as the Git
server, and a registry container with the sample app, which the lab builds itself. No GitHub
account, no cloud account, no external image account and no sudo are needed.

**Book and repository.** The book explains the approaches; this folder is the runnable version
of them. File names, resource names, image tags and variables follow the printed listings wherever
that works. Where the repository has to differ (repository URLs, chart versions, typos in the
listings), [Notes for readers of the printed book](#notes-for-readers-of-the-printed-book) explains
why and what to do. Use this table to find the example for a section:

| Book section | Example (part) |
|---|---|
| Understanding the App of Apps approach | [`chapter-5-the-app-of-apps-approach`](chapter-5-the-app-of-apps-approach/) (20) |
| The ApplicationSets approach (incl. progressive syncs, deletion safeguards) | [`chapter-5-the-app-of-apps-approach/applicationsets`](chapter-5-the-app-of-apps-approach/applicationsets/) (20) |
| Understanding multi-cluster management | No example (concepts); the lab has two registered clusters |
| Understanding effective Git repository strategies | [`chapter-5-effective-git-repository-strategies`](chapter-5-effective-git-repository-strategies/) (10). Environment per Git and Kargo: no example |
| Scaling with ApplicationSet generators | [`chapter-5-scale-with-applicationset-generators`](chapter-5-scale-with-applicationset-generators/) (30) |
| Building a service catalog for Kubernetes | [`chapter-5-building-a-service-catalog-for-kubernetes`](chapter-5-building-a-service-catalog-for-kubernetes/) (50) |
| Maintenance with GitOps at scale and KSC (Renovate) | [`renovate.json5`](chapter-5-building-a-service-catalog-for-kubernetes/renovate.json5), an example config (not active here) |
| Exploring multitenancy in Kubernetes | The tenant namespace files in [`chapter-5-native-multitenancy-with-argo-cd/dev-team-*`](chapter-5-native-multitenancy-with-argo-cd/) (40) |
| Exploring native multitenancy with Argo CD | [`chapter-5-native-multitenancy-with-argo-cd`](chapter-5-native-multitenancy-with-argo-cd/) (40) |
| Exploring multitenancy with vCluster and Argo CD | [`chapter-5-multitenancy-with-vcluster-and-argo-cd`](chapter-5-multitenancy-with-vcluster-and-argo-cd/) (60), steps 1 and 2 |
| … Step 3 (vKSC) and step 4 (Argo CD inside the vCluster) | [Guide: building a vKSC](chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/README.md) (70) |

## Using it with a coding agent

The folder is ready for Claude Code, Codex, Cursor, Copilot, or Gemini CLI: start the agent in
`chapter05/` and ask it to run or explain an example. It reads [AGENTS.md](AGENTS.md) (also through
`CLAUDE.md` and `GEMINI.md`) and [llms.txt](llms.txt). These scripts give it, and you, a reliable start:

```bash
cd chapter05
./doctor.sh      # preflight checks; --json for agents and CI
./status.sh      # which parts are set up, and the next command; --json
./run-all.sh     # everything in order, or a selection: ./run-all.sh 10,40 or 20-40; --list
./validate.sh    # offline checks: YAML, kustomize, Helm renders, scripts (no cluster)
```

## Requirements

Docker with about 8 GB of memory, kind, kubectl, helm, git, curl, jq, yq (mikefarah v4), and the
vcluster CLI for parts 60 and 70. Tested on macOS (arm64) with Docker 29, kind 0.33, Kubernetes 1.37,
Argo CD 3.6.7, vcluster 0.38.1 and macOS Bash 3.2 (`/bin/bash`) on 1 January 2027. A full `./run-all.sh` from a
fresh lab (all parts 00-70, including the image build) took about 7 minutes with warm image caches; expect 15-30 minutes on a first run.

The sample app `simple-webapp` is in [`00-lab/simple-webapp/`](00-lab/simple-webapp/README.md) (a few
lines of Python). `00-lab/up.sh` builds it for your CPU architecture and pushes it to the lab registry
as `localhost:18550/simple-webapp` with the tags the book prints: `1.0.1-stable`, `1.1.5-new-ui` and
`1.1.4-feature-login`. It shows its version, the colour from `UI_X_COLOR` and the `SUBSCRIPTION_TIER`.

## The lab

```bash
cd chapter05
00-lab/up.sh       # kind clusters ch05 and ch05-prod, Gitea, registry + simple-webapp, Argo CD (about 3 minutes)
00-lab/down.sh     # removes both clusters, the ch05-* containers, the simple-webapp images and .work/
```

| What | Where | Login |
|---|---|---|
| Argo CD UI | http://127.0.0.1:18580 | `admin`, password in `.work/credentials.env` |
| Gitea | http://127.0.0.1:18530 (from the clusters: http://ch05-gitea:3000) | `gitops`, password in `.work/credentials.env` |
| Registry | `localhost:18550` (container `ch05-registry`; the kind nodes map it to http://ch05-registry:5000) | none |
| Clusters | contexts `kind-ch05` (Argo CD calls it `in-cluster`, label `env=dev`) and `kind-ch05-prod` (label `env=prod`) | kind admin |

**Why Gitea.** The manifests here point at
`https://github.com/PacktPublishing/Implementing-GitOps-with-Kubernetes-Second-Edition.git` (HTTPS, so
no SSH key is needed; in your own setup, use your own repository). The lab
pushes this folder to Gitea under the same path (`chapter05/...`) and rewrites only the repository URL
when it applies a manifest. So the files you read here contain no lab settings, and the examples
run without a GitHub account. A few settings that only make sense on a laptop (NodePort instead of
LoadBalancer, an in-memory DNS provider, the lab Argo CD settings) are merged into the Gitea copy from
[`00-lab/overlay/`](00-lab/README.md). Each overlay file says why it exists.

## Examples

Run every example from its folder. The scripts find their own paths, so they also work from elsewhere.
Every `run.sh` is idempotent, and `run.sh clean` removes what it created. Exception: the service
catalog's `clean` deletes only its ApplicationSets and keeps the Applications (Argo CD manages itself).

### 10 – Effective Git repository strategies

Folder: [`chapter-5-effective-git-repository-strategies`](chapter-5-effective-git-repository-strategies/).
Book section: *Understanding effective Git repository strategies* (environment branches, folders for environments).

```bash
cd chapter05/chapter-5-effective-git-repository-strategies
./run.sh
```

| What it does | What to look at |
|---|---|
| Pushes `environment-branches/simple-webapp/<env>-deployment.yaml` as branches `qa`, `stage`, `prod` of a Gitea repository; the ApplicationSet `env-branches` deploys one branch per environment | Namespaces `branches-qa/stage/prod` with 1, 2, 3 replicas |
| The ApplicationSet `env-folders` (Git directory generator) deploys `folders-for-environments/overlays/*` | Namespaces `folders-qa/stage/prod`, each with its own tag (`1.1.5-new-ui`, `1.1.4-feature-login`, `1.0.1-stable`) and `UI_X_COLOR` |
| Change 1: `1.1.5-new-ui` on branch `qa` only | Only `branches-qa` changes. stage and prod need a merge or cherry-pick per branch |
| Change 2: one commit to `base/` | All three `folders-*` environments change at once |

| File | Purpose |
|---|---|
| `environment-branches/simple-webapp/*.yaml` | The deployment per environment branch |
| `folders-for-environments/base`, `overlays/*` | Kustomize base and one overlay per environment |
| `argocd/*.yaml` | Added for the lab: the two ApplicationSets that deploy both strategies |

The base and the overlays match the book listings (tags, `UI_X_COLOR`, `SUBSCRIPTION_TIER`,
`labels` with `includeSelectors: true`). Only the registry prefix differs: `localhost:18550/` instead
of `ghcr.io/la-cc/`. The book shows no prod overlay; this one uses `1.0.1-stable` and `darkgreen`.

### 20 – The app of apps approach

Folder: [`chapter-5-the-app-of-apps-approach`](chapter-5-the-app-of-apps-approach/).
Book sections: *Understanding the App of Apps approach* and *The ApplicationSets approach*.

```bash
cd chapter05/chapter-5-the-app-of-apps-approach
./run.sh
```

| What it does | What to look at |
|---|---|
| `app-of-app/application.yaml`: one Application, one folder (`recurse: false`) | Namespace `app-of-app`: one Deployment and Service |
| `app-of-apps/application.yaml`: one Application, a folder tree (`recurse: true`) | Namespace `app-of-apps`: `simple-webapp-1..3` |
| `applicationsets/simple-webapp-applicationset.yaml`: cluster generators for `env=dev/staging/prod`, RollingSync, deletion safeguards | `in-cluster-simple-webapp` syncs first (step 1), `ch05-prod-simple-webapp` after it is Healthy (step 3). No cluster has `env=staging`, so step 2 is empty |

Fixed: the ApplicationSet pointed at `app-of-app/simple-webapp` and deployed into the `argocd`
namespace. It now uses its own `applicationsets/simple-webapp` folder and the namespace `simple-webapp`,
as the book describes. The book's listing selects only `env: prod`; this file has generators for dev,
staging and prod, so the RollingSync steps have something to roll through.
RollingSync needs `applicationsetcontroller.enable.progressive.syncs: true`, which the lab sets.

### 30 – Scale with ApplicationSet generators

Folder: [`chapter-5-scale-with-applicationset-generators`](chapter-5-scale-with-applicationset-generators/).
Book section: *Scaling with ApplicationSet generators*.

```bash
cd chapter05/chapter-5-scale-with-applicationset-generators
./run.sh
```

| What it does | What to look at |
|---|---|
| One ApplicationSet with two cluster generators (`env=dev`, `env=prod`) | Two Applications: `in-cluster-traefik` and `ch05-prod-traefik` |
| Multi-source: the umbrella chart plus `$valuesRepo/.../custom/traefik/values.yaml` | The Traefik pods request `300m` CPU (custom values), not `250m` (umbrella defaults) |

Files: `traefik-applicationset-example/Chart.yaml` (umbrella chart; the Traefik chart version is kept current),
`values.yaml` (defaults), `custom/traefik/values.yaml` (overrides), `traefik-applicationset.yaml`.

The service catalog (part 50) has the ApplicationSet `ingress-traefik`. It generates the same
Application `in-cluster-traefik` and the same Helm release, so the two cannot run together: part 50
deletes this ApplicationSet, and this part deletes `ingress-traefik`. Run part 50 again afterwards,
because part 60 needs its Traefik.

### 40 – Native multitenancy with Argo CD

Folder: [`chapter-5-native-multitenancy-with-argo-cd`](chapter-5-native-multitenancy-with-argo-cd/).
Book sections: *Exploring multitenancy in Kubernetes* and *Exploring native multitenancy with Argo CD* (projects, apps in any namespace, impersonation).

```bash
cd chapter05/chapter-5-native-multitenancy-with-argo-cd
./run.sh
```

| What it does | What to look at |
|---|---|
| Applies the book files for `dev-team-a` and `dev-team-b`: namespace (Pod Security `restricted`), ResourceQuota, default-deny NetworkPolicy, RBAC, AppProject, application initializer | Both initializers Synced and Healthy, project `dev-team-a` / `dev-team-b` |
| The team repositories are private Gitea repositories. Their credential is sealed with `kubeseal` and applied as a SealedSecret with the same name and labels as `gitrepository-sealed.yaml` | The controller unseals it into `argocd/application-dev-team-*`, and Argo CD can clone |
| Team A tries to break out with Applications in its own namespace (`lab-tests/`) | All six are refused: other namespace, other repository, the `default` project, a ResourceQuota (blacklist), an Application created by a team app (blacklist), and a RoleBinding to `cluster-admin` (refused by Kubernetes, because the sync runs as `dev-team-a-deployer`) |
| `secret-store.yaml`, `external-secret.yaml`, `gitrepository-sealed.yaml` | Server-side dry run against the real CRDs |

| File | Purpose |
|---|---|
| `dev-team-*/*.yaml` | Tenant files of the platform team, one set per team |
| `lab-team-repo/` | Added for the lab: content of the team repositories (see its README) |
| `lab-tests/` | Added for the lab: the break-out attempts |

Fixed: `rbac.yaml` now creates the `dev-team-*-deployer` service account and its RoleBinding, which
the project's `destinationServiceAccounts` refers to. Without it every sync fails. The AppProject now also
blacklists `ApplicationSet`, as the book's listing does.

Blacklist and apps in any namespace: the project blacklists `Application`, so no app of the project can
create further Applications. `sourceNamespaces` is about something else: Application objects that already
live in the team namespace (created by a platform-owned app or by people with RBAC there) may use this
project and run as the team's deployer service account. The comment in the AppProject explains both,
and how to allow a team-managed app of apps instead.

Not run, and why: the Azure Key Vault `SecretStore` and the `ExternalSecret` need an Azure subscription
and workload identity (dry run only). The `encryptedData` in `gitrepository-sealed.yaml` is shortened
placeholder ciphertext that no controller can decrypt; the lab seals a real credential instead.

Seen in testing:

- `application.sync.impersonation.enabled: "true"` is global. With the default enforcement, every
  project without `destinationServiceAccounts` fails with *no matching service account found*, the
  `default` project included. The lab sets `application.sync.impersonation.enforced: "false"`, so other
  projects keep the controller's account.
- With client-side apply, Argo CD 3.6.7 runs `kubectl auth reconcile` for RBAC objects, which panics
  under impersonation (*nil pointer dereference*). The RoleBinding is still not created. The test uses
  `ServerSideApply=true`, which shows the real *forbidden* error.
- The team namespaces enforce Pod Security `restricted` and the quota counts limits. A team workload
  needs a numeric `runAsUser`, `runAsNonRoot`, a seccomp profile, dropped capabilities, and resource limits
  (see `lab-team-repo/applicationset/deployment.yaml`).

### 50 – Building a service catalog

Folder: [`chapter-5-building-a-service-catalog-for-kubernetes`](chapter-5-building-a-service-catalog-for-kubernetes/).
Book sections: *Building a service catalog for Kubernetes* and *Maintenance with GitOps at scale and KSC*.

```bash
cd chapter05/chapter-5-building-a-service-catalog-for-kubernetes
./run.sh validate   # render every catalog chart, no cluster needed
./run.sh
```

| What it does | What to look at |
|---|---|
| Four ApplicationSets (`argocd`, `cert-manager`, `external-dns`, `ingress-traefik`) select clusters by labels (`env`, `core-basic`, `security-basic`) | `in-cluster` gets four Applications; `ch05-prod` gets none (no `core-basic` label) |
| Umbrella chart per service (`system/`, `security/`, `dns/`, `networking/`, `optimization/`) plus per-cluster values in `cluster/<cluster name>/...` | `in-cluster-argocd`: Argo CD now manages itself (2 server replicas from `system/argocd/values.yaml`) |
| `run.sh validate` also renders `external-secrets`, `kyverno` and `vcluster`, which have no ApplicationSet | All render |

Fixed:

- All four ApplicationSets now set `ignoreMissingValueFiles: true`. Before, a cluster without an override
  file (there is no `cluster/in-cluster/system/argocd/values.yaml`) failed with *missing value file*.
- `system/argocd/templates/ingress.yaml` pointed at a Service `argocd` (the chart creates `argocd-server`)
  and wrote the certificate into `argocd-secret`, which holds Argo CD's own settings. It now uses
  `<release>-server`, port `http`, `spec.ingressClassName`, and the Secret `argocd-server-tls`; Argo CD
  runs with `server.insecure: true` because TLS ends at Traefik.
- `dns/external-dns/values.yaml`: chart 1.21+ refuses to render without `policy`; set to `upsert-only`.
- `security/kyverno/values.yaml`: Kyverno refuses `replicas: 0`; now 1 per controller.
- `optimization/vcluster`: the IngressRouteTCP template failed with a nil pointer when `service` was not
  set; defaults added. The container security context now sets `runAsUser`/`runAsGroup` 12345, because the
  chart default (0) made the kubelet refuse the pod.
- Chart versions are kept current (see each `Chart.yaml`; tested versions on 1 January 2027: argo-cd 10.21.2,
  cert-manager v1.22.0, external-dns 1.24.0, traefik 43.4.0, vcluster 0.38.1, external-secrets 2.15.0, kyverno 3.10.0).
- `applicationsets/cert-mananger-applicationset.yaml` was renamed to `cert-manager-applicationset.yaml`.
- `applicationsets/traefik-applicationset.yaml` was renamed to `traefik-ingress-applicationset.yaml`, and the
  ApplicationSet to `ingress-traefik`, as in the book. The generated Applications keep the name `<cluster>-traefik`.

Maintenance: [`renovate.json5`](chapter-5-building-a-service-catalog-for-kubernetes/renovate.json5) is an example
Renovate configuration for a catalog repository (helmv3 for `Chart.yaml`, helm-values for image tags, security
updates auto-merged after CI, major bumps reviewed). Renovate reads its config from the repository root, so it
is not active in this repository; copy it to the root of your own catalog repository.

Not in this folder: only `argocd`, `cert-manager`, `external-dns` and `traefik` have ApplicationSets
(`external-secrets`, `kyverno` and `vcluster` are charts only). The monitoring and storage stacks of the book's
label table are an illustration.

Not run, and why: the Let's Encrypt `ClusterIssuer` (`letsencrypt: false`, needs a public DNS name),
the Argo CD Ingress with a real certificate (no DNS name; the lab overlay turns the Ingress off),
external-dns against a real provider (needs cloud credentials; the lab uses the in-memory provider),
and the `external-secrets` chart's `ServiceMonitor` (needs the Prometheus Operator CRDs). All of them
render with `run.sh validate`.

### 60 – Multitenancy with vCluster and Argo CD

Folder: [`chapter-5-multitenancy-with-vcluster-and-argo-cd`](chapter-5-multitenancy-with-vcluster-and-argo-cd/).
Book section: *Exploring multitenancy with vCluster and Argo CD* (steps 1 and 2).

```bash
cd chapter05/chapter-5-multitenancy-with-vcluster-and-argo-cd
./run.sh            # run part 50 first: it uses the catalog's vcluster chart and Traefik
```

| What it does | What to look at |
|---|---|
| Two Applications deploy the catalog's `optimization/vcluster` chart with team values from `cluster/vcluster-team-*/` | StatefulSet, ResourceQuota, LimitRange and IngressRouteTCP in `vcluster-team-a` and `-b` |
| Creates a namespace and a Deployment inside `vcluster-team-a` | Team B's vCluster does not see it; the host sees only the synced pod, not the namespace |
| Runs `bonus/connect_vcluster_fleet.sh` and calls each vCluster API through Traefik TLS passthrough on https://127.0.0.1:18543 with SNI `vcluster-a.example.com` | The API answers, and the certificate is valid for the extra SAN |

Fixed: `bonus/connect_vcluster_fleet.sh` used `mapfile` (not in macOS Bash 3.2), switched your current
kubeconfig context, looked for Ingress objects (the chart uses IngressRouteTCP), assumed the vCluster
is named `vcluster`, and used CLI flags that vcluster 0.38 no longer has. It now reads the IngressRouteTCP
objects and writes one kubeconfig per vCluster with `vcluster connect --print`.

The `cluster/vcluster-team-*/rbac.yaml` and `networkpolicy-deny-ingress.yaml` files are not applied:
the second source in `vcluster-application.yaml` is commented out (as in the book's listing). Note that the
deny-ingress policy would also block Traefik from reaching the vCluster API.

Steps 3 and 4 of the book (a virtual service catalog, and an Argo CD inside each vCluster) are part 70.

### 70 – Virtual service catalog (vKSC)

Folder: [`chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc`](chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/).
Book section: *Exploring multitenancy with vCluster and Argo CD*, steps 3 and 4. The folder's
[README](chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/README.md) is the guide to building a vKSC.

```bash
cd chapter05/chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc
./run.sh argocd     # run part 60 first; ./run.sh alone skips step 4
```

| What it does | What to look at |
|---|---|
| Registers `vcluster-team-a` in the host Argo CD as a cluster Secret with labels `env=vdev`, `core-basic`, `security-basic` (the declarative form of `argocd cluster add … --label env=vdev`) | `cluster-vcluster-team-a` in the cluster list; the catalog ApplicationSets (env=dev/prod) ignore it |
| Step 3: the ApplicationSet `vksc-cert-manager` deploys the catalog's cert-manager chart into the vCluster | `vcluster-team-a-cert-manager` Synced and Healthy; cert-manager CRDs in team A's vCluster, none in team B's |
| Step 4: the label `argocd=enabled` lets `vksc-argocd` deploy the catalog's Argo CD chart into the vCluster | `vcluster-team-a-argocd` Synced and Healthy; Argo CD runs inside `vcluster-team-a` |

## Notes for readers of the printed book

The printed chapter and this folder differ in the places below. Page numbers refer to the chapter PDF.

| Page | The book shows | The repository | What you do |
|---|---|---|---|
| 2 | Examples follow the `chapter05/<section>` pattern | Same pattern; the table at the top maps each section to its folder | Use the table |
| 5, 7, 11, 37, 51 | `repoURL: 'git@github.com:PacktPublishing/…'` and paths such as `./chapter05/chapter-5-…` | HTTPS URL (no SSH key needed) and the same paths. The lab rewrites the URL to its Gitea | In your own setup, use your own repository URL and your own paths |
| 7 | `repoURL: ' git@…'` with a space after the quote; ` destination:` indented one space | [`app-of-apps/application.yaml`](chapter-5-the-app-of-apps-approach/app-of-apps/application.yaml) is valid YAML | Remove the space and indent `destination:` like `source:` |
| 8 | Sync with impersonation "introduced as a beta feature in v3.5.0" | The lab uses it with Argo CD 3.6 | Matches the Argo CD docs ("Beta Feature (Since v3.5.0)"); check the docs for your release |
| 11-12 | ApplicationSet with one generator (`env: prod`) | [`simple-webapp-applicationset.yaml`](chapter-5-the-app-of-apps-approach/applicationsets/simple-webapp-applicationset.yaml) has generators for dev, staging and prod plus RollingSync, so the steps have something to roll through | Nothing; the book's version is a subset |
| 26, 28, 29 | `ghcr.io/la-cc/simple-webapp:1.0.1-stable`, `:1.1.5-new-ui`, `:1.1.4-feature-login` | Same tags and `UI_X_COLOR`, but `localhost:18550/simple-webapp`: the lab builds the image itself, so nothing depends on an external account | Only the registry prefix differs. For your own cluster, build [`00-lab/simple-webapp`](00-lab/simple-webapp/README.md) and push it to your registry |
| 28 | `kustomize build overlays/qa` from `folders-for-environments` | Works as printed (`kubectl kustomize overlays/qa` also works) | Nothing |
| 31 | Traefik dependency `version: 40.3.0` | Newer (see [`Chart.yaml`](chapter-5-scale-with-applicationset-generators/traefik-applicationset-example/Chart.yaml)); chart versions are kept current. Chart 43 moved the service type to `service.spec.type` | Use the repository's version, or pin one that you tested |
| 31-32 | Extract of `traefik-applicationset.yaml` with `project: test-cluster-local`, an empty `repoURL:` and `…/custom/traefik/values.yaml` | The complete file: `project: default`, the real URL, the full `$valuesRepo/…/custom/traefik/values.yaml` path | Create an AppProject `test-cluster-local` if you want to use it; fill in your repository URL |
| 34 | `traefik-ingress-applicationset.yaml` with `name: ingress-traefik` | Same file and name in the service catalog. The generators example of p. 31 keeps `traefik-applicationset.yaml` | Nothing |
| 36 | "a templates folder under managed and cert-manager" | There is no `managed` folder: the wrapper chart is `security/cert-manager/` and the template is [`security/cert-manager/templates/clusterissuer.yaml`](chapter-5-building-a-service-catalog-for-kubernetes/security/cert-manager/templates/clusterissuer.yaml) | Read "managed" as the folder of your wrapper charts |
| 37 | "create kustomize.dns.external-dns-secrets with your root-ca.yaml" | The folder [`kustomize/dns/external-dns-secrets/`](chapter-5-building-a-service-catalog-for-kubernetes/kustomize/dns/external-dns-secrets/) with `root-ca.yaml`. The dots in the book stand for `/` | Create the folder; seal `root-ca.yaml` before you commit it |
| 48 | "With sourceNamespaces, dev-team-a may now commit Application manifests into its own namespace via plain GitOps" | The AppProject blacklists `Application` and `ApplicationSet` (p. 45). So the team's own apps cannot create Applications: part 40 shows the refusal (`nested-app`). `sourceNamespaces` lets Applications that already live in `dev-team-a` use the project, for example ones synced by a platform-owned app | For a team-managed app of apps, remove `Application` from the blacklist and give the deployer service account RBAC on `applications.argoproj.io`. The comment in [`argocd-project-dev-team-a.yaml`](chapter-5-native-multitenancy-with-argo-cd/dev-team-a/argocd-project-dev-team-a.yaml) explains it |
| 51 | Commented source `./chapter05chapter-5-…` (missing `/`) | `./chapter05/chapter-5-…`, still commented out | Add the `/` if you enable it |
| 52 | "we'll deploy … networkpolicy-deny-ingress.yaml and rbac.yaml" | The files exist in `cluster/vcluster-team-*/`, but the source that deploys them is commented out, as in the book's listing. A deny-all ingress policy also blocks Traefik from the vCluster API | Enable the source, and allow ingress from the `traefik` namespace |
| 53 | `argocd cluster add vcluster_vcluster-team-a …` | The context name depends on how you connected (`vcluster connect` names it `vcluster_<name>_<namespace>_<host-context>`). Part 70 registers the vCluster with a cluster Secret instead | Check the name with `kubectl config get-contexts`; see the [vKSC guide](chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/README.md) |
| 53 | "This guide provides detailed instructions … into building a vKSC" | The guide is [`vksc/README.md`](chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/README.md), runnable as part 70 | Read the guide |
| 33-35 | Table 5.1 lists monitoring, storage, Falco, Sealed Secrets and more | Only `argocd`, `cert-manager`, `external-dns` and `traefik` have ApplicationSets | The table is an illustration; add services the same way |

## Folders

| Path | What |
|---|---|
| `00-lab/` | Lab scripts, pinned versions, the Gitea overlay ([README](00-lab/README.md)), the sample app `simple-webapp/` |
| `chapter-5-*/` | The examples, one folder per book section; each has a `run.sh` |
| `doctor.sh`, `status.sh`, `run-all.sh`, `validate.sh` | Preflight, progress, run everything, offline checks |
| `.work/` | Generated credentials, clones, sealed secrets, vCluster kubeconfigs (git-ignored) |
