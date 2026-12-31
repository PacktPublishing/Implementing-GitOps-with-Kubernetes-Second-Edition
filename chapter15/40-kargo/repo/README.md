# kargo-demo

Pushed by `chapter15/40-kargo/setup.sh`.

| Branch | Content | Written by |
|---|---|---|
| `main` | intent: the podinfo chart (`charts/podinfo`) and the values per stage (`stages/<stage>/values.yaml`) | people |
| `stage/dev` | `manifests.yaml`: the chart rendered with the dev values | Kargo, on every promotion to dev |
| `stage/prod` | `manifests.yaml`: the chart rendered with the prod values | a merged pull request from Kargo |
| `kargo/promotion/...` | the rendered prod manifests of one promotion, the source of its pull request | Kargo |

Argo CD applies `stage/dev` to kind-dev and `stage/prod` to kind-prod, always the exact commit Kargo names.
