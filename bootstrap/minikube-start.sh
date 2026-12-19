#!/usr/bin/env bash
# Start (or create) the local minikube cluster with enough room for the whole platform
# (Backstage + Postgres + Prometheus/Grafana + Argo CD + demo apps).
# Needs about 5 GB of memory in use once everything runs; Docker Desktop must have more than MEMORY
# (Settings > Resources > Memory).
# Flags only take effect when the cluster is first created; an existing cluster keeps its size.
# To grow an existing cluster without recreating it (Docker driver):
#   docker update --cpus 6 --memory 6g --memory-swap 6g minikube
set -euo pipefail

CPUS="${CPUS:-6}"
MEMORY="${MEMORY:-6g}"

minikube start --driver=docker --cpus="$CPUS" --memory="$MEMORY"

# Warn when an existing cluster is smaller than requested (it then stalls under load).
want_mb=$(( ${MEMORY%g} * 1024 ))
have_mb=$(( $(docker inspect minikube --format '{{.HostConfig.Memory}}') / 1024 / 1024 ))
if (( have_mb > 0 && have_mb < want_mb )); then
  echo "WARNING: minikube has only ${have_mb} MB of memory (wanted ${want_mb} MB). Grow it with:" >&2
  echo "  docker update --cpus $CPUS --memory $MEMORY --memory-swap $MEMORY minikube" >&2
fi

# Lets `kubectl top` and HorizontalPodAutoscalers work.
minikube addons enable metrics-server

kubectl apply -f "$(dirname "$0")/namespaces.yaml"
