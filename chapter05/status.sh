#!/usr/bin/env bash
# Shows which parts of the chapter 5 lab are set up, so a person or an agent knows where to resume.
#   ./status.sh          table
#   ./status.sh --json   one JSON object per part
# Changes nothing.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
CTX=kind-ch05
next=""

row() { # <part> <state done|todo> <detail> <next command>
  if (( JSON )); then
    printf '{"part":"%s","state":"%s","detail":"%s","next":"%s"}\n' "$1" "$2" "$3" "$4"
  else
    printf '%-26s %-5s %s\n' "$1" "$2" "$3"
  fi
  [[ "$2" == "done" || -n "$next" ]] || next="$4"
}
k() { kubectl --context "$CTX" "$@" 2>/dev/null; }
health() { # <namespace> <app>... -> "app=Healthy ..." ; returns 0 when all Synced+Healthy
  local ns=$1 a s h out="" rc=0; shift
  for a in "$@"; do
    s=$(k -n "$ns" get applications.argoproj.io "$a" -o jsonpath='{.status.sync.status}')
    h=$(k -n "$ns" get applications.argoproj.io "$a" -o jsonpath='{.status.health.status}')
    [[ "$s" == Synced && "$h" == Healthy ]] || rc=1
    out="$out $a=${h:-missing}"
  done
  echo "${out# }"; return $rc
}

(( JSON )) || printf '%-26s %-5s %s\n' PART STATE DETAIL

c=$(kind get clusters 2>/dev/null | grep -cxE 'ch05|ch05-prod'); g=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -cx ch05-gitea)
r=$(curl -fs -m 5 http://127.0.0.1:18550/v2/simple-webapp/tags/list 2>/dev/null | jq -r '.tags // [] | length' 2>/dev/null)
a=$(k -n argocd get deploy argocd-server -o jsonpath='{.status.readyReplicas}')
if [[ $c == 2 && $g == 1 && ${r:-0} -ge 3 && -n $a ]]; then row 00-lab done "clusters ch05, ch05-prod; Gitea; registry with simple-webapp ($r tags); Argo CD ready" "00-lab/up.sh"
else row 00-lab todo "clusters $c/2, Gitea $g/1, simple-webapp tags ${r:-0}/3, Argo CD ${a:-missing}" "00-lab/up.sh"; fi

d=$(health argocd branches-qa branches-stage branches-prod folders-qa folders-stage folders-prod) && st=done || st=todo
row 10-repository-strategies $st "$d" "chapter-5-effective-git-repository-strategies/run.sh"

d=$(health argocd app-of-app app-of-apps in-cluster-simple-webapp ch05-prod-simple-webapp) && st=done || st=todo
row 20-app-of-apps $st "$d" "chapter-5-the-app-of-apps-approach/run.sh"

d=$(health argocd in-cluster-traefik ch05-prod-traefik) && st=done || st=todo
if [[ $st == todo ]] && k -n argocd get applicationset ingress-traefik >/dev/null; then
  st=done; d="ran; the service catalog's ApplicationSet ingress-traefik took over in-cluster-traefik (part 50)"
fi
row 30-generators $st "$d" "chapter-5-scale-with-applicationset-generators/run.sh"

d=$(health argocd application-initializer-dev-team-a application-initializer-dev-team-b) && st=done || st=todo
row 40-native-multitenancy $st "$d" "chapter-5-native-multitenancy-with-argo-cd/run.sh"

d=$(health argocd in-cluster-argocd in-cluster-cert-manager in-cluster-external-dns in-cluster-traefik) && st=done || st=todo
if [[ $st == done ]] && ! k -n argocd get applicationset ingress-traefik >/dev/null; then
  st=todo; d="in-cluster-traefik belongs to the generators example (part 30); run part 50 again"
fi
row 50-service-catalog $st "$d" "chapter-5-building-a-service-catalog-for-kubernetes/run.sh"

d=$(health argocd vcluster-team-a vcluster-team-b) && st=done || st=todo
row 60-vcluster $st "$d" "chapter-5-multitenancy-with-vcluster-and-argo-cd/run.sh"

d=$(health argocd vcluster-team-a-cert-manager) && st=done || st=todo
if [[ $st == done ]]; then
  k -n argocd get applications.argoproj.io vcluster-team-a-argocd >/dev/null && d="$d $(health argocd vcluster-team-a-argocd)" || d="$d (step 4 not run)"
fi
row 70-vksc $st "$d" "chapter-5-multitenancy-with-vcluster-and-argo-cd/vksc/run.sh argocd"

(( JSON )) || { echo; echo "next: ${next:-everything is set up; run any part again, or 00-lab/down.sh to clean up (ask first)}"; }
exit 0
