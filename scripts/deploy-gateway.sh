#!/usr/bin/env bash
# Runs on the GCP VM. Applies a tested gateway release to the running production gateway.
# Never touches certificates, develop.conf, profile-cdn.conf or the maintenance flag.
set -euo pipefail
release="${1:?Expected the unpacked release directory}"
exec 9>"$HOME/.perabel-deploy.lock"
flock -w 900 9

container=$(docker ps --filter label=com.docker.compose.project=perabel-develop-proxy --filter label=com.docker.compose.service=nginx --format '{{.ID}}')
[[ "$container" =~ ^[a-f0-9]+$ ]] || { echo "Expected exactly one running Perabel gateway." >&2; exit 1; }
gateway=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$container")
[[ -d "$gateway/nginx/conf.d" && -f "$gateway/docker-compose.yaml" ]] || { echo "Gateway directory not found: $gateway" >&2; exit 1; }

files=()
while IFS= read -r file; do files+=("$file"); done < <(
  cd "$release"
  find docker-compose.yaml nginx/conf.d/perabel.conf nginx/templates nginx/maintenance scripts -type f ! -name .DS_Store
)

mkdir -p "$HOME/.perabel-gateway-backup"
backup=$(mktemp -d "$HOME/.perabel-gateway-backup/$(date +%Y%m%d-%H%M%S)-XXXXXX")
for file in "${files[@]}"; do
  if [[ -f "$gateway/$file" ]]; then
    mkdir -p "$backup/$(dirname "$file")"
    cp -p "$gateway/$file" "$backup/$file"
  fi
done
echo "Previous gateway files are saved in $backup."

cd "$gateway"
restore() {
  local file
  for file in "${files[@]}"; do
    if [[ -f "$backup/$file" ]]; then cp -p "$backup/$file" "$file"; else rm -f "$file"; fi
  done
}
rollback() {
  trap - ERR
  echo "Gateway deployment failed; restoring the previous files." >&2
  restore
  # Only recreates the container when the failed release had already changed it.
  docker compose up -d --no-deps nginx || true
  docker compose exec -T nginx nginx -s reload || true
  exit 1
}
trap rollback ERR
for file in "${files[@]}"; do
  mkdir -p "$(dirname "$file")"
  cp "$release/$file" "$file"
done
docker compose config --quiet
# Check the new files in a throwaway container first; the running gateway is still on the old config.
docker compose run --rm --no-deps -T nginx nginx -t
docker compose up -d --no-deps nginx
docker compose exec -T nginx nginx -t
docker compose exec -T nginx nginx -s reload
trap - ERR
docker compose ps nginx
