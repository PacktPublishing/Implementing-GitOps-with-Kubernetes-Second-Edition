# Chapter 12. Secrets, Identity, and Policy in GitOps

Companion code for *Implementing GitOps with Kubernetes, 2nd Edition*.

The chapter explains the reasoning, the trade-offs and the design decisions.
**This README holds the full step-by-step walkthrough**, for AKS and EKS, so
that it can be followed at a terminal and corrected as the tools move.

---

## What changed since the first edition

The first edition (`chapter13` in this repository, kept unchanged for
reference) treated security as a set of add-ons. This edition treats secrets,
identity and policy as one system that is delivered through GitOps itself.

| | First edition | Second edition |
|---|---|---|
| Argo CD | 2.10 | 3.x (RBAC changes from 3.0 applied) |
| Kyverno | 1.11, `kyverno.io/v1 ClusterPolicy` | 1.20, `policies.kyverno.io/v1 ValidatingPolicy` (CEL); legacy types no longer execute |
| OPA | mentioned only | Gatekeeper 3.23 ConstraintTemplate example |
| Native admission | not covered | `ValidatingAdmissionPolicy` (GA in Kubernetes 1.30) |
| ESO | 0.9.13, `external-secrets.io/v1beta1` | 2.13.0, `external-secrets.io/v1` |
| Sealed Secrets | chart 2.15.0 | chart 2.20.0 (controller v0.40.0) |
| SOPS | not covered | SOPS + age / Azure Key Vault / AWS KMS with Flux |
| ESO authentication | client ID + secret | Entra Workload ID (AKS), EKS Pod Identity + per-namespace role + session tags (EKS) |
| Who may create a SecretStore | anyone with `edit` | platform only; tenants get ExternalSecret rights, a Kyverno policy guards every store |
| Argo CD hub | Cockpit cluster, local admin | Self-managed Argo CD 3.6 on the Chapter 8 AKS cluster, Entra SSO with Workload ID (no client secret) |
| Argo CD cluster credentials | never-expiring bearer token | AKS hub to EKS through AWS web-identity federation (no AWS key), `argocd-k8s-auth azure` for further AKS spokes |
| Sync identity | Argo CD controller (cluster-admin) | Sync impersonation: every project syncs as a named service account |
| Pull-secret fan-out | ESO + Kyverno generate | ESO `ClusterExternalSecret` |
| ApplicationSets | legacy templating, `repoURL … .gitt` | `goTemplate: true`, fixed URLs, dedicated AppProject |
| Policy exceptions | not covered | Delivered from Git; a policy rejects exceptions without owner, ticket or a future expiry date |
| PR gates | not covered | gitleaks, YAML-parsing plaintext check, Kyverno CLI; SHA-pinned actions, checksum-verified tools, matching pre-commit hooks |
| Scanning | KubeClarity (archived Oct 2024) | out of scope; see chapter text |

---

## Layout

```
chapter12/
├── hub/
│   ├── iac/                Entra SSO app (Workload ID), AWS OIDC provider + role, EKS access entry
│   ├── argocd/             Argo CD 3.6.0 on AKS (Kustomize), cluster declarations, self-management
│   └── spoke-bootstrap/    Sync identity and hub-reader RBAC for every managed cluster
├── applicationsets/        Platform security baseline delivered to every cluster
├── secrets/
│   ├── sealed-secrets/     Encrypt-in-Git, cluster-bound key
│   ├── sops/               Encrypt-in-Git, KMS- or age-wrapped key, Flux decryption as a tenant
│   └── external-secrets/   Reference-in-Git: operator, stores per cloud, portable ExternalSecret
├── identity/
│   ├── argocd/             Tenant AppProject, tenant deployer, extra AKS spoke example
│   └── flux/               Multi-tenancy lockdown (incl. Flux 2.10 object-identity RBAC) and a tenant
├── policy/
│   ├── kyverno/            Engine chart, CEL policies, overlays, exceptions, CLI tests
│   ├── gatekeeper/         The same rule written for OPA Gatekeeper
│   └── admission/          Kubernetes-native ValidatingAdmissionPolicy
├── iac/
│   ├── azure/              Key Vault, managed identities, federated credentials, AKS audit log
│   └── aws/                Pod Identity association, per-namespace ABAC roles
└── ci/                     PR gates, CODEOWNERS, pre-commit config, plaintext check (copy to repo root)
```

---

## Prerequisites

