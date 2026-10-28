#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# 갱신 여부와 관계없이 안전하게 reload (하루 2회)
docker compose run --rm --no-deps certbot renew --quiet
docker compose exec -T nginx nginx -s reload
