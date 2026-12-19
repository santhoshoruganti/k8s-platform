# Onboarding guide (start here)

A plain-language map of this repo for someone new to it.

**Scope: this is the platform (SRE) repo.** It runs the shared tools (ingress, Argo CD, monitoring,
Backstage) and decides where other teams may deploy. Application code and its Kubernetes manifests
live in **separate repos**, which Argo CD deploys into namespaces this repo prepares (section 7).

```mermaid
flowchart LR
  p["Platform repo (this)<br/>SRE: tools, Argo CD projects,<br/>tenant namespaces + quotas"]
  a["Apps repo<br/>developers: code, Dockerfile,<br/>deploy/ manifests"]
  t["Tools repo<br/>MCP servers"]
  argo(("Argo CD<br/>(runs from this repo)"))
  p --> argo
  argo -- "project platform" --> k1["argocd, backstage,<br/>monitoring, app-*/tools-* namespaces"]
  argo -- "project apps" --> k2["app-* namespaces"]
  argo -- "project tools" --> k3["tools-* namespaces"]
  a -. "watched by" .-> argo
  t -. "watched by" .-> argo
```
 Short version: [docs/platform-quick-guide.md](docs/platform-quick-guide.md). Deeper detail: [ARCHITECTURE.md](ARCHITECTURE.md) and [docs/lld/](docs/lld/).

## 1. The idea in four sentences

1. Every service (Backstage, Grafana, ...) is installed from a **Helm chart**: a ready-made package of Kubernetes YAML with settings you can change.
2. We keep a **copy of each chart** in `charts/vendor/` and never edit it.
3. Our own settings live in **values files** in `apps/<app>/`. They override only what we need; everything else stays at the chart's default.
4. A **deployer** combines chart + values and installs them: **helmfile** for the two base services, **Argo CD** (reading this git repo) for everything else.

```mermaid
flowchart LR
  chart["charts/vendor/&lt;chart&gt;<br/>upstream chart, untouched"] --> d{"Deployer"}
  values["apps/&lt;app&gt;/values*.yaml<br/>our overrides"] --> d
  secrets["secrets/&lt;app&gt;.env<br/>passwords, NOT in git"] -- "make secrets-apply" --> k8s
  d -- "helmfile (make up): ingress, argocd" --> k8s[("Kubernetes cluster")]
  d -- "Argo CD (git push): backstage, monitoring" --> k8s
```

## 2. How each app is wired

| App | Chart (`charts/vendor/`) | Our values (`apps/`) | Deployed by | Defined in |
|---|---|---|---|---|
| ingress (NGINX) | `nginx-ingress` | `ingress/values.yaml` | helmfile | `helmfile.yaml.gotmpl` |
| argocd | `argo-cd` | `argocd/values.yaml`, `values-dev.yaml.gotmpl` | helmfile | `helmfile.yaml.gotmpl` |
| backstage | `backstage` | `backstage/values.yaml`, `values-dev.yaml` | Argo CD | `argocd-apps/dev/backstage.yaml` |
| monitoring | `kube-prometheus-stack` | `monitoring/values.yaml`, `values-dev.yaml` | Argo CD | `argocd-apps/dev/monitoring.yaml` |

Chart versions are listed in `charts/vendor/sources.txt`.

**Why two deployers?** Argo CD can't install itself, and it needs the ingress to be reachable. So helmfile installs those two; Argo CD installs the rest from git.

**How Argo CD finds apps ("app of apps"):** helmfile creates one Argo CD app, `platform-apps`, which watches the folder `argocd-apps/dev/`. Every file there is an Argo CD Application that says *"take chart X, add values files Y, install into namespace Z"*.

### Follow one app end to end: Backstage
Open these files in order:
1. `argocd-apps/dev/backstage.yaml`: says chart = `charts/vendor/backstage`, values = `apps/backstage/values.yaml` + `values-dev.yaml`, namespace = `backstage`.
2. `apps/backstage/values.yaml`: settings for every environment (image, database, resources).
3. `apps/backstage/values-dev.yaml`: settings only for local minikube (URLs, login, routing). Later files win.
4. `charts/vendor/backstage/values.yaml`: the chart's defaults, for everything we did *not* set.

### Values file naming
- `values.yaml`: same in every environment. No passwords.
- `values-dev.yaml`: local (minikube) only. Plain YAML for Argo CD apps.
- `values-dev.yaml.gotmpl`: same idea for helmfile apps; helmfile fills in `{{ .Values.domain }}` etc. from `environments/dev.yaml`.

## 3. What we override vs. leave at the chart default

