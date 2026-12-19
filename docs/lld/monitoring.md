# LLD: monitoring (kube-prometheus-stack)

Back to [ARCHITECTURE.md](../../ARCHITECTURE.md) · Values: [apps/monitoring/](../../apps/monitoring/) · Argo CD app: [argocd-apps/dev/monitoring.yaml](../../argocd-apps/dev/monitoring.yaml)

| | |
|---|---|
| Chart | `charts/vendor/kube-prometheus-stack` 96.9.0 (sub-charts: grafana, kube-state-metrics, prometheus-node-exporter) |
| Deployed by | Argo CD, Application `monitoring`, namespace `monitoring` (ServerSideApply) |
| URLs / login | Grafana http://grafana.localhost (Grafana login `admin`/`admin`); Prometheus and Alertmanager (NGINX prompt `admin`/`admin`) |

## Components

```mermaid
flowchart LR
  nic["NGINX controller"]
  subgraph ns["namespace monitoring"]
    vsg["VirtualServer grafana"] --> gsvc["Service monitoring-grafana :80"] --> graf["Deployment monitoring-grafana<br/>+ dashboard/datasource sidecars"]
    vsp["VirtualServer prometheus<br/>Policy monitoring-basic-auth"] --> psvc["Service monitoring-prometheus :9090"] --> prom["StatefulSet prometheus-monitoring-prometheus<br/>7d / 4 GB retention"]
    vsa["VirtualServer alertmanager<br/>Policy monitoring-basic-auth"] --> asvc["Service monitoring-alertmanager :9093"] --> am["StatefulSet alertmanager-monitoring-alertmanager"]
    prom --> pvc[("PVC 5 Gi")]
    op["Deployment monitoring-operator<br/>(Prometheus Operator)"] -- "renders config from<br/>ServiceMonitor / PodMonitor / PrometheusRule" --> prom & am
    ksm["Deployment monitoring-kube-state-metrics"]
    ne["DaemonSet monitoring-prometheus-node-exporter"]
    prom -- "scrape" --> ksm & ne
    prom -- "alerts" --> am
    graf -- "queries" --> psvc
    s1[("Secret monitoring-secrets<br/>GRAFANA_ADMIN_USER / PASSWORD")] -.-> graf
    s2[("Secret monitoring-basic-auth<br/>htpasswd")] -.-> vsp & vsa
  end
  nic --> vsg & vsp & vsa
  prom -- "scrape" --> k8s["kubelet, cAdvisor, API server, CoreDNS"]
```

## What is scraped

| Target | Status on minikube |
|---|---|
| kubelet, cAdvisor, API server, CoreDNS, node-exporter, kube-state-metrics, operator, Prometheus, Alertmanager, Grafana | scraped (13 targets up) |
| etcd, kube-scheduler, kube-controller-manager, kube-proxy | **off**: minikube binds them to 127.0.0.1; their alert rules are off too |
| Any app's `ServiceMonitor` / `PodMonitor` / `PrometheusRule`, any namespace | picked up automatically (`*SelectorNilUsesHelmValues: false`) |

## Notes
- Operator admission webhook and operator TLS are off (they need cert-patching jobs that clash with Argo CD).
- Grafana has no persistence: dashboards and data sources come from the chart on every start, and the
  admin password is re-read from the Secret on restart.
- `Watchdog` always fires on purpose: it proves the alerting pipeline works.
- Memory: the stack adds about 1.5 GB; minikube needs 6 GB for the whole platform.
