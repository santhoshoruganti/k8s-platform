#!/usr/bin/env bash
# Create secrets/<app>.env from apps/<app>/secrets.example.env,
# replacing each CHANGEME with a random 32-character value. Never overwrites an existing file.
#
#   usage: scripts/secrets-init.sh <app>
set -euo pipefail

app="${1:?usage: $0 <app>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
example="$root/apps/$app/secrets.example.env"
target="$root/secrets/$app.env"

[[ -f "$example" ]] || { echo "ERROR: no template at $example" >&2; exit 1; }
if [[ -f "$target" ]]; then
  echo "$target already exists; leaving it untouched."
  exit 0
fi

umask 077
while IFS= read -r line; do
  if [[ "$line" == *=CHANGEME ]]; then
    echo "${line%=CHANGEME}=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 32)"
  else
    echo "$line"
  fi
done < "$example" > "$target"

echo "Created $target (permissions 600). Edit any values you want to set yourself."
