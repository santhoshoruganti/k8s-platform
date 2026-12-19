# backstage

| | |
|---|---|
| Chart | `charts/vendor/backstage` 2.13.0 (app 1.55.2) |
| Namespace / release | `backstage` / `backstage` |
| Deployed by | Argo CD, Application `backstage` (`argocd-apps/dev/backstage.yaml`), auto-sync from `main` |
| Depends on | `ingress` (only for the browser URL; port-forward works without it) |
| URL (dev) | http://backstage.localhost (needs `make tunnel` running) |
| Login (dev) | browser prompt `admin` / `admin`, then click **Guest → Enter** (signed in as `user:default/admin`) |
| Secrets | `backstage-secrets` (DB passwords) and `backstage-basic-auth` (login), both built from `secrets/backstage.env` |

## Files
- `values.yaml`: base config shared by all environments. No secrets.
- `values-dev.yaml`: minikube overrides (URLs, catalog, guest-as-admin, VirtualServer + login policy).
  Plain YAML, because Argo CD can't run helmfile templating; keep it in step with `environments/dev.yaml`.
- `secrets.example.env`: the keys `secrets/backstage.env` must contain.

## Run
```bash
make secrets-init APP=backstage    # first time only
make secrets-apply APP=backstage   # Secrets are not in git; Argo CD expects them to exist
# then edit apps/backstage/*, commit and push: Argo CD syncs within ~3 minutes
make tunnel                        # in a second terminal, then open the URL
```
Preview a change before pushing:
`helm template backstage charts/vendor/backstage -n backstage -f apps/backstage/values.yaml -f apps/backstage/values-dev.yaml`.
Don't `kubectl edit` Backstage resources: Argo CD's self-heal reverts them to what git says.

## How the login works (dev)
Backstage has no username/password sign-in of its own, so the password lives in NGINX:

- An NGINX `VirtualServer` (not a plain Ingress) routes `backstage.localhost`.
  Path `/` has a `basicAuth` Policy (the `admin`/`admin` prompt). Path `/api/` has none, because
  Backstage's API calls carry its own `Authorization: Bearer` token, which basic auth would reject.
- After the prompt, Backstage's **Guest** sign-in is mapped to the `admin` user and `platform-admins`
  group (defined in the `backstage-local-users` ConfigMap).
- To change the password: edit `BASIC_AUTH_PASSWORD` in `secrets/backstage.env`, then `make secrets-apply APP=backstage`.

## How the DB password reaches Backstage
`secrets/backstage.env` → `scripts/secrets-apply.sh` (helmfile presync hook) → Secret
`backstage-secrets` → Postgres reads it through `postgresql.auth.existingSecret`, and the chart
injects it into the Backstage pod as `POSTGRES_PASSWORD` → `app-config` resolves `${POSTGRES_PASSWORD}`.

## Debug
```bash
kubectl -n backstage get pods
kubectl -n backstage logs deploy/backstage -f
kubectl -n backstage port-forward svc/backstage 7007:7007   # bypasses ingress
```

## Rotate the DB password
Postgres sets passwords only on first start, so changing the env file alone isn't enough:
delete the Postgres data (`kubectl -n backstage delete statefulset backstage-postgresql` and
`kubectl -n backstage delete pvc -l app.kubernetes.io/instance=backstage`; this wipes the DB), edit
`secrets/backstage.env`, run `make secrets-apply APP=backstage`, then let Argo CD re-create Postgres (Sync in the UI).
