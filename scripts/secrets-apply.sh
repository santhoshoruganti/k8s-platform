#!/usr/bin/env bash
# Turn secrets/<app>.env into the Kubernetes Secret "<app>-secrets" in <namespace>.
# Safe to run repeatedly (create --dry-run | apply). Runs as a helmfile presync hook.
#
#   usage: scripts/secrets-apply.sh <app> <namespace>
set -euo pipefail

app="${1:?usage: $0 <app> <namespace>}"
ns="${2:?usage: $0 <app> <namespace>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="$root/secrets/$app.env"
example="$root/apps/$app/secrets.example.env"

if [[ ! -f "$env_file" ]]; then
  echo "ERROR: $env_file not found. Create it with: make secrets-init APP=$app" >&2
  exit 1
fi

if grep -qE '=CHANGEME$' "$env_file"; then
  echo "ERROR: $env_file still contains CHANGEME placeholders." >&2
  exit 1
fi

# Fail early if a key from the template is missing from the real file.
if [[ -f "$example" ]]; then
  missing=$(comm -23 \
    <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$example" | cut -d= -f1 | sort) \
    <(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$env_file" | cut -d= -f1 | sort))
  if [[ -n "$missing" ]]; then
    echo "ERROR: $env_file is missing keys: $missing" >&2
    exit 1
  fi
fi

kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n "$ns" create secret generic "$app-secrets" \
  --from-env-file="$env_file" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - app.kubernetes.io/managed-by=secrets-apply -o yaml \
  | kubectl apply -f -
