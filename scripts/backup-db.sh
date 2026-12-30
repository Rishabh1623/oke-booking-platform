#!/usr/bin/env bash
# Saves a copy of the database to ~/booking-backups on this machine, outside the repo.
# Usage: scripts/backup-db.sh [database]   (default: booking)
set -euo pipefail
umask 077

database=${1:-booking}
folder="$HOME/booking-backups"
file="$folder/$database-$(date -u +%Y%m%dT%H%M%SZ).dump"
primary=$(kubectl get cluster booking-db -n booking -o jsonpath='{.status.currentPrimary}')

mkdir -p "$folder"
trap 'rm -f "$file.partial"' EXIT

# Gets its final name only when complete, so a broken backup never looks like a good one.
kubectl exec -n booking "$primary" -c postgres -- pg_dump -Fc -d "$database" > "$file.partial"
mv "$file.partial" "$file"
echo "$file"
