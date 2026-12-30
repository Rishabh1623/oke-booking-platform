#!/usr/bin/env bash
# Starts the API and the worker, or updates them to the image of the current commit.
# Fills in the image name and firewall group from Terraform, so they are not in the repo.
# Run scripts/create-tls-cert.sh once before the first deploy.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

IMAGE="$(terraform -chdir=terraform output -raw image_repository):$(git log -1 --format=%h -- app)"
LB_NSG_ID=$(terraform -chdir=terraform output -raw load_balancer_nsg_id)
export IMAGE LB_NSG_ID

for file in api worker load-balancer; do
  # shellcheck disable=SC2016
  envsubst '${IMAGE} ${LB_NSG_ID}' < "k8s/app/$file.yaml" | kubectl apply -f -
done
kubectl rollout status -n booking deploy/booking-api --timeout=180s
kubectl rollout status -n booking deploy/reminder-worker --timeout=180s

echo "Waiting for the public address. The first time takes a minute or two."
kubectl wait -n booking service/booking-api --timeout=300s \
  --for=jsonpath='{.status.loadBalancer.ingress[0].ip}'
kubectl get service -n booking booking-api
