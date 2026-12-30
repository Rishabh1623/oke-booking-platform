#!/usr/bin/env bash
# Makes a self-made HTTPS certificate for the load balancer, valid for one year.
# The private key goes straight into a Kubernetes Secret. An existing one is left alone.
set -euo pipefail
umask 077

name=booking.internal

if [[ -n $(kubectl get secret booking-api-tls -n booking --ignore-not-found -o name) ]]; then
  echo "booking-api-tls already exists, left as it is"
  exit 0
fi

folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=$name" \
  -addext "subjectAltName=DNS:$name" -keyout "$folder/tls.key" -out "$folder/tls.crt" 2> /dev/null
kubectl create secret tls booking-api-tls -n booking --cert="$folder/tls.crt" --key="$folder/tls.key"
