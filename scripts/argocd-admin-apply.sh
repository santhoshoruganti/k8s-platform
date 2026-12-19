#!/usr/bin/env bash
# Store ARGOCD_ADMIN_PASSWORD from secrets/argocd.env, bcrypt-hashed, in the Secret "argocd-secret".
# Re-hashes only when the password changed (tracked by a SHA-256 annotation), because every new hash
# updates admin.passwordMtime, which logs out all open Argo CD sessions. Runs as a helmfile presync hook.
#
#   usage: scripts/argocd-admin-apply.sh <namespace>
set -euo pipefail

ns="${1:?usage: $0 <namespace>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="$root/secrets/argocd.env"

[[ -f "$env_file" ]] || { echo "ERROR: $env_file not found. Create it with: make secrets-init APP=argocd" >&2; exit 1; }
pass="$(grep -E '^ARGOCD_ADMIN_PASSWORD=' "$env_file" | tail -1 | cut -d= -f2-)"
[[ -n "$pass" ]] || { echo "ERROR: ARGOCD_ADMIN_PASSWORD is empty in $env_file" >&2; exit 1; }
command -v htpasswd >/dev/null || { echo "ERROR: htpasswd not found (macOS has it; on Linux install apache2-utils)" >&2; exit 1; }

annotation="platform.k8s/admin-password-sha256"
want="$(printf '%s' "$pass" | shasum -a 256 | cut -d' ' -f1)"
have="$(kubectl -n "$ns" get secret argocd-secret -o "jsonpath={.metadata.annotations.platform\.k8s/admin-password-sha256}" 2>/dev/null || true)"
if [[ "$want" == "$have" ]]; then
  echo "argocd-secret: admin password unchanged"
  exit 0
fi

# Argo CD expects bcrypt with the $2a$ prefix; htpasswd writes $2y$ (same algorithm).
hash="$(htpasswd -nbBC 10 "" "$pass" | tr -d ':\n' | sed 's/^\$2y/$2a/')"
mtime="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
# kubectl apply leaves keys it did not set (such as server.secretkey added by argocd-server) in place.
kubectl -n "$ns" create secret generic argocd-secret \
  --from-literal=admin.password="$hash" \
  --from-literal=admin.passwordMtime="$mtime" \
  --dry-run=client -o yaml \
  | kubectl annotate --local -f - "$annotation=$want" -o yaml \
  | kubectl label --local -f - app.kubernetes.io/part-of=argocd app.kubernetes.io/managed-by=argocd-admin-apply -o yaml \
  | kubectl apply -f -
