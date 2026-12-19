# ingress

| | |
|---|---|
| Chart | `charts/vendor/nginx-ingress` 2.9.2 (F5 NGINX Ingress Controller 5.8.2) |
| Namespace / release | `ingress` / `nginx-ingress` |
| IngressClass | `nginx` (cluster default) |

Routes `*.localhost` hostnames to services. On minikube with the Docker driver,
run `make tunnel` (it asks for your sudo password for port 80) so the LoadBalancer service gets 127.0.0.1.

Why not `kubernetes/ingress-nginx`? That community project was retired in March 2026.

```bash
make up APP=ingress
kubectl -n ingress get svc        # EXTERNAL-IP shows 127.0.0.1 while the tunnel runs
```
