#!/usr/bin/env bash
# Prints the settings to paste into the Secrets box on Streamlit Community Cloud.
# They hold no private key and no business key.
# Usage: scripts/show-demo-settings.sh <business id>
set -euo pipefail

address=$(kubectl get service booking-api -n booking -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
certificate=$(kubectl get secret booking-api-tls -n booking -o jsonpath='{.data.tls\.crt}' | base64 -d)

cat <<SETTINGS
API_ADDRESS = "$address"
BUSINESS_ID = "${1:?Give the business ID}"
API_CERTIFICATE = """
$certificate
"""
SETTINGS
