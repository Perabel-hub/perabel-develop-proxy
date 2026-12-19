#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
target=nginx/conf.d/profile-cdn.conf
case "${1:-}" in
  http) template=nginx/templates/profile-cdn-http.conf ;;
  https)
    sudo test -f certbot/conf/live/perabel-net-profile-cdn/fullchain.pem
    sudo test -f certbot/conf/live/perabel-net-profile-cdn/privkey.pem
    template=nginx/templates/profile-cdn-https.conf ;;
  *) echo "Usage: bash scripts/enable-profile-cdn.sh http|https" >&2; exit 1 ;;
esac
backup="$target.previous"
if test -f "$target"; then cp "$target" "$backup"; fi
cp "$template" "$target"
if ! docker compose exec -T nginx nginx -t; then
  if test -f "$backup"; then mv "$backup" "$target"; else rm -f "$target"; fi
  exit 1
fi
rm -f "$backup"
docker compose exec -T nginx nginx -s reload
