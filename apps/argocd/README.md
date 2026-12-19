# argocd

| | |
|---|---|
| Chart | `charts/vendor/argo-cd` 10.20.12 (Argo CD v3.6.6) |
| Namespace / release | `argocd` / `argocd` |
| Depends on | `ingress` (only for the browser URL; port-forward works without it) |
| URL (dev) | http://argocd.localhost (needs `make tunnel` running) |
| Login (dev) | `admin` / `admin` |
| Secret | `argocd-secret`, built from `secrets/argocd.env` by `scripts/argocd-admin-apply.sh` |

## Files
- `values.yaml`: base config (plain-HTTP server behind the ingress, no Dex/notifications, resource limits).
- `values-dev.yaml.gotmpl`: minikube overrides (hostname, URL, ingress) and the root Application `platform-apps`.
- `secrets.example.env`: the keys `secrets/argocd.env` must contain.

## Run
```bash
make secrets-init APP=argocd   # first time only; the default password is admin
make up APP=argocd
make tunnel                    # in a second terminal, then open http://argocd.localhost
```

## How the admin password works
`secrets/argocd.env` (`ARGOCD_ADMIN_PASSWORD`) → `scripts/argocd-admin-apply.sh` (helmfile presync hook)
bcrypt-hashes it into `argocd-secret`. The chart's own `argocd-secret` is turned off
(`configs.secret.createSecret: false`), so no `argocd-initial-admin-secret` is created either.
The script re-hashes only when the password changed, because a new hash logs everyone out.

To change it: edit `secrets/argocd.env`, then `make up APP=argocd`.

## CLI
```bash
brew install argocd
argocd login argocd.localhost --plaintext --grpc-web --username admin --password admin
argocd app list
```

## Debug
```bash
kubectl -n argocd get pods
kubectl -n argocd logs deploy/argocd-server -f
kubectl -n argocd port-forward svc/argocd-server 8080:80   # bypasses ingress: http://localhost:8080
```

## What it deploys (app of apps)
The root Application `platform-apps` (defined in `values-dev.yaml.gotmpl`, created by helmfile) watches
`argocd-apps/dev/` in https://github.com/santhoshoruganti/backstage-deploy and creates every
Application in it. Today that is `backstage`. All apps auto-sync, prune and self-heal.

Argo CD checks git every ~3 minutes. To sync at once: **Refresh** in the UI, or
`argocd app sync backstage`.

## Next
Secrets are still created by `make secrets-apply`, outside git. Next stage: Sealed Secrets,
so encrypted secrets can live in git and Argo CD deploys them too.