* The AKS and/or EKS clusters from **Chapter 8** (`chapter08/iac`). This chapter
  adds to them; it does not create new clusters.
* Rights to create an Entra ID application registration in your tenant and an
  IAM OIDC provider and role in your AWS account.
* Nothing else: step 0 installs a small, self-managed Argo CD hub on the
  Chapter 8 AKS cluster. It is separate from the managed EKS capability for
  Argo CD that Chapter 8 uses for the weather-app; the two coexist.
* CLIs: `kubectl`, `helm` 3.x or 4.x, `argocd` 3.x, `flux` 2.9+, `kubeseal`
  0.40+, `sops` 3.13+, `age`, `kyverno` 1.20, Terraform 1.9+ or OpenTofu,
  `az` and/or `aws`. Optional: `pre-commit`.

> **Cost warning.** Key Vault and Secrets Manager charge per secret and per
> 10,000 operations. Clean up at the end (see below).

---

## Walkthrough

### 0. The Argo CD hub on AKS

Chapter 8 runs Flux on AKS and the managed EKS capability for Argo CD on EKS.
Neither can carry this chapter's SSO, RBAC and impersonation settings, and the
EKS capability cannot target AKS, so Chapter 12 adds a self-managed Argo CD
3.6.0 hub to the AKS cluster. It manages itself (in-cluster, labelled
`environment=development`) and the EKS cluster (`environment=production`).

```
Entra ID ──(SSO, Workload ID, no client secret)──► argocd-server
AKS issuer ──(projected token, aud sts.amazonaws.com)──► AWS STS ──► argocd-hub role
argocd-hub role ──(EKS access entry, group argocd-hub)──► read + impersonate on EKS
every sync ──(impersonation)──► argocd-impersonation:platform-installer / team-a-deployer
```

**0.1 Identities** (Entra app + federated credential, IAM OIDC provider + role,
EKS access entry):

```bash
cd chapter12/hub/iac
tofu init && tofu apply
TENANT_ID=$(tofu output -raw tenant_id)
CLIENT_ID=$(tofu output -raw argocd_client_id)
ROLE_ARN=$(tofu output -raw argocd_hub_role_arn)
cd ../argocd
grep -rl REPLACE_WITH_ install clusters | xargs sed -i.bak \
  -e "s#REPLACE_WITH_TENANT_ID#$TENANT_ID#" \
  -e "s#REPLACE_WITH_ARGOCD_CLIENT_ID#$CLIENT_ID#" \
  -e "s#REPLACE_WITH_ARGOCD_HUB_ROLE_ARN#$ROLE_ARN#"
read -r EKS_ENDPOINT EKS_CA < <(aws eks describe-cluster --name eks-gitops-ch08 \
  --query 'cluster.[endpoint,certificateAuthority.data]' --output text)
sed -i.bak -e "s#REPLACE_WITH_EKS_ENDPOINT#$EKS_ENDPOINT#" \
  -e "s#REPLACE_WITH_BASE64_CA#$EKS_CA#" clusters/eks-gitops-ch08.yaml
rm -f install/*.bak clusters/*.bak
```

Replace the two `REPLACE_WITH_*_GROUP_ID` values in
`install/argocd-rbac-cm.yaml` with the object IDs of your Entra ID platform-admin
and auditor groups, and assign those groups to the `argocd-gitops-ch12`
enterprise application. Commit and push these values to your fork: the hub
reconciles itself from Git, so local edits that are not pushed are reverted.

**0.2 Register EKS as a spoke** (once, with your own EKS admin credentials):

```bash
kubectl --context eks-gitops-ch08 apply -k chapter12/hub/spoke-bootstrap
```

**0.3 Bootstrap the hub** (once, with your Entra ID credentials on AKS):

```bash
kubectl --context aks-gitops-ch08 apply --server-side --force-conflicts \
  -k chapter12/hub/argocd
kubectl --context aks-gitops-ch08 -n argocd rollout status statefulset/argocd-application-controller
kubectl --context aks-gitops-ch08 -n argocd delete secret argocd-initial-admin-secret --ignore-not-found
```

From now on the `argocd-hub` Application reconciles `chapter12/hub/argocd`,
including the ApplicationSets in `applicationsets/`. Reach the UI with:

```bash
kubectl --context aks-gitops-ch08 -n argocd port-forward svc/argocd-server 8080:443
argocd login localhost:8080 --sso --grpc-web
argocd cluster list     # aks-gitops-ch08 (in-cluster) and eks-gitops-ch08: Successful
```

