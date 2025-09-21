#!/bin/bash
set -euo pipefail

DB_HOST="pg_fairmlq-test-db"
DB_NAME="postgres"
SU="postgres"
IMG="pg_fairmlq/test"
EXEC="docker exec $DB_HOST"

echo "building test image"
docker build . --force-rm -t pg_fairmlq/test

echo "running test container"
docker run -d --name "$DB_HOST" \
  -e POSTGRES_HOST_AUTH_METHOD=trust \
  -e POSTGRES_DB="$DB_NAME" \
  "$IMG"

echo "waiting for database to accept connections"
sleep 1
until $EXEC pg_isready -U "$SU" -d "$DB_NAME" >/dev/null 2>&1; do
  echo "no response yet"
  sleep 1
done

echo "running tests"
$EXEC bash -lc '
  set -euo pipefail
  shopt -s nullglob

  SU="'"$SU"'"
  tests=(/pg_fairmlq/tests/*.sql)

  if [ ${#tests[@]} -eq 0 ]; then
    echo "No test files found at /pg_fairmlq/test/*.sql"
    exit 1
  fi

  echo "Discovered ${#tests[@]} test file(s):"
  for t in "${tests[@]}"; do
    echo "  - $t"
  done
  echo

  # run each file separately so failures are localized
  for t in "${tests[@]}"; do
    echo "==== RUNNING: $t ===="
    pg_prove -v -U "$SU" "$t" || exit $?
    echo "==== PASSED : $t ===="
    echo
  done
'

echo "destroying test container and image"
docker rm --force "$DB_HOST"
docker rmi pg_fairmlq/test