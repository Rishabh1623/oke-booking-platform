#!/usr/bin/env bash
# Tests the schema in a temporary database, which is deleted at the end.
# It never touches the real booking database.
set -euo pipefail

database=booking_test
sessions=100
root=$(cd "$(dirname "$0")/.." && pwd)
primary=$(kubectl get cluster booking-db -n booking -o jsonpath='{.status.currentPrimary}')
in_pod=(kubectl exec -i -n booking "$primary" -c postgres --)
run_psql=("${in_pod[@]}" psql -X -q -v ON_ERROR_STOP=1)

# Fails here if the database already exists, so we never delete one we did not make.
"${run_psql[@]}" -c "create database $database owner booking_owner"
trap '"${run_psql[@]}" -c "drop database $database with (force)"' EXIT

"$root/scripts/apply-schema.sh" "$database"
"${run_psql[@]}" -d "$database" -f - < "$root/db/test.sql"

echo "Now $sessions sessions try to book the same slot at once."
"${run_psql[@]}" -d "$database" -f - <<'SQL'
insert into businesses (id, name, key_hash) values ('00000000-0000-0000-0000-00000000000a', 'Test clinic A', sha256('key'));
insert into staff (id, business_id, name)
  values ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a', 'Staff A1');
insert into customers (id, business_id, name, email)
  values ('00000000-0000-0000-0000-0000000000ac', '00000000-0000-0000-0000-00000000000a', 'Customer A', 'a@example.com');
SQL

# Signs in as the API's own user, over the network, with its real password.
# The short sleep holds the slot open, so all the other sessions pile up behind it.
password=$(kubectl get secret booking-db-booking-app -n booking -o jsonpath='{.data.password}' | base64 -d)
result=$({ echo "$password"; cat <<'SQL'
begin;
select set_config('app.business_id', '00000000-0000-0000-0000-00000000000a', true);
insert into bookings (business_id, staff_id, customer_id, starts_at, ends_at, code_hash) values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000ac', '2030-01-07 10:00Z', '2030-01-07 10:30Z', sha256('code'));
select pg_sleep(0.5);
commit;
SQL
} | "${in_pod[@]}" sh -c "read -r PGPASSWORD; export PGPASSWORD PGSSLMODE=require
     pgbench -n -h booking-db-rw -U booking_app -c $sessions -j 4 -t 1 -f - $database 2>&1 || true")

booked=$("${run_psql[@]}" -d "$database" -Atc "select count(*) from bookings")
refused=$(grep -c 'no_double_booking' <<<"$result" || true)
deadlocks=$(grep -c 'deadlock detected' <<<"$result" || true)
echo "Booked: $booked. Refused as taken: $refused. Refused by deadlock: $deadlocks."

if [[ $booked -ne 1 || $((booked + refused + deadlocks)) -ne $sessions ]]; then
  echo "FAIL  expected 1 booking and $((sessions - 1)) refusals"
  tail -n 15 <<<"$result"
  exit 1
fi
echo "PASS  exactly one of $sessions sessions got the slot"