> The hub's own identity on EKS can only read and impersonate
> (`spoke-bootstrap/hub-reader.yaml`). Every write is made as the service
> account named in the AppProject's `destinationServiceAccounts`.

### 1. Cloud identity for ESO

The Azure apply also sends the AKS `kube-audit-admin` log to the Chapter 8
Log Analytics workspace (Kubernetes audit evidence). On EKS, the Chapter 8
module already enables the `audit` control-plane log in CloudWatch.

Each identity can read exactly one secret (Azure) or only the secrets tagged
with its own namespace (AWS). Tenants cannot create or change SecretStores:
the ESO chart no longer aggregates store rights into `edit`, and the
`restrict-secret-stores` policy rejects any store that tries to borrow another
namespace's identity.

**Azure** (two applies: a role assignment on a secret needs the secret to exist)

```bash
cd chapter12/iac/azure
export TF_VAR_subscription_id=$ARM_SUBSCRIPTION_ID TF_VAR_tenant_id=$ARM_TENANT_ID
tofu init
tofu apply -target=azurerm_key_vault.app -target=azurerm_role_assignment.operator
sleep 120   # RBAC propagation for your Key Vault Secrets Officer assignment

VAULT=$(az keyvault list -g gitops-ch08-rg --query "[?starts_with(name,'kv-gitops-ch12')].name" -o tsv)
az keyvault secret set --vault-name "$VAULT" \
  --name weather-app-db --value "$(openssl rand -base64 24)" -o none
az keyvault secret set --vault-name "$VAULT" \
  --name platform-registry-dockerconfig --file ~/.docker/config.json -o none

tofu apply
cd ../../secrets/external-secrets
# -i.bak works with both GNU sed (Linux) and BSD sed (macOS).
sed -i.bak -e "s/REPLACE_WITH_CLIENT_ID/$(tofu -chdir=../../iac/azure output -raw eso_reader_client_id)/" \
  -e "s/REPLACE_WITH_TENANT_ID/$ARM_TENANT_ID/" stores/azure/serviceaccount.yaml
sed -i.bak -e "s/REPLACE_WITH_PLATFORM_CLIENT_ID/$(tofu -chdir=../../iac/azure output -raw eso_platform_client_id)/" \
  -e "s/REPLACE_WITH_TENANT_ID/$ARM_TENANT_ID/" platform/serviceaccount-azure.yaml
sed -i.bak "s/REPLACE_WITH_VAULT_NAME/$VAULT/" \
  stores/azure/secretstore.yaml platform/clustersecretstore-azure.yaml
rm -f stores/azure/*.bak platform/*.bak
```

**AWS** (one role per tenant namespace, listed in `tenant_namespaces`)

```bash
cd chapter12/iac/aws
tofu init && tofu apply
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

aws secretsmanager create-secret --name weather-app-db \
  --secret-string "$(openssl rand -base64 24)" \
  --tags Key=namespace,Value=weather-app
aws secretsmanager create-secret --name platform-registry-dockerconfig \
  --secret-string file://$HOME/.docker/config.json

sed -i.bak "s/ACCOUNT_ID/$ACCOUNT_ID/" \
  ../../secrets/external-secrets/stores/aws/secretstore.yaml \
  ../../secrets/external-secrets/platform/clustersecretstore-aws.yaml
rm -f ../../secrets/external-secrets/stores/aws/*.bak ../../secrets/external-secrets/platform/*.bak
```

`tofu output tenant_writer_policy_arns` lists one IAM policy per namespace.
Attach it to the role a team (or its pipeline) uses to write secrets: it can
create and tag secrets only for its own namespace and can never remove the
`namespace` tag. ABAC is only as strong as the tags.

### 2. The platform baseline

Already delivered: the hub's own kustomization includes `applicationsets/`.

```bash
argocd app list -p platform-security
```

Expected: `external-secrets-aks-gitops-ch08`, `external-secrets-eks-gitops-ch08`,
`kyverno-aks-gitops-ch08` (development overlay, Audit) and
`kyverno-eks-gitops-ch08` (production overlay, Deny), all `Synced` and `Healthy`.

### 3. Store and ExternalSecret

