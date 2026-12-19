#!/usr/bin/env bash
# Download upstream charts, unchanged and with their sub-charts, into charts/vendor/<name>/,
# at the version listed in charts/vendor/sources.txt. Replaces the whole folder each time.
#
#   usage: scripts/vendor-chart.sh [name]     # no name: every chart in sources.txt
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$root/charts/vendor"
sources="$vendor/sources.txt"
only="${1:-}"

found=0
while read -r name repo version; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  [[ -n "$only" && "$name" != "$only" ]] && continue
  found=1

  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  echo "==> $name $version from $repo"
  helm pull "$name" --repo "$repo" --version "$version" --untar --untardir "$tmp"

  rm -rf "${vendor:?}/$name"
  mv "$tmp/$name" "$vendor/$name"
  rm -rf "$tmp"
  trap - EXIT
done < "$sources"

if [[ "$found" == 0 ]]; then
  echo "ERROR: no chart named '$only' in $sources" >&2
  exit 1
fi
