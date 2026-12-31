# Content of the Gitea repository `argocd-demo`

`10-argocd/install.sh` pushes this folder to http://127.0.0.1:3000/gitops/argocd-demo.

| Path | Used by |
|---|---|
| `bootstrap/` | the root Application (App of Apps); everything else is generated from here |
| `apps/podinfo/` | Kustomize base and overlays per environment, deployed by the ApplicationSet |
| `charts/podinfo/` | the podinfo Helm chart 6.9.4 (vendored, Apache 2.0, without its Helm test pods, whose random names would change the rendered output on every run), the DRY source of the hydrator |
| `environments/` | values per environment for the hydrator |
