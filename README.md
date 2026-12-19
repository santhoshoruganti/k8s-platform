# k8s-platform

A local Kubernetes platform on minikube, in two layers:

- **Bootstrap, deployed with helmfile** (`make up`): the ingress controller and Argo CD.
- **Apps, deployed by Argo CD from this git repo** (GitOps): Backstage, and later everything else.
  Change an app by committing to `apps/<app>/` and pushing; Argo CD syncs it within ~3 minutes.

| App | Namespace | Chart | Deployed by | Status |
|---|---|---|---|---|
| `ingress` | `ingress` | charts/vendor/nginx-ingress 2.9.2 (F5 NGINX) | helmfile | ✅ |
| `argocd` | `argocd` | charts/vendor/argo-cd 10.20.12 | helmfile | ✅ |
| `backstage` | `backstage` | charts/vendor/backstage 2.13.0 | Argo CD | ✅ |
| `monitoring` | `monitoring` | charts/vendor/kube-prometheus-stack 96.9.0 | Argo CD | ✅ |
| `tenants` | `app-*`, `tools-*` | plain YAML in `tenants/` | Argo CD | ✅ namespaces + quotas for other repos |

New here? Read [docs/platform-quick-guide.md](docs/platform-quick-guide.md) (10 min), then [ONBOARDING.md](ONBOARDING.md). Design docs: [ARCHITECTURE.md](ARCHITECTURE.md) (big picture, key decisions) and [docs/lld/](docs/lld/) (one LLD per service).

Git repo Argo CD deploys from: https://github.com/santhoshoruganti/k8s-platform (branch `main`).

## Prerequisites
```bash
brew install minikube helm helmfile
helm plugin install https://github.com/databus23/helm-diff --verify=false
```
Docker Desktop: **12 GB of memory or more** (Settings > Resources). minikube gets 6 CPUs / 6 GB by default,
which the platform alone nearly fills (~4.5 GB); apps and tools in `app-*`/`tools-*` need more
(after raising Docker's memory: `docker update --memory 8g --memory-swap 8g minikube`).

## Quick start
```bash
make bootstrap                    # minikube + metrics-server + namespaces
make secrets-init APP=backstage   # creates secrets/backstage.env with random passwords
make secrets-init APP=argocd      # creates secrets/argocd.env (admin password: admin)
make secrets-init APP=monitoring  # creates secrets/monitoring.env (Grafana/Prometheus login: admin)
make secrets-apply APP=backstage  # puts Backstage's secrets into the cluster (Argo CD needs them)
make secrets-apply APP=monitoring
make up                           # ingress + Argo CD; Argo CD then deploys Backstage from git
make tunnel                       # separate terminal; keep it running (asks for sudo)
open http://backstage.localhost  # login admin / admin, then Guest → Enter
open http://argocd.localhost     # login admin / admin
open http://grafana.localhost    # login admin / admin
```
Run `make help` for all commands (`diff`, `down`, `purge`, `status`, `template`, `lint`).

## Layout
```
helmfile.yaml.gotmpl   bootstrap releases (ingress, Argo CD): chart, values, labels, hooks
tenants/               namespaces (app-*, tools-*) with quotas for workloads from other repos
argocd-apps/<env>/     Argo CD Applications, one file per app it deploys (read by the root app "platform-apps")
environments/<env>.yaml  settings for a whole environment (domain, ingress class, git repo)
apps/<app>/            one folder per app, always the same shape:
  values.yaml              base config (no secrets, no env specifics)
  values-<env>.yaml[.gotmpl] env overrides: .gotmpl (templated from environments/<env>.yaml) for
                           helmfile apps, plain .yaml for Argo CD apps (Argo CD can't run helmfile)
  secrets.example.env      the secret keys the app needs (fake values; committed)
  README.md                owner notes: URL, dependencies, debugging
ONBOARDING.md          beginner guide: how apps, charts, Argo CD and secrets connect
ARCHITECTURE.md        architecture overview, diagrams, key decisions
docs/lld/              low-level design per service + Argo CD mapping
charts/                our own charts (generic chart for stateless apps)
bootstrap/             one-time cluster setup
scripts/               secrets tooling (secrets-apply.sh, basic-auth-apply.sh, argocd-admin-apply.sh), vendor-chart.sh
secrets/               GITIGNORED: real secret values, one <app>.env per app
```

## Ports and URLs
Every app is reached on **one shared port (80) through the ingress, and told apart by hostname**,
not by giving each app its own port. Inside the cluster each pod has its own IP, so two apps can
both listen on, say, port 8080 without clashing. Only `kubectl port-forward` uses ports on your
Mac, so each app gets its own local port there:

| App | Browser URL (`make tunnel` running) | Service port | Port-forward local port |
|---|---|---|---|
| backstage | http://backstage.localhost | 7007 | 7007 |
| Grafana | http://grafana.localhost (admin / admin) | 80 | 3000 |
| Prometheus | http://prometheus.localhost (admin / admin prompt) | 9090 | 9090 |
| Alertmanager | http://alertmanager.localhost (admin / admin prompt) | 9093 | 9093 |
| argocd | http://argocd.localhost | 80 | 8080 |

When you add an app, pick a new hostname and a free row in this table.
Use Chrome or Firefox: they resolve `*.localhost` by themselves. Safari does not, so for Safari add
`127.0.0.1 backstage.localhost` to `/etc/hosts`.

## Chart versions and upgrades
Upstream charts are **vendored**: copied unchanged, sub-charts included, into `charts/vendor/<name>/`.
Their source and version are listed in `charts/vendor/sources.txt`, and deploys never download a chart.
Our own charts (such as `charts/stateless-app`) sit directly in `charts/`.

To upgrade a chart:
1. Find versions: `helm search repo backstage --versions | head`
   (once: `helm repo add backstage https://backstage.github.io/charts`). Read the chart's changelog.
2. Change the version in `charts/vendor/sources.txt`, then `make vendor CHART=backstage`.
3. Review `git diff charts/vendor/backstage`, then `make diff APP=backstage` and `make up APP=backstage`.

Never edit files under `charts/vendor/`: `make vendor` overwrites them. Customize in `apps/<app>/values*.yaml`.

## Secrets
No secret value is ever stored in git or in Helm values.

```
secrets/<app>.env ──(scripts/secrets-apply.sh, run as a helmfile presync hook)──▶ Secret <app>-secrets
   ──▶ chart reads it (existingSecret / secretKeyRef / envFrom) ──▶ app-config "${VAR}" placeholders
```

Kubernetes Secrets are only base64-encoded, not encrypted, which is why the source file stays
out of git. Planned next stage: Sealed Secrets (encrypted secrets committed for Argo CD), then
External Secrets Operator + Vault.

## Adding a new app (deployed by Argo CD)
1. Upstream chart: add it to `charts/vendor/sources.txt` and run `make vendor CHART=<chart>`.
2. Create `apps/<name>/` with `values.yaml`, `values-dev.yaml` (plain YAML) and `README.md`.
3. If it needs secrets: add `secrets.example.env`, then `make secrets-init APP=<name>` and
   `make secrets-apply APP=<name>`.
4. Copy `argocd-apps/dev/backstage.yaml` to `argocd-apps/dev/<name>.yaml` and change the names/paths.
5. Commit and push. Argo CD picks up the new Application and deploys it; watch it at http://argocd.localhost.

Only cluster plumbing that Argo CD itself depends on goes in `helmfile.yaml.gotmpl`.
