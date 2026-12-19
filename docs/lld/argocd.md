# LLD: Argo CD

Back to [ARCHITECTURE.md](../../ARCHITECTURE.md) · Values: [apps/argocd/](../../apps/argocd/) · Mapping: [gitops-argocd-mapping.md](gitops-argocd-mapping.md)

| | |
|---|---|
| Chart | `charts/vendor/argo-cd` 10.20.12 (Argo CD v3.6.6) |
| Deployed by | helmfile, release `argocd`, namespace `argocd` |
| URL / login | http://argocd.localhost, `admin` / `admin` (from `secrets/argocd.env`) |
| Turned off | Dex (SSO), notifications controller |

## Components

```mermaid
flowchart LR
  user["Browser / argocd CLI"] --> ing["Ingress argocd-server<br/>argocd.localhost"]
  subgraph ns["namespace argocd"]
    ing --> server["Deployment argocd-server<br/>UI + API, plain HTTP (server.insecure)"]
    server --> redis["Deployment argocd-redis<br/>cache"]
    server --> repo["Deployment argocd-repo-server<br/>git clone + helm template"]
    ctrl["StatefulSet argocd-application-controller<br/>compares git vs cluster, syncs"] --> repo
    ctrl --> redis
    appset["Deployment argocd-applicationset-controller"]
    sec[("Secret argocd-secret<br/>admin.password (bcrypt)<br/>server.secretkey")]
    server -.-> sec
    apps["Applications<br/>platform-apps, backstage, monitoring"]
    ctrl -.-> apps
  end
  repo -- "https, public repo, no credentials" --> gh[("GitHub<br/>backstage-deploy@main")]
  ctrl -- "apply / prune / self-heal" --> cluster["namespaces backstage, monitoring"]
```

## Admin password flow

```mermaid
flowchart LR
  env["secrets/argocd.env<br/>ARGOCD_ADMIN_PASSWORD"] --> hook["helmfile presync hook<br/>scripts/argocd-admin-apply.sh"]
  hook -- "bcrypt ($2a$) + mtime,<br/>only if SHA-256 annotation changed" --> sec["Secret argocd-secret"]
  sec --> server["argocd-server login"]
```

- The chart's own `argocd-secret` is off (`configs.secret.createSecret: false`), so there is no
  `argocd-initial-admin-secret`.
- Re-hashing changes `admin.passwordMtime`, which logs everyone out, so the script only re-hashes when the password changed.
- `argocd-server` adds `server.secretkey` itself; `kubectl apply` leaves that key alone.
