# Short commands for the platform. APP selects one helmfile release by its label
# (ingress, argocd); leave it empty to act on all of them.
#   make up APP=argocd      make up   (everything helmfile deploys)
# Backstage and later apps are deployed by Argo CD from git: commit, push, and it syncs.
# Their secrets are not in git; create them with `make secrets-apply APP=<app>`.

ENV ?= dev
APP ?=
SELECTOR := $(if $(APP),-l app=$(APP),)
HELMFILE := helmfile -f helmfile.yaml.gotmpl -e $(ENV) $(SELECTOR)

.DEFAULT_GOAL := help
.PHONY: help bootstrap vendor secrets-init secrets-apply lint template diff up down purge status tunnel

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-14s\033[0m %s\n",$$1,$$2}'

bootstrap: ## Start minikube, enable addons, create namespaces
	./bootstrap/minikube-start.sh

vendor: ## Re-download vendored charts at the versions in charts/vendor/sources.txt (CHART=<name> for one)
	./scripts/vendor-chart.sh $(CHART)

secrets-init: ## Create secrets/<APP>.env with random values (APP required)
	@test -n "$(APP)" || (echo "APP is required, e.g. make secrets-init APP=backstage" && exit 1)
	./scripts/secrets-init.sh $(APP)

secrets-apply: ## Push secrets/<APP>.env into the cluster as Secrets (APP required)
	@test -n "$(APP)" || (echo "APP is required, e.g. make secrets-apply APP=backstage" && exit 1)
	./scripts/secrets-apply.sh $(APP) $(APP)
	@if grep -q '^BASIC_AUTH_USER=' secrets/$(APP).env; then ./scripts/basic-auth-apply.sh $(APP) $(APP); fi

lint: ## Lint charts with the merged values
	$(HELMFILE) lint

template: ## Render the manifests to stdout, without deploying
	$(HELMFILE) template

diff: ## Show what `make up` would change
	$(HELMFILE) diff

up: ## Deploy (install or upgrade) APP, or everything
	$(HELMFILE) sync

down: ## Uninstall APP, or everything (keeps namespaces, PVCs and Secrets)
	$(HELMFILE) destroy

purge: ## Uninstall APP and delete its namespace, including data (APP required)
	@test -n "$(APP)" || (echo "APP is required, e.g. make purge APP=backstage" && exit 1)
	$(HELMFILE) destroy
	kubectl delete namespace $(APP) --ignore-not-found

status: ## Show releases, Argo CD apps and pods
	helm list -A
	kubectl -n argocd get applications 2>/dev/null || true
	kubectl get pods -A -l 'app.kubernetes.io/managed-by=Helm' -o wide 2>/dev/null || true
	kubectl get ingress -A

tunnel: ## Expose the ingress controller on 127.0.0.1 (keep it running; it asks for sudo)
	minikube tunnel
