# LLD: app → deployer mapping (helmfile and Argo CD)

Back to [ARCHITECTURE.md](../../ARCHITECTURE.md).

## Who deploys what

| App | Namespace | Deployed by | Definition | Chart | Values |
|---|---|---|---|---|---|
| ingress | `ingress` | helmfile | `helmfile.yaml.gotmpl` release `nginx-ingress` | `charts/vendor/nginx-ingress` | `apps/ingress/values.yaml` |
| argocd | `argocd` | helmfile | `helmfile.yaml.gotmpl` release `argocd` | `charts/vendor/argo-cd` | `apps/argocd/values.yaml`, `values-dev.yaml.gotmpl` |
| platform-apps (root) | `argocd` | helmfile, inside the argocd release | `apps/argocd/values-dev.yaml.gotmpl` → `extraObjects` | (plain manifests) | `argocd-apps/dev/` |
| backstage | `backstage` | Argo CD | `argocd-apps/dev/backstage.yaml` | `charts/vendor/backstage` | `apps/backstage/values.yaml`, `values-dev.yaml` |
| tenants | `app-*`, `tools-*` | Argo CD | `argocd-apps/dev/tenants.yaml` | (plain YAML) | `tenants/*.yaml` |
| monitoring | `monitoring` | Argo CD | `argocd-apps/dev/monitoring.yaml` | `charts/vendor/kube-prometheus-stack` | `apps/monitoring/values.yaml`, `values-dev.yaml` |

## Projects (who may deploy where)

| Project | Source repos | Allowed namespaces | Cluster-wide objects |
|---|---|---|---|
| `platform` | this repo | argocd, backstage, monitoring, kube-system, app-\*, tools-\* | all |
| `apps` | `github.com/santhoshoruganti/*` | app-\* | none; ResourceQuota/LimitRange blocked |
| `tools` | `github.com/santhoshoruganti/*` | tools-\* | none; ResourceQuota/LimitRange blocked |

Defined in `apps/argocd/values-dev.yaml.gotmpl` (created by helmfile, before any sync).

## App of apps

```mermaid
flowchart TB
  hf["helmfile release argocd<br/>(make up APP=argocd)"] -- "extraObjects" --> root
  subgraph argo["namespace argocd"]
    root["Application platform-apps<br/>path: argocd-apps/dev"]
    bs["Application backstage"]
    mon["Application monitoring"]
  end
  subgraph git["GitHub repo, branch main"]
    dir["argocd-apps/dev/<br/>backstage.yaml<br/>monitoring.yaml"]
    bchart["charts/vendor/backstage"]
    bval["apps/backstage/values.yaml<br/>apps/backstage/values-dev.yaml"]
    mchart["charts/vendor/kube-prometheus-stack"]
    mval["apps/monitoring/values.yaml<br/>apps/monitoring/values-dev.yaml"]
  end
  root -- "reads" --> dir
  root -- "creates" --> bs & mon
  bs -- "helm template" --> bchart & bval
  mon -- "helm template" --> mchart & mval
  bs -- "deploys to" --> nsb["namespace backstage"]
  mon -- "deploys to" --> nsm["namespace monitoring"]
```

## Application settings (all apps)

| Setting | Value | Effect |
|---|---|---|
| `source.repoURL` / `targetRevision` | GitHub repo / `main` | What Argo CD deploys |
| `source.path` | `charts/vendor/<chart>` | The vendored chart |
| `helm.valueFiles` | `../../../apps/<app>/values.yaml`, `values-dev.yaml` | Our config, later file wins |
| `syncPolicy.automated.prune` | `true` | Resources removed from git are deleted |
| `syncPolicy.automated.selfHeal` | `true` | Manual `kubectl` changes are reverted |
| `syncOptions` | `CreateNamespace=true` (+ `ServerSideApply=true` for monitoring, whose CRDs are too large for client-side apply) | |

## What is *not* in git (must exist before Argo CD syncs)

| Secret | Namespace | Created by |
|---|---|---|
| `backstage-secrets`, `backstage-basic-auth` | `backstage` | `make secrets-apply APP=backstage` |
| `monitoring-secrets`, `monitoring-basic-auth` | `monitoring` | `make secrets-apply APP=monitoring` |
| `argocd-secret` | `argocd` | helmfile presync hook `scripts/argocd-admin-apply.sh` |

## Adding an app to Argo CD

1. Vendor its chart (`charts/vendor/sources.txt`, `make vendor CHART=<chart>`).
2. Add `apps/<app>/values.yaml` + `values-dev.yaml` (+ `secrets.example.env`, then `make secrets-apply APP=<app>`).
3. Copy `argocd-apps/dev/backstage.yaml` to `argocd-apps/dev/<app>.yaml`; change name, path, values, namespace.
4. Push. `platform-apps` creates the Application; add a row to the table above.
