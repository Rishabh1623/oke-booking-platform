#!/usr/bin/env bash
# Tests the app against a throwaway PostgreSQL on this machine. Never touches the cluster.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
pod=booking-test-$$
postgres=docker.io/library/postgres:18.7@sha256:6ffe8a1f493d046f17c6ba72238347d9b9c63bf90d1dd385ecee394942eaf8bc
password=$(openssl rand -hex 16)

podman build -q --target test -t localhost/booking-test -f "$root/app/Containerfile" "$root/app" > /dev/null

podman pod create --name "$pod" > /dev/null
trap 'podman pod rm -f "$pod" > /dev/null' EXIT

# Saving to disk is off, because this database is deleted after the tests.
POSTGRES_PASSWORD=$password podman run -d -q --pod "$pod" --name "$pod-db" -e POSTGRES_PASSWORD \
  -e POSTGRES_DB=booking "$postgres" -c fsync=off > /dev/null
for _ in $(seq 60); do
  podman exec "$pod-db" pg_isready -q -h 127.0.0.1 -d booking && break
  sleep 0.5
done

# The same users and rights as in the cluster.
{
  echo "create role booking_owner; grant create on schema public to booking_owner;"
  echo "alter database booking owner to booking_owner;"
  echo "create role booking_app login password '$password';"
  echo "create role reminder_worker login password '$password';"
  echo "set role booking_owner;"
  cat "$root"/db/[0-9]*.sql
} | podman exec -i "$pod-db" psql -X -q -v ON_ERROR_STOP=1 -U postgres -d booking

export PGPASSWORD=$password WORKER_PASSWORD=$password
export ADMIN_DSN="host=127.0.0.1 dbname=booking user=postgres password=$password"
podman run --rm --pod "$pod" -e PGHOST=127.0.0.1 -e PGDATABASE=booking -e PGUSER=booking_app \
  -e PGPASSWORD -e WORKER_PASSWORD -e ADMIN_DSN localhost/booking-test "$@"
