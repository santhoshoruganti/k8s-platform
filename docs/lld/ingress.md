# LLD: ingress (F5 NGINX Ingress Controller)

Back to [ARCHITECTURE.md](../../ARCHITECTURE.md) · Values: [apps/ingress/](../../apps/ingress/)

| | |
|---|---|
| Chart | `charts/vendor/nginx-ingress` 2.9.2 (controller 5.8.2) |
| Deployed by | helmfile, release `nginx-ingress`, namespace `ingress` |
| IngressClass | `nginx` (cluster default) |
| CRDs used | `VirtualServer`, `Policy` (k8s.nginx.org) |

## Components and routes

```mermaid
flowchart LR
  b["Browser"] --> t["minikube tunnel<br/>127.0.0.1:80"]
  subgraph ns["namespace ingress"]
    svc["Service nginx-ingress-controller<br/>LoadBalancer 80 / 443"]
    pod["Deployment nginx-ingress-controller<br/>1 replica"]
  end
  t --> svc --> pod

  pod -- "backstage.localhost" --> vsb["VirtualServer backstage<br/>ns backstage"]
  pod -- "argocd.localhost" --> ing["Ingress argocd-server<br/>ns argocd"]
  pod -- "grafana.localhost" --> vsg["VirtualServer grafana<br/>ns monitoring"]
  pod -- "prometheus.localhost" --> vsp["VirtualServer prometheus<br/>ns monitoring"]
  pod -- "alertmanager.localhost" --> vsa["VirtualServer alertmanager<br/>ns monitoring"]
```

## Route table

| Host | Object | Auth at NGINX | Backend Service:port |
|---|---|---|---|
| `backstage.localhost` `/` | VirtualServer `backstage` | Policy `backstage-basic-auth` | `backstage:7007` |
| `backstage.localhost` `/api/` | same VirtualServer | none (Backstage Bearer tokens) | `backstage:7007` |
| `argocd.localhost` | Ingress `argocd-server` (buffering off) | none (Argo CD login) | `argocd-server:80` |
| `grafana.localhost` | VirtualServer `grafana` | none (Grafana login) | `monitoring-grafana:80` |
| `prometheus.localhost` | VirtualServer `prometheus` | Policy `monitoring-basic-auth` | `monitoring-prometheus:9090` |
| `alertmanager.localhost` | VirtualServer `alertmanager` | Policy `monitoring-basic-auth` | `monitoring-alertmanager:9093` |

## Notes
- **VirtualServer vs Ingress:** VirtualServer allows a different Policy per path and passes websockets
  without extra annotations, so new apps should use it. A Policy must sit in the same namespace as its VirtualServer.
- A basic-auth Policy reads Secret key `htpasswd`, built by `scripts/basic-auth-apply.sh`.
- Without `make tunnel` the LoadBalancer has no address and every URL fails (connection refused).
