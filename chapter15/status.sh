#!/usr/bin/env bash
# Shows which parts of the lab are already set up, so a person or an agent knows where to resume.
#   ./status.sh          table
#   ./status.sh --json   one JSON object per part
# Changes nothing.
set -uo pipefail
cd "$(dirname "$0")"
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1
k() { kubectl --context "$@" 2>/dev/null; }
next=""

row() { # <part> <state done|todo> <detail> <next command>
  if (( JSON )); then
    printf '{"part":"%s","state":"%s","detail":"%s","next":"%s"}\n' "$1" "$2" "$3" "$4"
  else
    printf '%-24s %-5s %s\n' "$1" "$2" "$3"
  fi
  [[ "$2" == "done" || -n "$next" ]] || next="$4"
}

app_health() { k kind-hub -n argocd get applications.argoproj.io "$1" -o jsonpath='{.status.health.status}'; }

(( JSON )) || printf '%-24s %-5s %s\n' PART STATE DETAIL

# 00 lab
c=$(kind get clusters 2>/dev/null | grep -xcE 'hub|dev|prod'); g=$(docker ps --format '{{.Names}}' 2>/dev/null | grep -cxE 'gitea|kind-registry')
if [[ $c == 3 && $g == 2 ]]; then row 00-lab done "clusters hub, dev, prod; Gitea and registry running" "00-lab/up.sh"
else row 00-lab todo "clusters $c/3, containers $g/2" "00-lab/tools.sh && 00-lab/up.sh"; fi

# 10 Argo CD
d=$(app_health podinfo-dev); p=$(app_health podinfo-prod)
if [[ $d == Healthy && $p == Healthy ]]; then row 10-argocd done "podinfo-dev and podinfo-prod Healthy" "./01-argocd-bootstrap.sh"
else row 10-argocd todo "podinfo-dev=${d:-missing} podinfo-prod=${p:-missing}" "./01-argocd-bootstrap.sh"; fi

# 20 Flux
fd=$(k kind-dev -n flux-system get fluxinstance flux -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
fp=$(k kind-prod -n flux-system get fluxinstance flux -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
if [[ $fd == True && $fp == True ]]; then row 20-flux done "FluxInstance Ready on dev (Git) and prod (OCI)" "20-flux/setup-dev.sh && 20-flux/setup-prod.sh"
else row 20-flux todo "dev=${fd:-missing} prod=${fp:-missing}" "20-flux/setup-dev.sh && 20-flux/setup-prod.sh"; fi

# 30 Sveltos
sd=$(k kind-hub -n fleet get sveltoscluster dev -o jsonpath='{.status.ready}'); sp=$(k kind-hub -n fleet get sveltoscluster prod -o jsonpath='{.status.ready}')
if [[ $sd == true && $sp == true ]]; then row 30-sveltos done "dev and prod registered and ready" "./04-sveltos-register.sh"
else row 30-sveltos todo "dev=${sd:-missing} prod=${sp:-missing}" "./04-sveltos-register.sh"; fi

# 40 Kargo
kp=$(app_health kargo-podinfo-prod); img=$(k kind-prod -n podinfo-kargo get deploy podinfo -o jsonpath='{.spec.template.spec.containers[0].image}')
if [[ $kp == Healthy && -n $img ]]; then row 40-kargo done "prod runs ${img##*:} via Kargo" "40-kargo/setup.sh && 40-kargo/demo-1-promote.sh"
elif k kind-hub get ns kargo >/dev/null; then row 40-kargo todo "Kargo installed, prod not promoted yet (open pull request?)" "40-kargo/demo-1-promote.sh approve"
else row 40-kargo todo "not installed (needs 10-argocd)" "40-kargo/setup.sh && 40-kargo/demo-1-promote.sh && 40-kargo/demo-1-promote.sh approve"; fi

# 50 Argo CD + Sveltos
pl=$(app_health platform)
if [[ $pl == Healthy ]]; then row 50-argocd-plus-sveltos done "Argo CD app platform Healthy (manages Sveltos)" "50-argocd-plus-sveltos/setup.sh"
else row 50-argocd-plus-sveltos todo "app platform ${pl:-missing} (needs 10-argocd)" "50-argocd-plus-sveltos/setup.sh && 50-argocd-plus-sveltos/demo-1-cache.sh"; fi

# 60 OpenRiti
og=$(k kind-openriti -n default get component greeter -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
op=$(k kind-openriti -n default get releasebinding greeter-production -o jsonpath='{.spec.releaseName}')
if [[ $og == True && -n $op ]]; then row 60-openriti done "greeter Ready; production on $op" "60-openriti/demo-3-promote.sh status"
elif [[ $og == True ]]; then row 60-openriti todo "greeter Ready in development, not promoted yet" "60-openriti/demo-3-promote.sh"
elif kind get clusters 2>/dev/null | grep -qx openriti; then row 60-openriti todo "cluster openriti exists, greeter not Ready" "60-openriti/setup.sh"
else row 60-openriti todo "not installed (independent; needs only 00-lab)" "60-openriti/setup.sh && 60-openriti/demo-2-deploy.sh"; fi

# 70 MCP
if [[ -f 70-mcp/.mcp.json ]]; then row 70-mcp done ".mcp.json generated" "70-mcp/check.sh"
else row 70-mcp todo "no .mcp.json yet (needs 10-argocd and 20-flux)" "70-mcp/setup.sh && 70-mcp/check.sh"; fi

(( JSON )) || { echo; echo "next: ${next:-everything is set up; run any demo, or 00-lab/down.sh to clean up (ask first)}"; }
exit 0
