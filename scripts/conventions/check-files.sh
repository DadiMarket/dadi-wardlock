#!/usr/bin/env bash
# Rejects files that may hold credentials or player data. Reads one path per line.
set -euo pipefail

status=0
while IFS= read -r file; do
  case "$file" in
    .env | */.env | backups/* | */backups/* | *.sql.gz)
      echo "files: $file may contain credentials or player data; do not commit it" >&2
      status=1
      ;;
  esac
done
exit "$status"