```bash
# AKS
kubectl apply -k chapter12/secrets/external-secrets/stores/azure
# EKS
kubectl apply -k chapter12/secrets/external-secrets/stores/aws

# Both: the same file
kubectl apply -k chapter12/secrets/external-secrets/app
kubectl -n weather-app get externalsecret weather-db
```

Expected: `STATUS SecretSynced`, `READY True`. In production these
directories are reconciled by Argo CD or Flux, not applied by hand.

### 4. Encrypt-in-Git alternatives

* **Sealed Secrets**: see `secrets/sealed-secrets/README.md`.
* **SOPS with Flux** (AKS only: the Chapter 8 EKS cluster runs Argo CD, not
  Flux). The example runs as a tenant of `weather-app`, with its own
  GitRepository and service account (`secrets/sops/flux-tenant.yaml`), so it
  works with the AKS Flux extension and its `multiTenancy.enforce` setting.

```bash
kubectl config use-context aks-gitops-ch08
age-keygen -o age.agekey                     # the cluster's key
AGE_PUB=$(age-keygen -y age.agekey)
age-keygen -o breakglass.agekey              # keep this one offline only
BG_PUB=$(age-keygen -y breakglass.agekey)
kubectl -n weather-app create secret generic sops-age --from-file=age.agekey
# Keep both private keys in the break-glass vault, then delete the local files:
for f in age.agekey breakglass.agekey; do shred -u "$f" 2>/dev/null || rm -P "$f"; done

cd chapter12/secrets/sops
sed -i.bak -e "s/age1REPLACE_WITH_CLUSTER_RECIPIENT/$AGE_PUB/" \
  -e "s/age1REPLACE_WITH_BREAK_GLASS_RECIPIENT/$BG_PUB/" .sops.yaml && rm .sops.yaml.bak
# weather-db-sops, so it does not collide with the ESO-managed weather-db:
kubectl create secret generic weather-db-sops -n weather-app \
  --from-literal=password="$(openssl rand -base64 24)" --dry-run=client -o yaml \
  > clusters/dev/weather-db-sops.yaml
sops encrypt -i clusters/dev/weather-db-sops.yaml
printf 'apiVersion: kustomize.config.k8s.io/v1beta1\nkind: Kustomization\nresources:\n  - weather-db-sops.yaml\n' \
  > clusters/dev/kustomization.yaml
# Commit and push .sops.yaml and both files in clusters/dev, then:
kubectl apply -f flux-tenant.yaml -f flux-kustomization.yaml
flux get kustomizations -n weather-app       # weather-app-secrets: Ready True
```

A file outside `clusters/dev`, `clusters/kind`, `clusters/aks-prod` or
`clusters/eks-prod` matches no creation rule and `sops` refuses to encrypt it.
The production rules need a Key Vault key and a KMS key, which are not part of
the walkthrough:

```bash
az keyvault key create --vault-name "$VAULT" --name sops --kty RSA --size 4096
aws kms create-alias --alias-name alias/sops-gitops-ch12 \
  --target-key-id "$(aws kms create-key --query KeyMetadata.KeyId --output text)"
```

### 5. Argo CD identity

SSO, RBAC, impersonation and the cluster credentials were set up in step 0.
Check what they allow:

```bash
argocd account get-user-info            # your Entra ID groups
argocd admin settings rbac can role:auditor get applications '*/*' \
  --policy-file chapter12/hub/argocd/install/argocd-rbac-cm.yaml   # Yes
argocd admin settings rbac can role:auditor sync applications '*/*' \
  --policy-file chapter12/hub/argocd/install/argocd-rbac-cm.yaml   # No
kubectl --context eks-gitops-ch08 auth can-i create deployments -A \
  --as=argocd-hub --as-group=argocd-hub                             # no
```

Tenant onboarding: apply `identity/argocd/appproject-team-a.yaml` to the hub
and `identity/argocd/team-a-deployer.yaml` to each destination cluster.
Sync impersonation was introduced in Argo CD 2.13 and is a beta feature since
3.5, where it is enforced: a project without a matching
`destinationServiceAccounts` entry cannot sync. During a migration,
`application.sync.impersonation.enforced: "false"` falls back to the
controller's account.

For further AKS spokes, see `identity/argocd/cluster-secret-aks-spoke.yaml`.

### 6. Flux tenancy

How you lock Flux down depends on who installed it:

* **AKS Flux extension** (Chapter 8): the extension owns the controllers, so
  they cannot be patched. Chapter 8 already sets `multiTenancy.enforce`,
  which makes the extension refuse cross-namespace references.
