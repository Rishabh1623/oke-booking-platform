#!/usr/bin/env bash
# Restores a backup into a new database. It refuses to touch one that already exists.
# Usage: scripts/restore-db.sh <backup file> <new database>
set -euo pipefail

if [[ $# -ne 2 || ! -f $1 ]]; then
  echo "Usage: scripts/restore-db.sh <backup file> <new database>" >&2
  exit 1
fi

file=$1
database=$2
primary=$(kubectl get cluster booking-db -n booking -o jsonpath='{.status.currentPrimary}')
in_pod=(kubectl exec -i -n booking "$primary" -c postgres --)

# Fails here if the database already exists.
"${in_pod[@]}" createdb -O booking_owner "$database"
"${in_pod[@]}" pg_restore --exit-on-error --single-transaction -d "$database" < "$file"
echo "Restored into $database."
