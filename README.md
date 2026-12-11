# Zeiterfassung

A small time-tracking service for the SAII HS2026 Kubernetes assignment. People pick their name from the list (or type a new one and press Enter to create it), stamp `EIN`, `PAUSE`, `ZURÜCK` or `AUS`, optionally with a note, and see a status board with everyone's current status and the time worked today. It runs on a local k3d cluster as a dev and a prod environment, built from one Kustomize base.

![Zeiterfassung UI](docs/img/ui.png)

## requirements

| Tool | Tested with | Note |
| --- | --- | --- |
| Docker | 29.9 (rootless) | rootful works too, see [rootless docker](#rootless-docker) |
| k3d | 5.8.3 | replaces minikube from the course |
| kubectl | 1.35 | |
| make, curl | any | |

That's all. The unit tests run in a `test` stage of the Dockerfile and the PDF is built with the Typst container image, so there is no Python or Typst needed on the host.

The host ports `8080`, `8081` and `5050` have to be free.

## quick start

```bash
make cluster   # registry + single node k3d cluster
make dev       # build, import image, deploy dev
make prod      # build, push image to the registry, deploy prod
make smoke     # stamp, delete every pod, check the data is still there
```

Then open:

- dev: <http://localhost:8080>
- prod: <http://zeiterfassung.localhost:8081>

`*.localhost` resolves to `127.0.0.1` in browsers and curl. If your resolver doesn't do that, add `127.0.0.1 zeiterfassung.localhost` to `/etc/hosts`.

`make help` lists all targets. Every target is a thin wrapper, the steps below are the same thing without `make`.

## docker compose (LM2)

`docker-compose.yml` runs the app together with its monitoring, no Kubernetes needed. This is how LM2 runs today, until Argo CD takes over. A fresh LM2 gets its network, packages and clone from `infra/setup-lm.sh lm2`, see [infra](infra/README.md).

```bash
git clone https://github.com/kcinay055679/SAII_Zeiterfassung.git
cd SAII_Zeiterfassung
make up      # unit tests, then docker compose up -d --build
make down    # stop, keeps the data volumes
```

| Service | Port | What |
| --- | --- | --- |
| `zeiterfassung` | 8080 | the app, data in the volume `zeiterfassung-data` |
| `prometheus` | 9090 | scrapes itself, the node exporter and the app's `/metrics` every 15 s, evaluates `monitoring/prometheus/alerts.yml` |
| `node-exporter` | 9100 | host metrics (CPU, RAM, disk) of the machine it runs on |
| `blackbox-exporter` | – (internal 9115) | probes the app's `/health` for the Prometheus job `zeiterfassung-health` |
| `grafana` | 3000 | user `admin`, password `saii-demo` (course setup only). Dashboard "LM2 und Zeiterfassung" is provisioned |

Without make: `docker compose up -d --build`. The app port can be moved with `APP_PORT=8090 docker compose up -d`, e.g. when `make dev` already uses 8080 on the same host.

Alerts and what to do about them:

| Alert | Fires when | Runbook |
| --- | --- | --- |
| `LM2NodeDown` | node exporter unreachable for 1 min | [lm2-node-down](monitoring/runbooks/lm2-node-down.md) |
| `LM2HighMemoryUsage` | RAM > 85 % for 5 min | [lm2-high-memory](monitoring/runbooks/lm2-high-memory.md) |
| `LM2HighCpuUsage` | CPU > 85 % (1 min rate) for 1 min | [lm2-high-cpu](monitoring/runbooks/lm2-high-cpu.md) |
| `LM2RootFilesystemLow` | `/` < 15 % free for 10 min | [lm2-root-filesystem-low](monitoring/runbooks/lm2-root-filesystem-low.md) |
| `ZeiterfassungDown` | app `/metrics` unreachable for 1 min | [zeiterfassung-down](monitoring/runbooks/zeiterfassung-down.md) |
| `ZeiterfassungUnhealthy` | blackbox probe of `/health` fails for 1 min | [zeiterfassung-unhealthy](monitoring/runbooks/zeiterfassung-unhealthy.md) |
| `ZeiterfassungHighErrorRate` | > 5 % 5xx for 5 min | [zeiterfassung-errors](monitoring/runbooks/zeiterfassung-errors.md) |
| `ZeiterfassungSlowStamps` | p95 of `POST /stamp` > 500 ms for 10 min | [zeiterfassung-slow-stamps](monitoring/runbooks/zeiterfassung-slow-stamps.md) |

Prometheus still evaluates its own copy of the Tag 10 rules (`:9090/alerts`), there is no Alertmanager. The rules that notify are Grafana's (`monitoring/grafana/provisioning/alerting/rules.yml`, folder `SAII`), see the next section.

### alerting (Mattermost)

`mattermost/compose.yaml` is a separate compose project `saii-mattermost`: Mattermost Team Edition 12.1.1 on PostgreSQL 17, port 8065, all data in named volumes.

```bash
cp mattermost/env.example mattermost/.env && chmod 600 mattermost/.env   # set real passwords
make mattermost-up   # start, create admin, team saii, channel alerts, webhook saii-alerts, restart grafana
make elk-alerting    # Kibana trial licence, connector saii-mattermost, the two ELK rules
make mattermost-down # stop, keeps the volumes
```

`setup-mattermost.sh` is idempotent: it uses `mmctl --local` in the container and writes the webhook URL to `.env` in the repo root, where Grafana (`MATTERMOST_WEBHOOK_URL`) and `setup-kibana-alerting.sh` pick it up.

Grafana alerting is provisioned as code in `monitoring/grafana/provisioning/alerting/`:
- `mattermost.yml`: contact point `Mattermost alerts` (webhook with a custom JSON payload, German message template `saii.mattermost.text`) and the notification policy tree. The default policy stays as the safety net, a child policy for `environment=dmz` + `team=saii` groups by `alertname, service, instance`, 30 s / 5 min / 4 h, resolved messages on.
- `rules.yml`: the rules from the table above, all labelled `team=saii`, `environment=dmz`, `service`, `severity`, `host`.

Kibana rules (`.es-query`, every minute, webhook connector `saii-mattermost`, Firing and Recovered message):

| Rule | Index | Fires when | Runbook |
| --- | --- | --- | --- |
| `LM2 SSH-Fehlversuche` | `logs-lm2-system-*` | ≥ 3 failed ssh logins from one `source.ip` in 5 min | [lm2-ssh-failed-logins](monitoring/runbooks/lm2-ssh-failed-logins.md) |
| `Zeiterfassung Serverfehler (ELK)` | `logs-zeiterfassung-*` | ≥ 5 responses ≥ 500 on one `url.path` in 5 min | [zeiterfassung-errors](monitoring/runbooks/zeiterfassung-errors.md) |

The webhook connector needs a Gold licence or the trial. `make elk-alerting` starts the 30-day trial if the cluster runs basic; a trial can't be started twice on the same cluster.

### secrets

| Secret | Where | Mode | Who can read it |
| --- | --- | --- | --- |
| PostgreSQL password `POSTGRES_PASSWORD` | `mattermost/.env` on LM2 | 600 | `vmadmin`, root, and everyone in the `docker` group (`docker inspect` shows container env) |
| Mattermost admin password `MM_ADMIN_PASSWORD` | `mattermost/.env` on LM2 | 600 | as above |
| Mattermost webhook URL `MATTERMOST_WEBHOOK_URL` | `.env` in the repo root on LM2, Grafana container env and contact point, Kibana connector `saii-mattermost` | 600 | as above, plus Grafana admins and everyone who reaches Kibana: neither Grafana's webhook integration nor Kibana's `.webhook` connector treats the URL as a secret field, and Kibana runs without login |
| Kibana encryption key `KIBANA_ENCRYPTION_KEY` | `logging/.env` on LM2 (created by `make elk-up`) | 600 | as above |

Every `.env` is gitignored. A backup copy lives only on the operator's laptop, never in Git, a screenshot, a runbook or Mattermost. Anyone with the webhook URL can post into `alerts`, so treat it like a password.

Rotate the webhook: delete `saii-alerts` in Mattermost (Integrations → Incoming Webhooks, or `docker exec saii-mattermost mmctl --local webhook delete <id>`), run `./mattermost/setup-mattermost.sh` (creates a new one and rewrites `.env`), then `docker compose up -d --no-deps grafana` and `make elk-alerting`. Rotating `KIBANA_ENCRYPTION_KEY` makes existing connectors and rules unreadable, so rerun `make elk-alerting` after it.

### logging (ELK)

`logging/compose.yaml` is a separate compose project `saii-elk`: Filebeat -> Logstash -> Elasticsearch -> Kibana, all 9.5.7. It runs next to the stack above and picks up its container logs.

```bash
make elk-up     # docker compose -f logging/compose.yaml up -d, then creates the kibana data views and imports the saved searches
make elk-down   # stop, keeps the data volumes
```

| Service | Port | What |
| --- | --- | --- |
| `elasticsearch` | 9200 | single node, heap 1 GB, security off (course setup only, no login) |
| `kibana` | 5601 | Discover, data views `logs-*`, `logs-zeiterfassung-*`, `logs-lm2-system-*`, `logs-lm2-docker-*`, saved searches from `logging/kibana/saved-searches.ndjson` |
| `logstash` | 9600 (API), 5000 on localhost | routes into the indices below, `20-ssh-auth.conf` parses ssh logins, `30-zeiterfassung-http.conf` the app's access and error lines |
| `filebeat` | – | reads `/var/log/{syslog,auth.log,kern.log}` and all docker container logs |

| Index | What |
| --- | --- |
| `logs-zeiterfassung-*` | containers whose name contains `zeiterfassung`, JSON lines land under `app.*` |
| `logs-lm2-system-*` | syslog, auth, kernel of the host |
| `logs-lm2-docker-*` | all other containers |

Test event without filebeat: `echo '{"message":"test","level":"ERROR"}' | nc -q1 localhost 5000` on LM2. Failed ssh logins (saved search `lm2-ssh-failed-logins`): `event.action: "ssh-login" and event.outcome: "failure"`. App errors (saved search `zeiterfassung-fehler`): `http.response.status_code >= 500 or log.level: ("ERROR" or "WARNING")`.

Logstash has no automatic config reload: after a pipeline change, `git pull` and `docker restart saii-logstash`. Filebeat buffers in the meantime.

## step by step

#### 1. registry and cluster

```bash
k3d registry create registry.localhost --port 5050
k3d cluster create saii --agents 0 \
  --registry-use k3d-registry.localhost:5050 \
  --port "8080:30080@loadbalancer" \
  --port "8081:80@loadbalancer" \
  --wait
kubectl config use-context k3d-saii
kubectl get nodes
kubectl get storageclass   # local-path (default)
```

`--agents 0` is on purpose. The data volume is `ReadWriteOnce` on `local-path`, which is node local, so all three prod replicas have to run on the same node to share it (see [ADR-0001](https://github.com/kcinay055679/HF_SAII_f-ju-gothe/blob/main/spec/adr/0001-k3d-single-node-cluster.md)). Port `8080` goes to the dev NodePort `30080`, port `8081` goes to Traefik, which serves the prod ingress.

#### 2. dev

Dev uses a local image that is imported straight into the cluster, no registry involved.

```bash
docker build --target test app            # unit tests, the build fails if one fails
docker build -t zeiterfassung:1.5 --build-arg APP_VERSION=1.5 app
k3d image import zeiterfassung:1.5 -c saii --mode direct
kubectl kustomize deploy/zeiterfassung/overlays/dev        # look at it before applying
kubectl apply -k deploy/zeiterfassung/overlays/dev
kubectl -n zeiterfassung-dev rollout status deployment/zeiterfassung
kubectl -n zeiterfassung-dev get pods,svc,pvc
```

#### 3. prod

Prod pulls from the k3d registry, like a real cluster would pull from a registry.

```bash
docker tag zeiterfassung:1.5 localhost:5050/zeiterfassung:1.5
docker push localhost:5050/zeiterfassung:1.5
kubectl apply -k deploy/zeiterfassung/overlays/prod
kubectl -n zeiterfassung-prod rollout status deployment/zeiterfassung
kubectl -n zeiterfassung-prod get pods,svc,pvc,ingress -o wide
```

The host pushes to `localhost:5050`, inside the cluster the same registry is `k3d-registry.localhost:5050`, which is the name the prod overlay uses.

#### 4. try it

```bash
curl -s localhost:8080/health
curl -s -X POST localhost:8080/person -H 'Content-Type: application/json' -d '{"name":"Anna Meyer"}'
curl -s -X POST localhost:8080/stamp -H 'Content-Type: application/json' \
  -d '{"name":"Anna Meyer","action":"EIN","note":"Support XYZ Kunde Meyer"}'
curl -s localhost:8080/board
curl -s localhost:8080/events
```

Persistence, the same thing `make smoke` checks:

```bash
kubectl -n zeiterfassung-dev delete pod -l app=zeiterfassung
kubectl -n zeiterfassung-dev rollout status deployment/zeiterfassung
curl -s localhost:8080/events   # the stamp is still there
```

## dev vs prod

| | dev | prod |
| --- | --- | --- |
| namespace | `zeiterfassung-dev` | `zeiterfassung-prod` |
| replicas | 1 | 3 |
| service | `NodePort` 30080 | `ClusterIP` + Traefik `Ingress` |
| image | `zeiterfassung:1.5`, imported | `k3d-registry.localhost:5050/zeiterfassung:1.5`, pulled |
| resources | 50m / 64Mi requested, 250m / 128Mi limit | 100m / 128Mi requested, 500m / 256Mi limit |
| url | `localhost:8080` | `zeiterfassung.localhost:8081` |

## api

| Method | Path | What it does |
| --- | --- | --- |
| `GET` | `/` | UI |
| `POST` | `/person` | creates the person if the name is new and selects it. Form => `303` to `/`, JSON => `201` (created) or `200` (already there) |
| `GET` | `/people` | all persons |
| `POST` | `/stamp` | form post => `303` to `/`, JSON post => `201` with the stamp. `400` on invalid input, `404` for an unknown person, `409` on a transition that isn't allowed |
| `GET` | `/board` | status and worked seconds today per person |
| `GET` | `/events` | last 20 stamps |
| `GET` | `/metrics` | Prometheus metrics: `http_requests_total` and `http_request_duration_seconds` by method, route template and status |
| `GET` | `/health` | writes a probe file to `/data` and queries the database, `503` if either fails |

Allowed transitions per person: out -> `EIN` -> working -> `PAUSE` -> on break -> `ZURUECK` -> working -> `AUS` -> out.

## tests and checks

```bash
make test    # unit tests in a container (state machine, persons, validation, escaping, concurrency, health)
make smoke   # against the running cluster, both environments
make scan    # trivy image scan, HIGH and CRITICAL only
```

## minikube equivalents

The course uses minikube everywhere, this is the mapping.

| minikube | here |
| --- | --- |
| `minikube start` | `k3d cluster create saii ...` |
| `minikube image load zeiterfassung:1.5` | `k3d image import zeiterfassung:1.5 -c saii --mode direct` |
| `minikube kubectl -- get pods` | `kubectl get pods` |
| `minikube service zeiterfassung` | fixed port mapping, `localhost:8080` |
| `minikube addons enable ingress` | Traefik ships with k3s |
| `minikube addons enable registry` | `k3d registry create` |
| `minikube delete` | `k3d cluster delete saii` |

## rootless docker

On rootless Docker, two things break with the k3d defaults. The Makefile detects rootless and handles both:

- the kubelet can't open `/dev/kmsg` inside the user namespace and k3s never becomes ready. Fix: `--k3s-arg "--kubelet-arg=feature-gates=KubeletInUserNamespace=true@server:*"` on `k3d cluster create`
- `k3d image import` starts a tools container that mounts `/var/run/docker.sock`, which doesn't exist on rootless. Fix: `--mode direct`

## layout

```text
app/                                Flask app, Dockerfile, tests
deploy/                             everything that runs in the cluster, see deploy/README.md
deploy/zeiterfassung/base/          deployment, service, pvc
deploy/zeiterfassung/overlays/dev/  1 replica, NodePort, imported image
deploy/zeiterfassung/overlays/prod/ 3 replicas, ClusterIP, ingress, registry image
smoke.sh                            end to end check against the cluster
docker-compose.yml                  app + Prometheus + node exporter + Grafana, for LM2
monitoring/prometheus/              scrape config and alert rules
monitoring/grafana/                 provisioned datasource and dashboard
monitoring/runbooks/                one runbook per alert (German)
monitoring/fault-data-readonly.sh   controlled 5xx fault for the alert tests, `make fault`
logging/                            ELK stack, Logstash pipelines, Kibana data views, saved searches and alert rules
mattermost/                         Mattermost compose project and its setup script
backup/                             DB backup, pull to LM1, restore, cron install (`make backup-install`)
infra/                              VM setup: netplan, hostnames, packages, Tailscale on KL1
docs/decisions.md                   every decision from planning
docs/abgabe.typ                     Tag 5 submission, `make docs` builds docs/abgabe.pdf in a container
```

The glossary and the ADRs live in the project repo [HF_SAII_f-ju-gothe](https://github.com/kcinay055679/HF_SAII_f-ju-gothe/tree/main/spec), which has this repo as a submodule.

## cleanup

> **Warning:** `make clean` deletes the cluster and the registry, including the volumes. All stamps are gone afterwards.

```bash
make clean
```
