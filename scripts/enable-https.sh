#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! sudo test -f certbot/conf/live/perabel-net-web/fullchain.pem ||! sudo test -f certbot/conf/live/perabel-net-web/privkey.pem; then
  echo "ERROR: perabel-net-web 인증서가 없습니다. 먼저 Certbot으로 발급하세요." >&2
  exit 1
fi
cp nginx/conf.d/perabel.conf nginx/conf.d/perabel.conf.bak
a=nginx/conf.d/perabel.conf
cp nginx/templates/https.conf "$a"
if ! docker compose exec -T nginx nginx -t; then
  mv nginx/conf.d/perabel.conf.bak "$a"
  echo "Nginx 설정 오류: HTTP 설정으로 되돌렸습니다." >&2
  exit 1
fi
rm nginx/conf.d/perabel.conf.bak
docker compose exec -T nginx nginx -s reload
echo "HTTPS 설정 전환 완료"