Rule: **if a setting is not in `apps/<app>/`, the chart default is used.** Full defaults: `charts/vendor/<chart>/values.yaml`.
To see the final merged result for an Argo CD app:
`helm template backstage charts/vendor/backstage -f apps/backstage/values.yaml -f apps/backstage/values-dev.yaml`

### ingress (`nginx-ingress`)
| We set | Why |
|---|---|
| `controller.replicaCount: 1` | Local cluster, one is enough |
| `controller.ingressClass` (name `nginx`, default class) | Apps refer to class `nginx` |
| `controller.service.type: LoadBalancer` | `minikube tunnel` gives it 127.0.0.1 |
| `controller.resources` | Keep memory bounded |

**Left default:** NGINX config, ports 80/443, CRDs (VirtualServer, Policy) installed, snippets off.

### argocd (`argo-cd`)
| We set | Why |
|---|---|
| `configs.params.server.insecure: true` | Serve HTTP behind NGINX (no TLS locally) |
| `configs.secret.createSecret: false` | We create `argocd-secret` ourselves with the admin password |
| `dex.enabled: false`, `notifications.enabled: false` | Not used; saves memory |
| `*.resources` (controller, server, repoServer, applicationSet, redis) | Keep memory bounded |
| dev: `global.domain`, `configs.cm.url`, `server.ingress` | URL `http://argocd.localhost` |
| dev: `extraObjects` → Application `platform-apps` | The root "app of apps" |

**Left default:** single replicas, non-HA Redis, RBAC policies, ApplicationSet controller, sync intervals (~3 min).

