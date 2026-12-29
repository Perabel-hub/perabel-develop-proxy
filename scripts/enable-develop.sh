#!/usr/bin/env bash
# Install only the develop vhost into the already-running gateway. Do not replace production config.
set -euo pipefail
# This script arrives on stdin (bash -s), so docker must not read stdin or it swallows the remaining lines.
exec 9>"$HOME/.perabel-deploy.lock"
flock -w 900 9
container=$(docker ps --filter label=com.docker.compose.project=perabel-develop-proxy --filter label=com.docker.compose.service=nginx --format '{{.ID}}')
[[ "$container" =~ ^[a-f0-9]+$ ]] || { echo "Expected exactly one running Perabel gateway." >&2; exit 1; }
gateway=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$container")
[[ -d "$gateway/nginx/conf.d" && -f "$gateway/docker-compose.yaml" ]] || exit 1
cd "$gateway"
conf=nginx/conf.d/develop.conf
backup=$(mktemp)
if [[ -f "$conf" ]]; then cp "$conf" "$backup"; had_conf=1; else had_conf=0; fi
cleanup() { rm -f "$backup"; }
trap cleanup EXIT
apply() {
  if ! docker compose exec -T nginx nginx -t </dev/null; then
    if [[ "$had_conf" == 1 ]]; then cp "$backup" "$conf"; else rm -f "$conf"; fi
    return 1
  fi
  docker compose exec -T nginx nginx -s reload </dev/null
}
# Certbot uses the existing gateway webroot; no production certificate modifications.
if ! sudo test -f certbot/conf/live/perabel-develop/fullchain.pem; then
  cat > "$conf" <<'NGINX'
server {
    listen 80;
    server_name develop.perabel.net;
    location ^~ /.well-known/acme-challenge/ {
        root /var/www/certbot;
        try_files $uri =404;
    }
    location / { return 503; }
}
NGINX
  apply
  docker compose run --rm --no-deps certbot certonly --webroot -w /var/www/certbot --cert-name perabel-develop -d develop.perabel.net --non-interactive --agree-tos --keep-until-expiring </dev/null
fi
cat > "$conf" <<'NGINX'
server {
    listen 80;
    server_name develop.perabel.net;
    location ^~ /.well-known/acme-challenge/ {
        root /var/www/certbot;
        try_files $uri =404;
    }
    location / { return 301 https://develop.perabel.net$request_uri; }
}
server {
    listen 443 ssl;
    server_name develop.perabel.net;
    ssl_certificate /etc/letsencrypt/live/perabel-develop/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/perabel-develop/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    location /socket.io/ {
        proxy_pass http://127.0.0.1:3101;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_read_timeout 3600s;
        proxy_buffering off;
    }
    location /profiles/ {
        proxy_pass http://127.0.0.1:3101;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
    location / {
        proxy_pass http://127.0.0.1:3100;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
NGINX
apply