* **Flux you bootstrap yourself**: merge the patches and resources from
  `identity/flux/lockdown/kustomization.yaml` into your existing
  `flux-system/kustomization.yaml`. They set the upstream lockdown flags
  (`--no-cross-namespace-refs`, `--default-service-account`,
  `--default-kubeconfig-service-account`, `--default-decryption-service-account`).
  From Flux 2.10, object identity is always on and the default RBAC no longer
  lets the controllers request service account tokens, so the folder also adds
  the `flux-object-identity` ClusterRole and binding. Flux 2.10 needs
  Kubernetes 1.35 or later; the Chapter 8 clusters (1.34) stay on Flux 2.9.

Then apply the tenant:

```bash
kubectl apply -f chapter12/identity/flux/tenant-team-a.yaml
```

```bash
flux get kustomizations -n team-a
kubectl auth can-i create clusterrolebinding \
  --as=system:serviceaccount:team-a:team-a-reconciler     # expected: no
```

### 7. Policy: audit first, then deny

The `weather-app` namespace enforces the `restricted` Pod Security Standard,
so a bare `kubectl run nginx` is rejected by Pod Security Admission before
Kyverno sees it. The test pod below therefore copies the Chapter 8
securityContext and uses the weather-app image from the cluster's own
registry (a strategic merge keeps the image set by `--image`); it differs
from a compliant pod only in its `:latest` tag. The hub
labels the AKS cluster `environment=development` (Audit) and the EKS cluster
`environment=production` (Deny).

```bash
POD='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":1000,
  "seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"latest-test",
  "securityContext":{"allowPrivilegeEscalation":false,
  "capabilities":{"drop":["ALL"]}}}]}}'
ACR=$(az acr list -g gitops-ch08-rg --query '[0].loginServer' -o tsv)
ECR=$ACCOUNT_ID.dkr.ecr.eu-central-1.amazonaws.com

# Development (Audit): the pod is admitted, a PolicyReport records the failure.
kubectl --context aks-gitops-ch08 -n weather-app run latest-test \
  --image "$ACR/weather-app:latest" --override-type strategic --overrides "$POD"
kubectl --context aks-gitops-ch08 -n weather-app get policyreport -o wide
kubectl --context aks-gitops-ch08 -n weather-app delete pod latest-test

# Production (Deny): the same request is rejected at admission.
kubectl --context eks-gitops-ch08 -n weather-app run latest-test \
  --image "$ECR/weather-app:latest" --override-type strategic --overrides "$POD"
# Error from server: admission webhook "vpol.validate.kyverno.svc-fail" denied
#   the request: ... disallow-latest-tag ... Using a mutable image tag such as
#   'latest' is not allowed.
```

The surrounding wording varies slightly between Kyverno releases.
Platform namespaces (`kyverno`, `external-secrets`, `argocd`, `flux-system`
and the others listed in the policies, or any namespace labelled
`platform.gitops.io/platform=true`) are excluded from the registry and
non-root rules, because their images come from upstream registries.

Migration from the first-edition policy:

```bash
kyverno apply chapter12/policy/kyverno/legacy/disallow-latest-tag.clusterpolicy.yaml \
  --resource chapter12/policy/kyverno/tests/resources.yaml
# rejected: the Kyverno 1.20 CLI no longer evaluates ClusterPolicy
kyverno test chapter12/policy/kyverno/tests
```

Gatekeeper alternative (do not install alongside the AKS Azure Policy add-on):

```bash
kubectl apply -f chapter12/policy/gatekeeper/templates/
kubectl apply -f chapter12/policy/gatekeeper/constraints/
kubectl get k8sdisallowedtags disallow-latest -o yaml | yq .status.violations
```

Native admission policy (no engine required):

```bash
kubectl apply -f chapter12/policy/admission/deny-privileged.yaml
```

### 8. Pull-request gates

Copy `ci/.github/workflows/ch12-policy-gates.yml` and `ci/.github/CODEOWNERS`
to `.github/` at the repository root, and `ci/.pre-commit-config.yaml` to the
root as `.pre-commit-config.yaml`. The workflow needs no cloud or cluster
credentials: it scans the pull request's commits with gitleaks, rejects
unencrypted `Secret` manifests (`ci/scripts/check_plaintext_secrets.py`, the
same script the pre-commit hook runs) and runs the Kyverno CLI against both
rendered Chapter 8 overlays. Actions are pinned by commit SHA and both
downloaded tools are checked against their release checksums.

