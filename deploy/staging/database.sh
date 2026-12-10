#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $# != 2 || ( "$1" != backup && "$1" != verify ) ]]; then
  printf 'Usage: %s {backup|verify} /absolute/path/to/archive.dump\n' "$0" >&2
  exit 2
fi

: "${COMPOSE_ENV_FILE:?Set COMPOSE_ENV_FILE to the existing staging environment file}"
: "${COMPOSE_PROJECT_NAME:?Set COMPOSE_PROJECT_NAME to the existing staging project name}"

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
compose=(docker compose --project-name "$COMPOSE_PROJECT_NAME" --env-file "$COMPOSE_ENV_FILE" -f "$script_dir/compose.yaml")

postgres() {
  "${compose[@]}" exec -T postgres "$@"
}

archive="$2"
if [[ "$1" == backup ]]; then
  scratch="$(mktemp -- "${archive}.partial.XXXXXX")"
  trap 'rm -f -- "$scratch"' EXIT
  postgres pg_dump --username=mastercheck --dbname=mastercheck --format=custom --no-owner --no-privileges > "$scratch"
  postgres pg_restore --list < "$scratch" > /dev/null
  ln -- "$scratch" "$archive"
  printf 'Backup saved at %s\n' "$archive"
else
  test -s "$archive"
  scratch_db="mastercheck_verify_$(openssl rand -hex 12)"
  postgres createdb --username=mastercheck "$scratch_db"
  trap 'postgres dropdb --username=mastercheck "$scratch_db"' EXIT
  postgres pg_restore --username=mastercheck --dbname="$scratch_db" --exit-on-error --single-transaction --no-owner --no-privileges < "$archive"
  postgres psql -X --username=mastercheck --dbname="$scratch_db" --set=ON_ERROR_STOP=1 --command="
    SELECT count(*) AS applied_migrations FROM mastercheck_migrations;
    SELECT count(*) AS jobs FROM jobs;
    SELECT count(*) AS inspections FROM inspections;
    SELECT count(*) AS payouts FROM payouts;
    SELECT count(*) AS refunds FROM refunds;
  "
  printf 'Archive restored successfully in a temporary database\n'
fi
