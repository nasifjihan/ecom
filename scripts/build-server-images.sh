#!/usr/bin/env bash
# Builds the four production images ON THE SERVER, from this checkout, so no image registry is
# used at all: nothing is pushed, nothing is stored in GitHub's registry, nothing is charged.
# Run it on the server after `git pull`, then start with `docker compose -f docker-compose.prod.yml up -d`.
#
#   bash scripts/build-server-images.sh           # tag from IMAGE_TAG in .env
#   bash scripts/build-server-images.sh live2     # a tag you choose
#
# The web apps bake their public addresses in at build time, so .env must already have the real
# domains (DEPLOYMENT.md step 5). The images are tagged exactly as docker-compose.prod.yml expects
# (ghcr.io/$GHCR_OWNER/ecom-*:$IMAGE_TAG), so the compose file needs no changes. Building four
# Next.js images on a two-core server is slow: expect a long wait, all four in one go.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || {
  echo "No .env here. Copy .env.production.example to .env and fill it in first (DEPLOYMENT.md step 5)." >&2
  exit 1
}

# One value from .env, read without sourcing it (its secret lines must never run as shell code).
# Drops a trailing "# comment" and surrounding quotes, the way docker compose reads the file.
env_value() { sed -n "s/^$1=//p" .env | tail -n 1 | sed -e 's/[[:space:]]\+#.*$//' -e 's/[[:space:]]*$//' -e 's/^"//' -e 's/"$//'; }
die() { echo "Missing $1 in .env — fill it in first (DEPLOYMENT.md step 5)." >&2; exit 1; }

owner="$(env_value GHCR_OWNER)"; [ -n "$owner" ] || owner=local
tag="${1:-$(env_value IMAGE_TAG)}"; [ -n "$tag" ] || tag=latest
shop="$(env_value SHOP_DOMAIN)"; [ -n "$shop" ] || die SHOP_DOMAIN
api="$(env_value API_DOMAIN)"; [ -n "$api" ] || die API_DOMAIN
admin="$(env_value ADMIN_DOMAIN)"; [ -n "$admin" ] || die ADMIN_DOMAIN

web_args=(
  --build-arg NEXT_PUBLIC_API_BASE_URL="https://$api/api"
  --build-arg NEXT_PUBLIC_SITE_URL="https://$shop"
  --build-arg NEXT_PUBLIC_STOREFRONT_URL="https://$shop"
  --build-arg NEXT_PUBLIC_STORE_ADMIN_URL="https://$admin/login"
)

echo "==> Building owner=$owner tag=$tag for $shop / admin.$shop / $api"
echo "==> API"
docker build -f apps/api/Dockerfile -t "ghcr.io/$owner/ecom-api:$tag" .

# storefront-fashion ships as ecom-storefront; the other two keep their folder names.
for app in storefront-fashion store-admin super-admin; do
  case "$app" in
    storefront-fashion) name=ecom-storefront ;;
    *) name="ecom-$app" ;;
  esac
  echo "==> $app -> ghcr.io/$owner/$name:$tag"
  docker build -f docker/web.Dockerfile --build-arg APP="$app" "${web_args[@]}" -t "ghcr.io/$owner/$name:$tag" .
done

echo "Done. Start or restart: docker compose -f docker-compose.prod.yml up -d"