```bash
pip install pre-commit && pre-commit install
pre-commit run --all-files
```

For a one-off scan of the whole history rather than the pull request's
commits, run `gitleaks git --redact .` locally.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `SecretSyncedError … AADSTS700213` | Federated credential subject does not match | Subject must be `system:serviceaccount:weather-app:eso-reader` exactly |
| `unable to create session: an IAM role must be associated with service account` | `serviceAccountRef` used with EKS Pod Identity | Remove `auth.jwt`; use `role` + `sessionTagsPolicy` |
| `AccessDenied` from Secrets Manager | Secret not tagged `namespace=weather-app` | Add the tag; ABAC compares it with the session tag |
| `AccessDenied` on `sts:AssumeRole` for `…-<ns>-secrets` | The store is not in namespace `<ns>`, or `sessionTagsPolicy` is not `Simple` | The tenant role only trusts sessions tagged with its own namespace |
| Store rejected: `AWS SecretStores must assume their own namespace's role…` | `restrict-secret-stores` policy | Use `role: …:role/eks-gitops-ch08-<namespace>-secrets` and `sessionTagsPolicy: Simple` |
| `az role assignment create` fails with `The scope … cannot be found` | Secret does not exist yet | Write the secret values between the two applies in step 1 |
| `az keyvault secret set` returns 403 | RBAC not propagated yet | Wait a few minutes after the first apply |
| Kyverno policy not applied by Argo CD | CRDs not yet present | `SkipDryRunOnMissingResource=true` is set; resync once |
| `Warning: kyverno.io/v1 ClusterPolicy is deprecated` | Legacy policy in a synced path | Migrate to `ValidatingPolicy` |
| Argo CD UI shows no logs | Argo CD 3.x enforces `logs, get` | Add the permission to the role |
| Sync fails: `no matching service account found for destination` | Impersonation is enforced since 3.5 | Add `destinationServiceAccounts` to the project |
| `eks-gitops-ch08` connection fails: `InvalidIdentityToken` | IAM OIDC provider URL differs from the token `iss` (often the trailing slash) | Recreate the provider with `oidc_issuer_url` exactly as AKS reports it |
| `eks-gitops-ch08` connection fails: `Unauthorized` | Access entry or `hub-reader` binding missing | Check `aws eks list-access-entries` and step 0.2 |
| SSO login: `AADSTS70021` | Federated credential subject does not match | Subject must be `system:serviceaccount:argocd:argocd-server` |
| Flux `Kustomization` fails with `serviceaccounts "default" is forbidden` | Lockdown active, tenant did not set `serviceAccountName` | Set it explicitly |
| Flux 2.10: `cannot create resource "serviceaccounts/token"` | Object identity needs explicit RBAC since 2.10 | Apply `identity/flux/lockdown/object-identity-rbac.yaml` |
| `sops`: `no matching creation rules found` | File is outside the folders listed in `.sops.yaml` | Move it to `clusters/<env>/`; this is intended |
| Platform pod denied by `restrict-image-registries` | Namespace not in the exclusion list | Label it `platform.gitops.io/platform=true` |
| PolicyException rejected: `This exception has expired` | `platform.gitops.io/expires` is in the past | Renew it in a reviewed pull request, or remove it |
| Argo CD UI: deleting a resource fails with `cannot impersonate` | `argocd-server` lacks `impersonate` on the sync account | `hub/argocd/argocd-server-impersonation.yaml` lists the accounts; add new ones there |

## Cleaning up

```bash
kubectl --context aks-gitops-ch08 -n argocd delete application argocd-hub --cascade=orphan
kubectl --context aks-gitops-ch08 delete -k chapter12/hub/argocd
kubectl --context eks-gitops-ch08 delete -k chapter12/hub/spoke-bootstrap
cd chapter12/hub/iac && tofu destroy && cd ../..
cd iac/azure && tofu destroy
cd ../aws && tofu destroy
aws secretsmanager delete-secret --secret-id weather-app-db --recovery-window-in-days 7
aws secretsmanager delete-secret --secret-id platform-registry-dockerconfig --recovery-window-in-days 7
```

Key Vault purge protection keeps the vault, and its name, for the retention
period; that is intended. The random suffix in the vault name lets you run the
walkthrough again in the meantime.
