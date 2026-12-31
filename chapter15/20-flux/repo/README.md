# Content of the Gitea repository `flux-demo`

`20-flux/setup-dev.sh` pushes this folder to http://127.0.0.1:3000/gitops/flux-demo.
The FluxInstance on `kind-dev` syncs `clusters/dev`.

| Path | Purpose |
|---|---|
| `clusters/dev/sources.yaml` | OCIRepository for the podinfo chart |
| `clusters/dev/artifactgenerator.yaml` | composes chart (OCI) + values (Git) into one ExternalArtifact |
| `clusters/dev/helmrelease.yaml` | installs the composed chart as a real Helm release |
| `values/podinfo/` | shared values and the dev overlay |
| `clusters/prod/` | desired state of prod. prod never reads this repository: `20-flux/ci-publish.sh` plays CI and pushes this folder as an OCI artifact; prod pulls the artifact (Gitless GitOps) |
