#!/usr/bin/env bash
# Makes random passwords for the app's database users and stores them as Kubernetes Secrets.
# The passwords are never printed or saved to a file. Existing Secrets are left alone.
set -euo pipefail

namespace=booking

for user in booking_app reminder_worker; do
  secret="booking-db-${user//_/-}"

  found=$(kubectl get secret "$secret" -n "$namespace" --ignore-not-found -o name)
  if [[ -n "$found" ]]; then
    echo "$secret already exists, left as it is"
    continue
  fi

  kubectl create secret generic "$secret" -n "$namespace" \
    --type=kubernetes.io/basic-auth \
    --from-literal=username="$user" \
    --from-file=password=<(openssl rand -hex 24 | tr -d '\n')
done
