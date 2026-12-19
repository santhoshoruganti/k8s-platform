# Architecture

How the platform fits together. Detailed per-service designs (LLDs) live in [docs/lld/](docs/lld/).
Diagrams are [Mermaid](https://mermaid.js.org): they render on GitHub and in VS Code's Markdown preview,
and they are plain text, so update them in the same commit as the change they describe.
[docs/diagrams/](docs/diagrams/) holds animated SVG versions of two flows, as a visual aid only.

| Document | What it shows |
|---|---|
| This file | The big picture: layers, request flow, deploy flow, secrets, key decisions |
| [docs/lld/gitops-argocd-mapping.md](docs/lld/gitops-argocd-mapping.md) | How every app maps to helmfile or to an Argo CD Application, and the files each one reads |
| [docs/lld/ingress.md](docs/lld/ingress.md) | F5 NGINX ingress controller, hostnames, VirtualServers, basic-auth Policies |
| [docs/lld/argocd.md](docs/lld/argocd.md) | Argo CD components, admin login, app of apps |
| [docs/lld/backstage.md](docs/lld/backstage.md) | Backstage, Postgres, config loading, login flow |
| [docs/lld/monitoring.md](docs/lld/monitoring.md) | Prometheus, Alertmanager, Grafana, exporters |

## 1. Layers

```mermaid
flowchart TB
  subgraph mac["Your Mac"]
    browser["Browser<br/>*.localhost"]
    make["make / helmfile"]
    secrets["secrets/*.env<br/>(gitignored)"]
    tunnel["minikube tunnel<br/>127.0.0.1:80"]
  end
  github[("GitHub<br/>santhoshoruganti/backstage-deploy<br/>branch main")]

  subgraph k8s["minikube cluster (Docker driver, 6 CPU / 6 GB)"]
    subgraph boot["Bootstrap layer: deployed by helmfile"]
      ingress["ns ingress<br/>F5 NGINX Ingress Controller"]
      argocd["ns argocd<br/>Argo CD"]
    end
    subgraph apps["App layer: deployed by Argo CD from git"]
      backstage["ns backstage<br/>Backstage + Postgres"]
      monitoring["ns monitoring<br/>Prometheus, Alertmanager, Grafana"]
    end
  end

  make -- "make up" --> boot
  make -- "make secrets-apply" --> apps
  secrets -.-> make
  argocd -- "pulls every ~3 min" --> github
  argocd -- "syncs" --> apps
  browser --> tunnel --> ingress
  ingress --> argocd & backstage & monitoring
```

- **Bootstrap layer** (helmfile, `make up`): only what Argo CD itself needs, the ingress controller and Argo CD.
- **App layer** (Argo CD): everything else. Change it by pushing to git, never with `make up` or `kubectl edit`.
- **Secrets** never go to git: `secrets/<app>.env` on your Mac → `make secrets-apply` → Kubernetes Secrets.

## 2. Request flow (browser → app)

```mermaid
flowchart LR
  b["Browser<br/>http://backstage.localhost"] --> t["minikube tunnel<br/>127.0.0.1:80"]
  t --> svc["Service nginx-ingress-controller<br/>LoadBalancer :80"]
  svc --> nic["NGINX controller pod"]
  nic -- "Host header picks the route" --> vs["VirtualServer / Ingress<br/>per app"]
  vs -- "optional basic-auth Policy" --> app["App Service → Pod"]
```

**Animated view** (illustration only; the diagram above is the reference):

![Animated request flow: browser to Backstage, with and without the password prompt](docs/diagrams/request-flow.svg)

Every app shares port 80 and is told apart by **hostname** (`backstage.localhost`, `argocd.localhost`,
`grafana.localhost`, `prometheus.localhost`, `alertmanager.localhost`). Browsers resolve `*.localhost`
to 127.0.0.1 and treat it as a secure context, which Backstage needs.

## 3. Deploy flow (change → running)

```mermaid
sequenceDiagram
  actor You
  participant Git as GitHub (main)
  participant Root as Argo CD app "platform-apps"
  participant App as Argo CD app (backstage / monitoring)
  participant K8s as Cluster
  You->>Git: edit apps/<app>/values*.yaml, commit, push
  Root->>Git: poll argocd-apps/dev/ (~3 min, or Refresh)
  Root->>App: create / update Application
  App->>Git: helm template charts/vendor/<chart> + values files
  App->>K8s: apply diff (auto-sync, prune, self-heal)
  K8s-->>App: health status
```

**Animated view** (illustration only; the diagram above is the reference):

![Animated GitOps deploy flow: git push to running in the cluster](docs/diagrams/gitops-deploy-flow.svg)

Bootstrap changes (ingress, Argo CD) instead go: edit → `make diff APP=<app>` → `make up APP=<app>`.

## 4. Secrets flow

```mermaid
flowchart LR
  ex["apps/&lt;app&gt;/secrets.example.env<br/>(in git, key names + local defaults)"] -- "make secrets-init" --> env["secrets/&lt;app&gt;.env<br/>(gitignored)"]
  env -- "make secrets-apply<br/>scripts/secrets-apply.sh" --> s1["Secret &lt;app&gt;-secrets"]
  env -- "scripts/basic-auth-apply.sh<br/>(if BASIC_AUTH_* set)" --> s2["Secret &lt;app&gt;-basic-auth<br/>(htpasswd)"]
  env -- "helmfile presync hook<br/>scripts/argocd-admin-apply.sh" --> s3["Secret argocd-secret<br/>(bcrypt admin password)"]
```

## 5. Key decisions

Short records of *why*, so later changes don't undo them by accident.

| Decision | Why | Where |
|---|---|---|
| F5 NGINX Ingress Controller, not `kubernetes/ingress-nginx` | The community project was retired in March 2026 | `apps/ingress/` |
| Hostnames `*.localhost` | No `/etc/hosts` edits; browsers treat them as secure (Backstage fails on plain-http `*.nip.io` with `crypto.randomUUID is not a function`) | `environments/dev.yaml` |
| Charts vendored in `charts/vendor/` | Upgrades are reviewable git diffs; deploys need no chart repository | `charts/vendor/sources.txt` |
| helmfile for bootstrap, Argo CD for apps | Argo CD can't deploy itself before it exists; everything else is GitOps | `helmfile.yaml.gotmpl`, `argocd-apps/` |
| Plain `values-dev.yaml` for Argo CD apps | Argo CD can't run helmfile templating; keep them in step with `environments/dev.yaml` | `apps/backstage/`, `apps/monitoring/` |
| Secrets outside git (`make secrets-apply`) | Kubernetes Secrets are only base64; next step is Sealed Secrets | `secrets/`, `scripts/` |
| Backstage: basic auth on `/` but not `/api/` | Backstage's API calls carry their own Bearer token, which basic auth would reject | `apps/backstage/values-dev.yaml` |
| Backstage loads the image's `app-config.yaml` first | It enables the frontend plugins and the catalog at `/`; without it the UI shows 404 and errors | `apps/backstage/values.yaml` |
| Backstage CSP `upgrade-insecure-requests: false` | Over plain http the browser otherwise upgrades script URLs to https and the page stays blank | `apps/backstage/values-dev.yaml` |
| Prometheus operator admission webhook off | Its certificate-patching jobs fight Argo CD's self-heal | `apps/monitoring/values.yaml` |
| minikube control-plane scrapes off | minikube binds them to 127.0.0.1; their "down" alerts would fire forever | `apps/monitoring/values-dev.yaml` |
| Argo CD projects `platform` / `apps` / `tools` | Other repos may only deploy namespaced objects into `app-*` / `tools-*`, never into platform namespaces | `apps/argocd/values-dev.yaml.gotmpl` |
| Tenant namespaces created by the platform, with quota + LimitRange | One app can't starve the others; apps can't raise their own limits | `tenants/` |
| minikube 6 CPU / 6 GB | At 2 CPU / 4 GB the API server stalled once monitoring started | `bootstrap/minikube-start.sh` |

## 6. Keeping the docs useful

Keep these up to date (in the same commit as the change):

1. **Section 1 (layers)** when an app is added or moves between helmfile and Argo CD.
2. **The app's LLD** in `docs/lld/` when its routes, Secrets, storage or components change.
3. **[gitops-argocd-mapping.md](docs/lld/gitops-argocd-mapping.md)** when an Application is added or its source files change.
4. **Section 5 (key decisions)**: one row for every non-obvious choice, especially workarounds.

Worth adding later, when the platform grows: a **runbook** (how to recover from common failures),
and a network/TLS diagram once the VM environment with HTTPS exists.