### backstage (`backstage`)
| We set | Why |
|---|---|
| `backstage.image` (ghcr.io/backstage/backstage:1.55.2) | Pin the version |
| `backstage.args` (load image's `app-config.yaml`) | Enables UI plugins and catalog page |
| `backstage.appConfig` (title, database via `${POSTGRES_*}`) | App configuration |
| `backstage.resources` | Memory bounded, no CPU limit |
| `postgresql.auth` (`existingSecret: backstage-secrets`) | DB password from our Secret, not git |
| `postgresql.primary` (resources, 2 Gi disk) | Size the database |
| dev: `appConfig` URLs, CSP, guest login as `admin`, catalog locations | Local access and demo data |
| dev: `extraVolumes`/`extraVolumeMounts` + ConfigMap | Adds the `admin` user to the catalog |
| dev: `ingress.enabled: false` + `extraDeploy` (VirtualServer, Policy) | Routing with the admin/admin prompt |

**Left default:** 1 replica, Service port 7007, probes, security context, Bitnami Postgres image and settings.

### monitoring (`kube-prometheus-stack`)
| We set | Why |
|---|---|
| `fullnameOverride: monitoring` | Short names (`monitoring-grafana`, ...) |
| `prometheusOperator.admissionWebhooks/tls: false` | Avoids jobs that clash with Argo CD |
| `prometheus.prometheusSpec.*SelectorNilUsesHelmValues: false` | Scrape monitors from every app |
| `prometheus.prometheusSpec` retention 7d / 4 GB, 5 Gi disk | Keep metrics across restarts |
| `grafana.admin.existingSecret: monitoring-secrets` | Grafana password from our Secret |
| `grafana.persistence.enabled: false` | Dashboards come from the chart each start |
| `*.resources` (all components) | Memory bounded |
| dev: `kubeEtcd/kubeScheduler/kubeControllerManager/kubeProxy: false` | minikube can't expose them; avoids fake alerts |
| dev: `externalUrl`, `grafana.ini.server.root_url` | Correct links |
| dev: `extraManifests` (3 VirtualServers, 1 Policy) | URLs + admin/admin prompt |

**Left default:** all alert rules and Grafana dashboards, scrape intervals, exporter settings, image versions.

## 4. How a chart works (where the Kubernetes files are)

Helm calls this the **chart structure**; turning templates + values into YAML is **rendering**.

```
charts/vendor/<chart>/
├── Chart.yaml      chart name, version, list of sub-charts ("dependencies")
├── values.yaml     every setting with its default            ← apps/<app>/values*.yaml override these
├── charts/         sub-charts, same layout (e.g. backstage → postgresql)
└── templates/      the Kubernetes YAML with {{ placeholders }} ← Deployments, Services, ... are HERE
    ├── *-deployment.yaml, service.yaml, ingress.yaml, hpa.yaml, pdb.yaml, ...
    └── _helpers.tpl  reusable snippets (names, labels); creates nothing itself
```

| Term | Meaning here |
|---|---|
| Template | A file in `templates/` with placeholders like `{{ .Values.backstage.resources }}` |
| Values | The settings that fill those placeholders |
| Values precedence | chart `values.yaml` → `apps/<app>/values.yaml` → `values-dev.yaml` (later wins) |
| Rendering | `helm template`: merge values, fill templates, output plain Kubernetes YAML |
| Release | One installed copy of a chart (e.g. `backstage` in namespace `backstage`) |
| Sub-chart / dependency | A chart inside a chart (`charts/`), configured under its name, e.g. `postgresql:` |

**Example: one value's journey**

| You set in `apps/backstage/values.yaml` | Read by | Becomes |
|---|---|---|
| `backstage.image.tag: "1.55.2"` | `templates/k8s-platformment.yaml` (via `_helpers.tpl`) | `image: ghcr.io/backstage/backstage:1.55.2` |
| `backstage.resources` | `templates/k8s-platformment.yaml` | the container's `resources:` |
| `postgresql.primary.persistence.size: 2Gi` | `charts/postgresql/templates/primary/statefulset.yaml` | the Postgres volume size |

**Find where a value is used:** `grep -rn "Values.backstage.resources" charts/vendor/backstage/templates/`
**Find what a component accepts:** open its template, note the `.Values...` paths, check defaults in `values.yaml`.
A key no template reads does nothing, so a typo in a values file fails silently; check with `helm template`.

## 5. Secrets (passwords): how they are handled

**Golden rule: no real password is ever committed to git.**

```mermaid
flowchart LR
  ex["apps/&lt;app&gt;/secrets.example.env<br/>IN git: key names + local defaults"] -- "1. make secrets-init APP=x" --> env["secrets/&lt;app&gt;.env<br/>on your machine only (gitignored)"]
  env -- "2. make secrets-apply APP=x" --> s["Kubernetes Secrets<br/>&lt;app&gt;-secrets, &lt;app&gt;-basic-auth"]
  s -- "3. referenced by name in values.yaml<br/>(existingSecret, Policy)" --> app["Running app"]
```

| Secret in cluster | Holds | Made from | Used by |
|---|---|---|---|
| `backstage-secrets` | Postgres passwords | `secrets/backstage.env` | Postgres + Backstage |
| `backstage-basic-auth` | admin/admin prompt (hashed) | `secrets/backstage.env` (`BASIC_AUTH_*`) | NGINX Policy |
| `monitoring-secrets` | Grafana admin login | `secrets/monitoring.env` | Grafana |
| `monitoring-basic-auth` | Prometheus/Alertmanager prompt | `secrets/monitoring.env` | NGINX Policy |
| `argocd-secret` | Argo CD admin (bcrypt) | `secrets/argocd.env`, applied automatically on `make up` | Argo CD |

- Values files only contain the **name** of a Secret, never its content.
- Argo CD does **not** create these; they must exist before Argo CD syncs an app.
- Change a password: edit `secrets/<app>.env` → `make secrets-apply APP=<app>` (Argo CD: `make up APP=argocd`). Grafana also needs `kubectl -n monitoring rollout restart deploy/monitoring-grafana`.
- Kubernetes Secrets are only base64, not encrypted. Planned next step: Sealed Secrets (encrypted secrets that *can* live in git).

## 6. Platform contract (for app and tool repos)

What the platform **gives** every app:

| Item | Details |
|---|---|
| Namespace | `app-<name>` (apps) or `tools-<name>` (tools), created here in `tenants/` with a ResourceQuota and LimitRange |
| Deployment | An Argo CD Application in `argocd-apps/dev/`, in project `apps` or `tools`, pointing at your repo's `deploy/` folder |
| URL | `http://<name>.localhost` through NGINX (ingress class `nginx`); ship a `VirtualServer` |
| Metrics | Prometheus scrapes any `ServiceMonitor` / `PodMonitor` in any namespace |
| Alerts | Any `PrometheusRule` is loaded automatically |
| Catalog | Backstage, once your repo has a `catalog-info.yaml` registered |

What every app **must provide**:

| Item | Why |
|---|---|
| Kubernetes manifests in its own repo (`deploy/`), image from a registry (e.g. GHCR) | Argo CD deploys them; the platform repo never holds app manifests |
| CPU/memory **requests** and memory **limits** on every container | The namespace quota rejects pods without them (LimitRange fills defaults, max 1 Gi) |
| Liveness/readiness probes, `/metrics` endpoint + `ServiceMonitor` | Health in Argo CD, metrics in Grafana |
| Only namespaced resources, no `ResourceQuota`/`LimitRange` | Project `apps`/`tools` blocks cluster-wide objects; ask SRE for CRDs or RBAC |
| No `LoadBalancer` Services | Quota allows 0; use a VirtualServer instead |
| Secrets not in plain git | Until Sealed Secrets exists, ask SRE to create them |

**Onboard a new app:** (1) copy `tenants/app-demo.yaml` → `tenants/app-<name>.yaml`; (2) add `argocd-apps/dev/<name>.yaml`
with `project: apps`, `repoURL: <apps repo>`, `path: deploy/...`, `namespace: app-<name>`, and *no* `CreateNamespace`; (3) push.

## 7. Fresh setup, in order

```bash
make bootstrap                                        # minikube cluster
make secrets-init APP=backstage                       # create local .env files (once per machine)
make secrets-init APP=monitoring
make secrets-init APP=argocd
make secrets-apply APP=backstage                      # passwords into the cluster
make secrets-apply APP=monitoring
make up                                               # helmfile: ingress + Argo CD
make tunnel                                           # second terminal, keep open
# Argo CD now deploys Backstage and monitoring from git by itself (a few minutes)
```

URLs (all `admin` / `admin` locally): http://argocd.localhost · http://backstage.localhost · http://grafana.localhost · http://prometheus.localhost · http://alertmanager.localhost

## 8. Make commands (how to run things)

Run `make help` for the list. `APP=` picks one helmfile app (`ingress` or `argocd`); leave it out for both.

### Daily start / stop
| Command | What it does |
|---|---|
| `make bootstrap` | Start minikube (creates it the first time). Use after a reboot or `minikube stop`. |
| `make tunnel` | Makes `*.localhost` URLs work. Keep it running in its own terminal (asks for sudo). |
| `make status` | Helm releases, Argo CD apps (Synced/Healthy) and pods |
| `minikube stop` | Stop the cluster to free memory; everything comes back with `make bootstrap` |

### Deploy and change
| Command | What it does | Apps |
|---|---|---|
| `make up` / `make up APP=argocd` | Install or upgrade | ingress, argocd |
| `make diff APP=argocd` | Show what `make up` would change (run it first) | ingress, argocd |
| `make template APP=argocd` | Print the final YAML without deploying | ingress, argocd |
| `make lint` | Check charts + values for errors | ingress, argocd |
| `git commit` + `git push` | Deploy a change; Argo CD applies it (no make command) | backstage, monitoring |

### Secrets and charts
| Command | What it does |
|---|---|
| `make secrets-init APP=<app>` | Create `secrets/<app>.env` from the template (once per machine; never overwrites) |
| `make secrets-apply APP=<app>` | Push `secrets/<app>.env` into the cluster as Secrets (backstage, monitoring) |
| `make vendor CHART=<chart>` | Re-download a chart at the version in `charts/vendor/sources.txt` |

### Remove (careful)
| Command | What it does |
|---|---|
| `make down APP=<app>` | Uninstall a helmfile app; keeps its namespace, volumes and Secrets |
| `make purge APP=<app>` | Uninstall **and delete its namespace and data** |

Argo CD apps are not removed with make: delete their file from `argocd-apps/dev/` and push (Argo CD prunes them).
Running `make down` without `APP=` removes Argo CD too, and then nothing keeps Backstage/monitoring in sync.

## 9. Everyday tasks

| I want to... | Do this |
|---|---|
| Change Backstage or monitoring config | Edit `apps/<app>/values*.yaml`, commit, push. Argo CD applies it in ~3 min (or **Refresh** in its UI). |
| Change ingress or Argo CD config | Edit `apps/<app>/...`, then `make diff APP=<app>` and `make up APP=<app>`. |
| Upgrade a chart | Edit version in `charts/vendor/sources.txt` → `make vendor CHART=<chart>` → review `git diff` → deploy as above. |
| Add a new app | See "Adding a new app" in [README.md](README.md). |
| See what's running | `make status`, or the Argo CD UI. |
| Something is broken | Argo CD UI (red app → click the failing resource → events/logs), then `kubectl -n <ns> get pods` and `kubectl -n <ns> logs <pod>`. |

**Don't:** edit files in `charts/vendor/` (overwritten on upgrade), `kubectl edit` Argo CD-managed resources (Argo CD reverts them), or commit anything from `secrets/`.

## 10. Glossary

| Term | Meaning |
|---|---|
| Helm chart | Package of templated Kubernetes YAML |
| Values file | Settings that fill the chart's templates |
| helmfile | Tool that installs several charts from one file (`helmfile.yaml.gotmpl`) |
| Argo CD | Watches git and keeps the cluster matching it (GitOps) |
| Application | Argo CD object: "this chart + these values → this namespace" |
| Sync / self-heal / prune | Apply git to cluster / undo manual changes / delete what git removed |
| VirtualServer / Policy | F5 NGINX routing rule / extra rule such as a password prompt |
| Namespace | A folder-like boundary in the cluster; one per app here |
