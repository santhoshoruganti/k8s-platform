# monitoring

| | |
|---|---|
| Chart | `charts/vendor/kube-prometheus-stack` 96.9.0 (Prometheus Operator v0.96.0, Grafana 13.4) |
| Namespace / release | `monitoring` / `monitoring` |
| Deployed by | Argo CD, Application `monitoring` (`argocd-apps/dev/monitoring.yaml`), auto-sync from `main` |
| Depends on | `ingress` (NGINX VirtualServer/Policy CRDs and the browser URLs) |
| Secrets | `monitoring-secrets` (Grafana admin) and `monitoring-basic-auth` (Prometheus/Alertmanager prompt), from `secrets/monitoring.env` |

| UI | URL (dev, `make tunnel` running) | Login |
|---|---|---|
| Grafana | http://grafana.localhost | Grafana login page: `admin` / `admin` |
| Prometheus | http://prometheus.localhost | browser prompt: `admin` / `admin` |
| Alertmanager | http://alertmanager.localhost | browser prompt: `admin` / `admin` |

Prometheus and Alertmanager have no login of their own, so NGINX puts a basic-auth prompt in front of them.

## What you get
- Prometheus scraping the cluster (kubelet, cAdvisor, API server, CoreDNS, node-exporter, kube-state-metrics), 7 days / 4 GB retention on a 5 Gi volume.
- Grafana with the Prometheus and Alertmanager data sources and ~25 Kubernetes dashboards (Dashboards > Browse).
- The standard Kubernetes alert rules. `Watchdog` always fires on purpose: it proves alerting works.
- Prometheus picks up `ServiceMonitor`/`PodMonitor`/`PrometheusRule` objects from any namespace,
  so other apps can add their own metrics without touching this app.

## Files
- `values.yaml`: base config (names, retention, storage, resources, Grafana admin from the Secret, operator webhook off).
- `values-dev.yaml`: minikube overrides (control-plane targets that minikube can't expose are off, URLs,
  VirtualServers and the basic-auth Policy). Plain YAML, because Argo CD can't run helmfile templating.
- `secrets.example.env`: the keys `secrets/monitoring.env` must contain.

## Run
```bash
make secrets-init APP=monitoring    # first time only
make secrets-apply APP=monitoring   # Secrets are not in git; Argo CD expects them to exist
# then edit apps/monitoring/*, commit and push: Argo CD syncs within ~3 minutes
```

## Change a password
Edit `secrets/monitoring.env`, run `make secrets-apply APP=monitoring`, then restart Grafana so it
re-reads its admin password: `kubectl -n monitoring rollout restart deploy/monitoring-grafana`.
The Prometheus/Alertmanager prompt changes without a restart.

## Debug
```bash
kubectl -n monitoring get pods
kubectl -n monitoring port-forward svc/monitoring-prometheus 9090:9090   # bypasses ingress and login
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```
Prometheus > Status > Targets shows anything it can't scrape.
