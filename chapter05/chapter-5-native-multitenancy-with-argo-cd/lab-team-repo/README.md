# Lab content of a team repository

`run.sh` pushes this folder to the lab Gitea as `dev-team-a/application` and
`dev-team-b/application` (private repositories). It stands in for the Azure DevOps
repositories in the book (`https://dev.azure.com/ORGA-X/dev-team-a/_git/application`).

| Path | Used by | Expected result |
|---|---|---|
| `applicationset/` | `application-initializer-dev-team-*` (book file) | Synced and Healthy in the team namespace |
| `escalation/` | `lab-tests/escalation.yaml` | Sync fails: the impersonated service account cannot grant `cluster-admin` |
| `quota/` | `lab-tests/quota.yaml` | Sync fails: `ResourceQuota` is on the project's namespace blacklist |
| `nested-app/` | `lab-tests/nested-app.yaml` | Sync fails: `Application` is on the project's namespace blacklist (a team app cannot spawn further apps) |

The manifests have no namespace: Argo CD puts them into the Application's destination namespace.
They meet the `restricted` Pod Security Standard and set resource limits, because the team
namespaces enforce `restricted` and have a ResourceQuota with `limits.cpu` and `limits.memory`.
