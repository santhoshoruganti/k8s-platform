# LLD: Backstage

Back to [ARCHITECTURE.md](../../ARCHITECTURE.md) · Values: [apps/backstage/](../../apps/backstage/) · Argo CD app: [argocd-apps/dev/backstage.yaml](../../argocd-apps/dev/backstage.yaml)

| | |
|---|---|
| Chart | `charts/vendor/backstage` 2.13.0, sub-chart Bitnami `postgresql` |
| Image | `ghcr.io/backstage/backstage:1.55.2` (public demo image) |
| Deployed by | Argo CD, Application `backstage`, namespace `backstage` |
| URL / login | http://backstage.localhost: NGINX prompt `admin`/`admin`, then **Guest → Enter** (= `user:default/admin`) |

## Components

```mermaid
flowchart LR
  nic["NGINX controller"] --> vs["VirtualServer backstage<br/>backstage.localhost"]
  subgraph ns["namespace backstage"]
    vs -- "/ (Policy backstage-basic-auth)" --> svc["Service backstage :7007"]
    vs -- "/api/ (no Policy)" --> svc
    pol["Policy backstage-basic-auth"] -.-> ba[("Secret backstage-basic-auth<br/>htpasswd")]
    svc --> pod["Deployment backstage<br/>container backstage-backend :7007<br/>frontend + backend in one process"]
    cm1[("ConfigMap backstage-app-config")] -.-> pod
    cm2[("ConfigMap backstage-local-users<br/>→ /app/catalog/users.yaml")] -.-> pod
    pod -- "POSTGRES_HOST/PORT/USER/PASSWORD" --> pgsvc["Service backstage-postgresql :5432"]
    pgsvc --> pg["StatefulSet backstage-postgresql<br/>1 replica"]
    pg --> pvc[("PVC data-backstage-postgresql-0<br/>2 Gi")]
    bs[("Secret backstage-secrets<br/>POSTGRES_PASSWORD<br/>POSTGRES_ADMIN_PASSWORD")] -.-> pod & pg
  end
```

## Config loading order (later wins; lists are replaced, not merged)

```mermaid
flowchart LR
  a["/app/app-config.yaml<br/>(inside image: plugins on,<br/>catalog page at /, catalog rules)"] --> b["/app/app-config-from-configmap.yaml<br/>(from values.yaml + values-dev.yaml:<br/>URLs, Postgres, CSP, guest-as-admin,<br/>catalog locations)"]
  b --> c["${VAR} placeholders resolved<br/>from env (POSTGRES_*)"]
```

## Sign-in flow

```mermaid
sequenceDiagram
  actor U as Browser
  participant N as NGINX (VirtualServer)
  participant B as Backstage
  U->>N: GET / (no credentials)
  N-->>U: 401, browser prompt
  U->>N: GET / + Basic admin:admin
  N->>B: forward
  B-->>U: app (HTML + JS)
  U->>N: POST /api/auth/guest/refresh (no Policy on /api/)
  N->>B: forward
  B-->>U: Backstage token for user:default/admin
  U->>N: GET /api/catalog/... + Bearer token
  N->>B: forward
```

## Catalog sources
`./examples/entities.yaml`, `./examples/template/template.yaml`, `./examples/org.yaml` (demo data in the image)
and `/app/catalog/users.yaml` (user `admin`, group `platform-admins`).

## Known warnings (harmless)
- `Failed to initialize kubernetes backend`: the Kubernetes plugin is not configured.
- `events backend not found`: optional events plugin not in the demo image.
