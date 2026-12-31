# Chapter 15 demos. Run "make help" for the targets.
SHELL := /bin/bash
.DEFAULT_GOAL := help

help: ## show the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

tools: ## check tools, download engine CLIs into .bin
	00-lab/tools.sh

lab: tools ## kind clusters hub/dev/prod, Gitea, OCI registry
	00-lab/up.sh

argocd: ## Argo CD bootstrap and demos 1-5
	./01-argocd-bootstrap.sh
	10-argocd/demo-1-tour.sh
	10-argocd/demo-2-progressive-sync.sh
	10-argocd/demo-3-sync-window.sh
	10-argocd/demo-3-sync-window.sh off
	10-argocd/demo-4-source-hydrator.sh
	10-argocd/demo-5-rbac.sh

flux: ## Flux Operator on dev (Git) and prod (Gitless) and demos 1-3
	20-flux/setup-dev.sh
	20-flux/setup-prod.sh
	20-flux/demo-1-artifactgenerator.sh
	20-flux/demo-2-gitless.sh
	20-flux/demo-3-helm-lifecycle.sh

flux-bootstrap: ## classic flux bootstrap on an extra cluster "classic"
	./02-flux-bootstrap.sh

sveltos: ## Sveltos hub, registration and demos 1-6
	./04-sveltos-register.sh
	30-sveltos/demo-1-labels.sh
	30-sveltos/demo-2-templating-drift.sh
	30-sveltos/demo-3-cluster-promotion.sh start
	30-sveltos/demo-3-cluster-promotion.sh approve
	30-sveltos/demo-4-events.sh
	30-sveltos/demo-5-classifier.sh
	30-sveltos/demo-6-mcp.sh

kargo: ## Kargo on the Argo CD hub, promote 6.9.3 then 6.9.4
	40-kargo/setup.sh
	40-kargo/demo-1-promote.sh
	40-kargo/demo-1-promote.sh approve
	40-kargo/demo-1-promote.sh 6.9.4
	40-kargo/demo-1-promote.sh reject
	40-kargo/demo-1-promote.sh
	40-kargo/demo-1-promote.sh approve

stack: ## Argo CD manages Sveltos and its profiles (kubara pattern)
	50-argocd-plus-sveltos/setup.sh
	50-argocd-plus-sveltos/demo-1-cache.sh

openriti: ## OpenRiti control plane on cluster openriti, operated through Flux
	60-openriti/setup.sh
	60-openriti/demo-1-planes.sh
	60-openriti/demo-2-deploy.sh
	60-openriti/demo-3-promote.sh
	60-openriti/demo-3-promote.sh change
	60-openriti/demo-3-promote.sh
	60-openriti/demo-4-mcp.sh

mcp: ## read-only MCP servers for Argo CD and Flux
	70-mcp/setup.sh
	70-mcp/check.sh

all: lab argocd flux sveltos kargo stack openriti mcp ## everything, in order

down: ## delete the lab
	00-lab/down.sh

.PHONY: help tools lab argocd flux flux-bootstrap sveltos kargo stack openriti mcp all down
