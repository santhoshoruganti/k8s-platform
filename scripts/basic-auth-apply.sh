#!/usr/bin/env bash
# Build the Secret "<app>-basic-auth" (key: htpasswd) from BASIC_AUTH_USER / BASIC_AUTH_PASSWORD
# in secrets/<app>.env. The NGINX basicAuth Policy reads it to put a login prompt in front of the app.
# Safe to run repeatedly. Runs as a helmfile presync hook.
#
#   usage: scripts/basic-auth-apply.sh <app> <namespace>
set -euo pipefail

app="${1:?usage: $0 <app> <namespace>}"
ns="${2:?usage: $0 <app> <namespace>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="$root/secrets/$app.env"

[[ -f "$env_file" ]] || { echo "ERROR: $env_file not found. Create it with: make secrets-init APP=$app" >&2; exit 1; }

# Read a key without sourcing the file, so values with spaces or $ are taken literally.
get() { grep -E "^$1=" "$env_file" | tail -1 | cut -d= -f2-; }
user="$(get BASIC_AUTH_USER)"
pass="$(get BASIC_AUTH_PASSWORD)"
if [[ -z "$user" || -z "$pass" ]]; then
  echo "ERROR: $env_file needs BASIC_AUTH_USER and BASIC_AUTH_PASSWORD (see apps/$app/secrets.example.env)." >&2
  exit 1
fi

# apr1 (Apache MD5) is understood by NGINX and available in both OpenSSL and macOS LibreSSL.
hash="$(openssl passwd -apr1 "$pass")"

kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n "$ns" create secret generic "$app-basic-auth" \
  --from-literal=htpasswd="$user:$hash" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - app.kubernetes.io/managed-by=basic-auth-apply -o yaml \
  | kubectl apply -f -
