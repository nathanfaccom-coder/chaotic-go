#!/usr/bin/env bash
# Exercise the Supabase CLI dump filters against a disposable PostgreSQL fixture.
set -euo pipefail
if [[ $# != 3 || "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK EMPTY_NATIVE_DATABASE SUPABASE_CLI" >&2
  exit 2
fi
container=$1
baseline=$2
cli=$(realpath -- "$3")
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
source_db="duardin_cli_source_$$"
restored="duardin_cli_restore_$$"
probe_role="duardin_cli_probe_$$"
umask 077
temp=$(mktemp -d)
databases=()
role_prepared=false

pg(){
  local database=$1
  shift
  docker exec -i "$container" psql -XqAt -U postgres -d "$database" -v ON_ERROR_STOP=1 "$@"
}

cleanup(){
  local status=$?
  if [[ "$role_prepared" == true ]]; then
    pg postgres -c "drop role if exists $probe_role" || status=1
  fi
  for database in "${databases[@]}"; do
    docker exec "$container" dropdb -U postgres "$database" || status=1
  done
  rm -f -- "$temp/roles.sql" "$temp/schema.sql" "$temp/data.sql" "$temp/restore-error.log"
  rmdir -- "$temp"
  exit "$status"
}
trap cleanup EXIT

export_part(){
  local part=$1
  shift
  # The CLI supplies its filters. Run that generated script using PostgreSQL's tools inside
  # the isolated container, where the explicit loopback URL can only address this fixture.
  SUPABASE_TELEMETRY_DISABLED=1 "$cli" --workdir "$temp" db dump --dry-run \
    --remote="postgresql://postgres@127.0.0.1:5432/$source_db" "$@" \
    | docker exec -i "$container" bash -s >"$temp/$part.sql"
}

restore(){
  {
    cat "$temp/roles.sql" "$temp/schema.sql" "$temp/data.sql" &&
      printf '\n%s\n' "${1:-}"
  } | pg "$restored" --single-transaction -f -
}

assert_restore_rolled_back(){
  test "$(pg postgres -c "select to_regrole('$probe_role') is null")" = t
  test "$(pg "$restored" -c "select to_regclass('public.chaotic_game_nodes') is null")" = t
}

test "$(pg "$baseline" -c "select not exists(select 1 from auth.users)
 and not exists(select 1 from public.chaotic_lobbies)
 and to_regclass('chaotic_internal.duardin_capture_receipts') is null")" = t
docker exec "$container" createdb -U postgres -T "$baseline" "$source_db"
databases+=("$source_db")
docker exec "$container" createdb -U postgres -T template0 "$restored"
databases+=("$restored")
pg "$source_db" -f - <<'SQL'
insert into auth.users(id) values ('d0510000-0000-4000-8000-000000000001');
insert into public.chaotic_game_nodes(user_id,node_path,data)
 values ('d0510000-0000-4000-8000-000000000001','album','[{"id":10,"nome":"Johnes"}]');
SQL

pg postgres -c "create role $probe_role"
role_prepared=true
export_part roles --role-only
export_part schema
export_part data --data-only --use-copy
pg postgres -c "drop role $probe_role"
rg -q '^COPY "auth"\."users"' "$temp/data.sql"

if restore >"$temp/restore-error.log" 2>&1; then
  echo 'An empty PostgreSQL database unexpectedly restored the Supabase-filtered dump.' >&2
  exit 1
fi
if ! rg -q 'ERROR:  (schema "(auth|extensions)"|publication "supabase_realtime") does not exist' "$temp/restore-error.log"; then
  cat "$temp/restore-error.log" >&2
  exit 1
fi
assert_restore_rolled_back
echo 'PASS: the filtered restore into a bare database failed and rolled back the trial role and schema.'

# Supply the managed components of this synthetic source in the disposable destination.
docker exec "$container" pg_dump -U postgres --schema-only --schema=auth --schema=extensions "$source_db" \
  | pg "$restored" -f -
pg "$restored" -c 'create publication supabase_realtime'

# A grant default on the destination can survive the dump's explicit ACL statements.
album_acl="select has_table_privilege('anon','public.chaotic_game_nodes','SELECT'), relrowsecurity
 from pg_class where oid='public.chaotic_game_nodes'::regclass;"
test "$(pg "$source_db" -c "$album_acl")" = 'f|t'
pg "$restored" -c 'alter default privileges for role postgres in schema public grant select on tables to anon'
if restore "$album_acl select 1 / 0;" >"$temp/restore-error.log" 2>&1; then
  echo 'The restore trial unexpectedly committed after the intentional error.' >&2
  exit 1
fi
rg -qx 't\|t' "$temp/restore-error.log"
rg -q 'ERROR:  division by zero' "$temp/restore-error.log"
assert_restore_rolled_back
pg "$restored" -c 'alter default privileges for role postgres in schema public revoke select on tables from anon'
echo 'PASS: a destination default added anon SELECT while RLS stayed active, and the trial was rolled back.'

restore
test "$(pg postgres -c "select to_regrole('$probe_role') is not null")" = t
test "$(pg "$restored" -c 'select (select count(*) from auth.users),(select count(*) from public.chaotic_game_nodes)')" = '1|1'
test "$(pg "$restored" -c "$album_acl")" = 'f|t'
for check in duardin-release-readiness duardin-backup-inventory duardin-backup-integrity \
  duardin-backup-combat-values duardin-backup-access; do
  original=$(pg "$source_db" -f - <"$fixture_dir/$check.sql")
  recovered=$(pg "$restored" -f - <"$fixture_dir/$check.sql")
  test -n "$original"
  test "$original" = "$recovered"
  if [[ "$check" == duardin-release-readiness ]]; then
    [[ "$recovered" == *'|0|[]' ]]
  fi
done
echo 'PASS: with managed prerequisites, the three CLI files restored the fixture and all five reports matched.'

node "$fixture_dir/duardin-release-bundle.mjs" | pg "$restored" -f -
test "$(pg "$restored" -c 'select enabled from chaotic_internal.duardin_capture_control where singleton')" = f
pg "$restored" -f - <"$fixture_dir/duardin-105-integration.test.sql"
echo 'PASS: the release installed with capture paused on the CLI-restored copy and passed the attack 105 fixture.'
