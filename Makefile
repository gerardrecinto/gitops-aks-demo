STACK      ?= demo
KUBECONFIG_FILE ?= $(HOME)/.kube/gitops-aks-demo
export KUBECONFIG := $(KUBECONFIG_FILE)

# The Pulumi program is pure Go, so cgo is off. State is local, no Pulumi Cloud account needed.
export CGO_ENABLED := 0
export PULUMI_BACKEND_URL ?= file://$(HOME)/.pulumi-state
export PULUMI_CONFIG_PASSPHRASE_FILE ?= $(HOME)/.pulumi-demo-passphrase

.PHONY: help preview up down kubeconfig argocd-password argocd-ui app-ui status test sre-test sre-up sre-experiment sre-down

help:
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "%-18s %s\n", $$1, $$2}'

test: ## Run the app tests
	cd app && go vet ./... && go test -race ./...

preview: ## Show what Pulumi would change
	cd infra && pulumi preview --stack $(STACK)

up: ## Create AKS and bootstrap Argo CD
	cd infra && pulumi up --stack $(STACK) --yes
	$(MAKE) kubeconfig

down: ## Destroy everything in Azure so billing stops
	cd infra && pulumi destroy --stack $(STACK) --yes
	rm -f $(KUBECONFIG_FILE)

kubeconfig: ## Write the cluster kubeconfig to $(KUBECONFIG_FILE)
	@mkdir -p $(dir $(KUBECONFIG_FILE))
	cd infra && pulumi stack output kubeconfig --show-secrets --stack $(STACK) > $(KUBECONFIG_FILE)
	chmod 600 $(KUBECONFIG_FILE)

argocd-password: ## Print the initial Argo CD admin password
	@kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

argocd-ui: ## Argo CD UI on https://localhost:8080
	kubectl -n argocd port-forward svc/argocd-server 8080:443

app-ui: ## dev app on http://localhost:8081, prod on 8082
	kubectl -n demo-dev port-forward svc/items-api 8081:80 & \
	kubectl -n demo-prod port-forward svc/items-api 8082:80 & wait

status: ## Sync and health for every Argo CD application
	kubectl -n argocd get applications

# SRE lab on a local kind cluster. Needs docker, kind, kubectl and istioctl. No Azure.
PROM_IMAGE       ?= prom/prometheus:v3.17.0
ROLLOUTS_VERSION ?= v1.11.0
MODE             ?= errors
sre-up sre-experiment sre-down: export KUBECONFIG := $(HOME)/.kube/sre-lab

sre-test: ## Check and unit test the SLO alert rules with promtool
	docker run --rm -v "$(CURDIR)/sre:/sre:ro" -w /sre --entrypoint sh $(PROM_IMAGE) -c \
	  'promtool check rules rules/slo.rules.yml && promtool test rules tests/slo.test.yml'

sre-up: ## kind cluster with Istio, Argo Rollouts, Prometheus and the app
	kind get clusters | grep -qx sre-lab || kind create cluster --name sre-lab --wait 120s
	istioctl install -y --context kind-sre-lab --set profile=minimal \
	  --set values.global.proxy.resources.requests.cpu=20m \
	  --set values.pilot.resources.requests.cpu=100m --set values.pilot.resources.requests.memory=256Mi
	kubectl --context kind-sre-lab create namespace argo-rollouts --dry-run=client -o yaml | kubectl --context kind-sre-lab apply -f -
	kubectl --context kind-sre-lab -n argo-rollouts apply --server-side --force-conflicts -f https://github.com/argoproj/argo-rollouts/releases/download/$(ROLLOUTS_VERSION)/install.yaml
	kubectl --context kind-sre-lab -n argo-rollouts rollout status deploy/argo-rollouts --timeout=300s
	docker build -t items-api:lab app
	kind load docker-image items-api:lab --name sre-lab
	kubectl --context kind-sre-lab apply -k sre
	kubectl --context kind-sre-lab -n sre-demo rollout status deploy/prometheus --timeout=300s
	kubectl --context kind-sre-lab -n sre-demo rollout status deploy/loadgen --timeout=300s
	kubectl --context kind-sre-lab -n sre-demo wait rollout/items-api --for=jsonpath='{.status.phase}'=Healthy --timeout=300s

sre-experiment: ## Inject a bad canary and assert the abort. MODE=errors|latency|good
	sre/experiment.sh $(MODE)

sre-down: ## Delete the kind cluster
	kind delete cluster --name sre-lab
