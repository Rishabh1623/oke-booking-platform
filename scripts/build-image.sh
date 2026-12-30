#!/usr/bin/env bash
# Builds the app's image and pushes it to Oracle's registry.
# Signs in as this VM, with a short-lived token that is deleted afterwards.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

# The tag is the last commit that changed app/, so we always know which code is running.
if [[ -n $(git status --porcelain -- app) ]]; then
  echo "Commit the changes in app/ first." >&2
  exit 1
fi
image="$(terraform -chdir=terraform output -raw image_repository):$(git log -1 --format=%h -- app)"
registry=${image%%/*}

podman build -q --target app -t "$image" -f app/Containerfile app > /dev/null

login=$(mktemp)
trap 'rm -f "$login"' EXIT
echo '{}' > "$login"
oci raw-request --auth instance_principal --http-method GET \
  --target-uri "https://$registry/20180419/docker/token" \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["data"]["token"], end="")' \
  | podman login --authfile "$login" -u BEARER_TOKEN --password-stdin "$registry" > /dev/null
podman push -q --authfile "$login" "$image"
echo "Pushed $image"
