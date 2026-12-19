# Platform quick guide

A 10-minute read for developers. Longer version: [ONBOARDING.md](../ONBOARDING.md).

## 1. The one-minute picture

The platform tools (NGINX, Argo CD, Prometheus/Grafana, Backstage) are **utilities**: software we run, not software we write.
Each one is:

```
upstream Helm chart (unchanged)  +  our values file  =  what runs in the cluster
charts/vendor/<chart>/              apps/<app>/values*.yaml
```

Your own services (frontend, APIs) are different: they live in **their own repo** with their own Kubernetes files,
and this platform just gives them a namespace and tells Argo CD to deploy them (section 4).

## 2. How a values file becomes a Deployment

A chart is a folder of **templates**: Kubernetes YAML with blanks (`{{ ... }}`). Our values file fills the blanks.

```
apps/backstage/values.yaml                charts/vendor/backstage/templates/backstage-deployment.yaml
──────────────────────────                ───────────────────────────────────────────────────────────
backstage:                                kind: Deployment
  image:                                  ...
    tag: "1.55.2"          ─── fills ───►   image: ghcr.io/backstage/backstage:{{ .Values.backstage.image.tag }}
  resources:                                resources: {{ .Values.backstage.resources }}
    limits: { memory: 1Gi } ─── fills ───►
```

Result after rendering (what Kubernetes actually receives):

```yaml
kind: Deployment
spec:
  template:
    spec:
      containers:
        - image: ghcr.io/backstage/backstage:1.55.2
          resources: { limits: { memory: 1Gi } }
```

- **Order:** chart defaults → `values.yaml` → `values-dev.yaml`. Later wins.
- **Anything you don't set keeps the chart default.**
- **See the result yourself:**
  `helm template backstage charts/vendor/backstage -f apps/backstage/values.yaml -f apps/backstage/values-dev.yaml`
- **Find which template uses a value:** `grep -rn "Values.backstage.resources" charts/vendor/backstage/templates/`

Who runs the rendering: **Argo CD** for backstage and monitoring (on `git push`), **helmfile** for ingress and Argo CD (`make up`).

## 3. Why we use upstream charts as-is (and don't edit them)

| If we edit the chart... | If we keep it unchanged and only use values... |
|---|---|
| Every upgrade means re-applying our edits by hand | Upgrade = change one version number, run `make vendor` |
| Nobody can tell what we changed vs. what upstream ships | Our changes are all in one small file per app |
| We own bugs in hundreds of YAML lines | The vendor (Backstage, Prometheus, ...) maintains them |
| Easy to break things silently | Values are the supported, documented interface |

**Rule:** never edit `charts/vendor/`. `make vendor` overwrites it.

**Need something the chart doesn't offer?**
1. Check `charts/vendor/<chart>/values.yaml`: most things already have a setting.
2. Add extra objects through the chart's escape hatch (`extraDeploy`, `extraManifests` or `extraObjects`, depending on the chart).
   That's how we add our VirtualServers and login Policies.
3. Still stuck: open an issue/PR upstream, or ask SRE.

This is a **platform** choice: we run many tools and want cheap upgrades. Your **own** apps are the opposite: you
write their manifests yourself, because you own the code (section 4).

## 4. Add a new repo + namespace for Argo CD to track

Example: a service `orders` in a new repo `github.com/santhoshoruganti/demo-apps`.

### Step 1: in the app repo (`demo-apps`)
Put plain Kubernetes files in a folder, for example:

```
demo-apps/
├── orders/                    application code + Dockerfile
└── deploy/orders/
    ├── kustomization.yaml     lists the files below (optional; plain folder also works)
    ├── deployment.yaml        image, replicas, requests/limits, probes
    ├── service.yaml           ClusterIP
    ├── virtualserver.yaml     host: orders.localhost, ingressClassName: nginx
    ├── servicemonitor.yaml    so Prometheus scrapes /metrics (optional)
    ├── hpa.yaml               optional
    └── pdb.yaml               optional
```

Rules from the platform (see the platform contract in ONBOARDING.md):
- Every container needs CPU/memory **requests** and a memory **limit** (the namespace quota requires them).
- Only namespaced objects. No Namespace, ResourceQuota, LimitRange, ClusterRole or LoadBalancer Service.
- Don't set `metadata.namespace`, or set it to `app-orders`.

### Step 2: in this platform repo: create the namespace
Copy `tenants/app-demo.yaml` to `tenants/app-orders.yaml` and change the name (and the quota numbers if needed):

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: app-orders        # must start with app- (or tools- for tooling)
# ... ResourceQuota and LimitRange as in app-demo.yaml, with namespace: app-orders
```

### Step 3: in this platform repo: tell Argo CD to track the repo
Create `argocd-apps/dev/orders.yaml`:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: orders
  namespace: argocd
spec:
  project: apps                       # apps → only app-* namespaces (tools → tools-*)
  source:
    repoURL: https://github.com/santhoshoruganti/demo-apps.git
    targetRevision: main
    path: deploy/orders               # folder with the Kubernetes files
  destination:
    server: https://kubernetes.default.svc
    namespace: app-orders
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    # no CreateNamespace: the platform creates it in Step 2
```

### Step 4: push and check
```bash
git add tenants/app-orders.yaml argocd-apps/dev/orders.yaml
git commit -m "Onboard orders service" && git push
```
Within ~3 minutes (or **Refresh** in the UI), http://argocd.localhost shows `orders` as Synced/Healthy,
and the app answers at http://orders.localhost.

### Good to know
- **Private repo?** Argo CD needs a read token once:
  `argocd repo add https://github.com/santhoshoruganti/demo-apps.git --username <you> --password <github-token>`
- **Repo outside `github.com/santhoshoruganti/`?** Add it to the `apps` project's `sourceRepos` in
  `apps/argocd/values-dev.yaml.gotmpl`, then `make up APP=argocd`.
- **Release a new version:** change the image tag in the app repo's `deploy/` and push. Argo CD deploys it.
  You don't touch this platform repo again.
- **Remove the app:** delete `argocd-apps/dev/orders.yaml` (Argo CD removes the app's objects), then
  delete `tenants/app-orders.yaml` and the namespace (`kubectl delete ns app-orders`; Argo CD never deletes namespaces on its own).

## 5. Checklist

| Where | What |
|---|---|
| App repo | `deploy/<app>/` with Deployment, Service, VirtualServer (+ ServiceMonitor, HPA, PDB) |
| App repo | requests/limits and probes on every container; image pushed to a registry |
| Platform repo | `tenants/app-<app>.yaml` (namespace + quota) |
| Platform repo | `argocd-apps/dev/<app>.yaml` (project `apps`, your repo, `path`, namespace) |
| Both | commit + push, then check Argo CD |
