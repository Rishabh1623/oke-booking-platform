#!/usr/bin/env bash
# Starts the API and the worker, or updates them to the image of the current commit.
# Fills in the image name from Terraform and git, so it is not in the repo.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

IMAGE="$(terraform -chdir=terraform output -raw image_repository):$(git log -1 --format=%h -- app)"
export IMAGE

for file in api worker; do
  # shellcheck disable=SC2016
  envsubst '${IMAGE}' < "k8s/app/$file.yaml" | kubectl apply -f -
done
kubectl rollout status -n booking deploy/booking-api --timeout=180s
kubectl rollout status -n booking deploy/reminder-worker --timeout=180s
