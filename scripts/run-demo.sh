#!/usr/bin/env bash
# Runs the Streamlit demo on this machine, at http://localhost:8501. Stop it with Ctrl+C.
# Only this machine can open it. VS Code can forward the port to your computer.
# Usage: scripts/run-demo.sh [business id]
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
address=$(kubectl get service booking-api -n booking -o jsonpath='{.status.loadBalancer.ingress[0].ip}')

# Only the public certificate, so the demo can check that it talks to our API.
certificate=$(kubectl get secret booking-api-tls -n booking -o jsonpath='{.data.tls\.crt}' | base64 -d)

podman build -q -t localhost/booking-demo -f "$root/demo/Containerfile" "$root/demo" > /dev/null
echo "Open http://localhost:8501"
podman run --rm --init --name booking-demo -p 127.0.0.1:8501:8501 \
  -e API_ADDRESS="$address" -e API_CERTIFICATE="$certificate" -e BUSINESS_ID="${1:-}" \
  localhost/booking-demo
