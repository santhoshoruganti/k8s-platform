#!/usr/bin/env bash
# Start (or create) the local minikube cluster with enough room for the whole platform
# (Backstage + Postgres + Prometheus/Grafana + Argo CD + demo apps).
# Flags only take effect when the cluster is first created; an existing cluster keeps its size.
set -euo pipefail

CPUS="${CPUS:-6}"
MEMORY="${MEMORY:-8g}"

minikube start --driver=docker --cpus="$CPUS" --memory="$MEMORY"

# Lets `kubectl top` and HorizontalPodAutoscalers work.
minikube addons enable metrics-server

kubectl apply -f "$(dirname "$0")/namespaces.yaml"
