#!/usr/bin/env bash
# Runs the numbered files in db/ that this database has not had yet, in order.
# Each file is all or nothing. Safe to run again.
# Usage: scripts/apply-schema.sh [database]   (default: booking)
set -euo pipefail

database=${1:-booking}
root=$(cd "$(dirname "$0")/.." && pwd)
primary=$(kubectl get cluster booking-db -n booking -o jsonpath='{.status.currentPrimary}')
run_psql=(kubectl exec -i -n booking "$primary" -c postgres -- psql -X -q -v ON_ERROR_STOP=1 -d "$database")

# Keeps the list of files that have run. The app users cannot see it.
# A database made before this list existed already has 001.
"${run_psql[@]}" --single-transaction -f - <<'SQL'
set role booking_owner;
set client_min_messages = warning;
create schema if not exists admin;
create table if not exists admin.schema_files (
  name        text primary key,
  applied_at  timestamptz not null default now()
);
insert into admin.schema_files (name)
  select '001_schema.sql' where to_regclass('public.bookings') is not null
  on conflict do nothing;
SQL

done_files=$("${run_psql[@]}" -Atc "select name from admin.schema_files")

for file in "$root"/db/[0-9]*.sql; do
  name=$(basename "$file")
  if grep -qxF "$name" <<<"$done_files"; then
    echo "$name already applied to $database"
    continue
  fi
  # Runs as booking_owner, so the tables do not belong to the admin user.
  {
    echo "set role booking_owner;"
    cat "$file"
    echo "insert into admin.schema_files (name) values ('$name');"
  } | "${run_psql[@]}" --single-transaction -f -
  echo "$name applied to $database"
done
