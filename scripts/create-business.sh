#!/usr/bin/env bash
# Creates a business and prints its secret key once.
# Usage: scripts/create-business.sh "Name" [--timezone America/New_York] [--slot-minutes 30]
set -euo pipefail

kubectl exec -n booking deploy/booking-api -- python -m booking.create_business "$@"
