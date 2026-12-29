#!/usr/bin/env bash
# Update caddy-switch: pull the repo, rebuild the image, restart only this service.
# Lives in <stack>/caddy-switch/ next to repo/; the compose file is one level up.
set -euo pipefail

cd "$(dirname "$0")"
svc=caddy-switch

echo "==> Pulling repo"
before="$(git -C repo rev-parse HEAD)"
git -C repo pull --ff-only
after="$(git -C repo rev-parse HEAD)"

if [ "$before" = "$after" ] && [ "${1:-}" != "--force" ]; then
  echo "Already up to date ($(git -C repo rev-parse --short HEAD)). Use --force to rebuild anyway."
  exit 0
fi

echo "==> Rebuilding and restarting ($(git -C repo rev-parse --short "$before") -> $(git -C repo rev-parse --short "$after"))"
docker compose -f ../docker-compose.yaml up -d --build --no-deps "$svc"

echo "==> Status"
docker compose -f ../docker-compose.yaml ps "$svc"

echo "==> Removing old (dangling) images"
docker image prune -f
