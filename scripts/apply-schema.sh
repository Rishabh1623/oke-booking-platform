#!/usr/bin/env bash
# Creates the tables from db/schema.sql, all or nothing. Refuses to run twice.
# Usage: scripts/apply-schema.sh [database]   (default: booking)
set -euo pipefail

database=${1:-booking}
root=$(cd "$(dirname "$0")/.." && pwd)
primary=$(kubectl get cluster booking-db -n booking -o jsonpath='{.status.currentPrimary}')
run_psql=(kubectl exec -i -n booking "$primary" -c postgres -- psql -X -q -v ON_ERROR_STOP=1 -d "$database")

if [[ $("${run_psql[@]}" -Atc "select to_regclass('public.bookings') is not null") == t ]]; then
  echo "The tables already exist in $database. Nothing was changed."
  exit 0
fi

# Runs as booking_owner, so the tables do not belong to the admin user.
{ echo "set role booking_owner;"; cat "$root/db/schema.sql"; } | "${run_psql[@]}" --single-transaction -f -
echo "Tables created in $database."
