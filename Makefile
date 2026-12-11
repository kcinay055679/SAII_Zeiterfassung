SHELL := /bin/bash
CLUSTER      ?= saii
REGISTRY     ?= registry.localhost
REGISTRY_PORT ?= 5050
VERSION      ?= 1.5
IMAGE        := zeiterfassung:$(VERSION)
PROD_IMAGE   := localhost:$(REGISTRY_PORT)/zeiterfassung:$(VERSION)
DEV_URL      ?= http://localhost:8080
PROD_URL     ?= http://zeiterfassung.localhost:8081
TYPST_IMAGE  ?= ghcr.io/typst/typst:0.15.1@sha256:032e292249bcd378480cc7c142cfa324b63ef8aadeb88d7e7230320c4c9c422f

# Rootless Docker runs k3s in a user namespace where the kubelet can't open
# /dev/kmsg; this feature gate makes it tolerate that.
ROOTLESS := $(shell docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q rootless && echo yes)
DOCKER_SOCK := $(patsubst unix://%,%,$(shell docker context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null))
# Rootful Docker writes files as root unless we pass our uid; rootless maps
# container root to us already, and passing a uid would map it to a subuid.
DOCKER_USER := $(if $(ROOTLESS),,--user $(shell id -u):$(shell id -g))
K3S_ARGS := $(if $(ROOTLESS),--k3s-arg "--kubelet-arg=feature-gates=KubeletInUserNamespace=true@server:*")

.PHONY: help test cluster build dev prod up down elk-up elk-down elk-alerting mattermost-up mattermost-down backup backup-install restore fault status smoke scan docs clean

help:
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

test: ## Run the unit tests in a container
	docker build --target test --no-cache-filter test --progress=plain app 2>&1 | grep -E 'passed|failed|FAILED|Error' ; \
		exit $${PIPESTATUS[0]}

cluster: ## Create the k3d registry and single-node cluster
	k3d registry list | grep -q k3d-$(REGISTRY) || \
		k3d registry create $(REGISTRY) --port $(REGISTRY_PORT)
	k3d cluster list | grep -q '^$(CLUSTER) ' || \
		k3d cluster create $(CLUSTER) --agents 0 \
			--registry-use k3d-$(REGISTRY):$(REGISTRY_PORT) \
			--port "8080:30080@loadbalancer" \
			--port "8081:80@loadbalancer" \
			$(K3S_ARGS) --wait --timeout 180s
	kubectl config use-context k3d-$(CLUSTER)
	kubectl wait --for=condition=Ready node --all --timeout=120s

build: test ## Run the tests, then build the image
	docker build -t $(IMAGE) --build-arg APP_VERSION=$(VERSION) app

dev: build ## Import the image and deploy the dev overlay
	k3d image import $(IMAGE) -c $(CLUSTER) --mode direct
	kubectl apply -k deploy/zeiterfassung/overlays/dev
	kubectl -n zeiterfassung-dev rollout status deployment/zeiterfassung --timeout=120s

prod: build ## Push the image to the registry and deploy the prod overlay
	docker tag $(IMAGE) $(PROD_IMAGE)
	docker push $(PROD_IMAGE)
	kubectl apply -k deploy/zeiterfassung/overlays/prod
	kubectl -n zeiterfassung-prod rollout status deployment/zeiterfassung --timeout=180s

up: test ## Run the app with Prometheus, node exporter and Grafana via docker compose
	docker compose up -d --build

down: ## Stop the docker compose stack, keeps the volumes
	docker compose down

elk-up: ## Run the ELK logging stack (logging/compose.yaml) and create the Kibana data views and saved searches
	@[ -f logging/.env ] || { umask 077; echo "KIBANA_ENCRYPTION_KEY=$$(openssl rand -hex 32)" > logging/.env; echo "logging/.env created"; }
	docker compose -f logging/compose.yaml up -d
	./logging/setup-kibana.sh

elk-down: ## Stop the ELK logging stack, keeps the volumes
	docker compose -f logging/compose.yaml down

elk-alerting: ## Kibana trial licence, Mattermost connector and the ELK alert rules
	./logging/setup-kibana-alerting.sh

mattermost-up: ## Run Mattermost, create admin, team, channel and webhook, restart Grafana with the webhook
	@[ -f mattermost/.env ] || { echo "mattermost/.env missing: cp mattermost/env.example mattermost/.env, chmod 600, set the passwords" >&2; exit 1; }
	docker compose -f mattermost/compose.yaml up -d
	./mattermost/setup-mattermost.sh
	docker compose up -d --no-deps grafana

mattermost-down: ## Stop Mattermost, keeps the volumes
	docker compose -f mattermost/compose.yaml down

backup: ## Back up the Zeiterfassung DB to ~/backups/zeiterfassung, encrypted (runs on LM2)
	./backup/backup-zeiterfassung.sh

backup-install: ## Install age and the backup cron jobs: make backup-install HOST=lm1, then HOST=lm2 KEY='<pull key>'
	@[ -n "$(HOST)" ] || { echo "usage: make backup-install HOST=lm1|lm2 [KEY='<pull key>']" >&2; exit 1; }
	./backup/install.sh $(HOST) $(if $(KEY),"$(KEY)")

restore: ## Restore the Zeiterfassung DB: make restore FILE=<backup.db.age> KEY=<age key file>
	@[ -n "$(FILE)" ] && [ -n "$(KEY)" ] || { echo "usage: make restore FILE=<backup.db.age> KEY=<age key file>" >&2; exit 1; }
	./backup/restore-zeiterfassung.sh "$(FILE)" "$(KEY)"

fault: ## Controlled 5xx fault on LM2 (/data read-only): make fault MODE=auto|manual [LABEL=name]
	./monitoring/fault-data-readonly.sh $(or $(MODE),manual) $(or $(LABEL),fault)

status: ## Show pods, services, PVCs and ingress of both environments
	kubectl get pods,svc,pvc,ingress -n zeiterfassung-dev -o wide
	kubectl get pods,svc,pvc,ingress -n zeiterfassung-prod -o wide

smoke: ## Stamp against dev and prod, delete pods, check the data survived
	DEV_URL=$(DEV_URL) PROD_URL=$(PROD_URL) ./smoke.sh

scan: ## Scan the image for known CVEs with Trivy (runs as a container)
	docker run --rm -v $(DOCKER_SOCK):/var/run/docker.sock \
		-v trivy-cache:/root/.cache aquasec/trivy:0.69.3 \
		image --severity HIGH,CRITICAL --ignore-unfixed $(IMAGE)

docs: ## Build docs/abgabe.pdf from docs/abgabe.typ
	docker run --rm $(DOCKER_USER) -v $(CURDIR)/docs:/docs -w /docs $(TYPST_IMAGE) \
		compile abgabe.typ abgabe.pdf

clean: ## Delete the cluster and the registry, including all data
	k3d cluster delete $(CLUSTER)
	k3d registry delete k3d-$(REGISTRY)
