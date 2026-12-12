#!/usr/bin/env bash
# Use a disposable, empty PostgreSQL container with the native game and Duardin combat pilots installed.
set -euo pipefail
if [[ $# -ne 2 || "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK ORIGINAL_COMBAT_DATABASE" >&2
  exit 2
fi
container=$1
baseline=$2
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
work="duardin_install_$$"
failed="duardin_install_failed_$$"
restored="duardin_restore_$$"
temp=$(mktemp -d)
databases=()
cleanup(){
  local status=$?
  for db in "${databases[@]}"; do
    docker exec "$container" dropdb -U postgres "$db" || status=1
  done
  rm -f -- "$temp/capture.sql" "$temp/failure.log" "$temp/baseline.dump"
  rmdir -- "$temp"
  exit "$status"
}
trap cleanup EXIT

pg(){
  local db=$1
  shift
  docker exec -i "$container" psql -XqAt -U postgres -d "$db" -v ON_ERROR_STOP=1 "$@"
}

schema_digest(){
  {
    # Restore can reparse an equivalent CHECK and remove redundant parentheses.
    # Compare PostgreSQL's normalized CHECK definitions alongside the dump.
    docker exec "$container" pg_dump -U postgres --schema-only "$1" |
      sed -E '/^\\(un)?restrict /d; s/^([[:space:]]*(ADD )?CONSTRAINT [^[:space:]]+) CHECK .*/\1 CHECK/'
    pg "$1" <<'SQL'
select n.nspname, r.relname, c.conname, pg_get_constraintdef(c.oid,true), c.convalidated
 from pg_constraint c join pg_namespace n on n.oid=c.connamespace
 left join pg_class r on r.oid=c.conrelid
 where c.contype='c' and n.nspname<>'information_schema' and n.nspname!~'^pg_'
 order by n.nspname,r.relname,c.conname,pg_get_constraintdef(c.oid,true);
SQL
  } | sha256sum | cut -d ' ' -f 1
}

legacy_digest(){
  pg "$1" <<'SQL'
select md5(
 (select jsonb_agg(to_jsonb(a) order by a.id)::text from auth.users a) ||
 (select jsonb_agg(to_jsonb(l) order by l.id)::text from public.chaotic_lobbies l) ||
 (select jsonb_agg(to_jsonb(n) order by n.user_id,n.node_path)::text from public.chaotic_game_nodes n)
);
SQL
}

test "$(pg "$baseline" -c "select not exists(select 1 from auth.users)
  and not exists(select 1 from public.chaotic_lobbies)
  and to_regclass('chaotic_internal.duardin_capture_receipts') is null;")" = t
node "$fixture_dir/duardin-capture-bundle.mjs" >"$temp/capture.sql"
docker exec "$container" createdb -U postgres -T "$baseline" "$work"
databases+=("$work")

pg "$work" <<'SQL'
insert into auth.users(id) values('d0500000-0000-4000-8000-000000000001'),('d0500000-0000-4000-8000-000000000002');
insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
 values('d0500000-0000-4000-8000-000000000003','D05000000003','d0500000-0000-4000-8000-000000000001',
  'd0500000-0000-4000-8000-000000000002','1x1','ready');
insert into public.chaotic_game_nodes(user_id,node_path,data)
 values('d0500000-0000-4000-8000-000000000001','album','[{"id":10,"nome":"Johnes","favorito":true}]'),
       ('d0500000-0000-4000-8000-000000000001','decks/1x1_1','{"criaturas":[null,null,null,null,null,10]}');
SQL
original_schema=$(schema_digest "$work")
original_data=$(legacy_digest "$work")
test -n "$original_data"
docker exec "$container" pg_dump -U postgres --format=custom "$work" >"$temp/baseline.dump"

docker exec "$container" createdb -U postgres -T "$work" "$failed"
databases+=("$failed")
# A still-callable native RPC with source drift passes existence checks, then hits
# the last migration's original-definition guard after the earlier SQL has run.
pg "$failed" <<'SQL'
do $test$
declare native text:=pg_get_functiondef('public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)'::regprocedure);
 edited text;
begin
 edited:=replace(native,$anchor$  card_name:=one_card->>'nome';$anchor$,$anchor$  card_name := one_card->>'nome';$anchor$);
 if native=edited then raise exception 'Esperava a preparação 3x3 original no fixture';end if;
 execute edited;
end;
$test$;
SQL
drifted_schema=$(schema_digest "$failed")
if pg "$failed" <"$temp/capture.sql" >"$temp/failure.log" 2>&1; then
  echo 'The intentional late migration failure was accepted' >&2
  exit 1
fi
rg -q 'A preparação original 3x3 mudou' "$temp/failure.log"
test "$(schema_digest "$failed")" = "$drifted_schema"
test "$(legacy_digest "$failed")" = "$original_data"
echo 'PASS: a late provenance failure rolled back the whole capture bundle with the original legacy rows intact.'

pg "$work" <"$temp/capture.sql" >/dev/null
installed_schema=$(schema_digest "$work")
test "$installed_schema" != "$original_schema"
test "$(legacy_digest "$work")" = "$original_data"
if pg "$work" <"$temp/capture.sql" >"$temp/failure.log" 2>&1; then
  echo 'An already installed capture bundle was applied again' >&2
  exit 1
fi
rg -q 'instalação total ou parcial' "$temp/failure.log"
test "$(schema_digest "$work")" = "$installed_schema"
test "$(legacy_digest "$work")" = "$original_data"
echo 'PASS: install and repeat attempt preserved the legacy album, deck and room.'

pg "$work" <<'SQL'
delete from public.chaotic_lobbies where id='d0500000-0000-4000-8000-000000000003';
delete from auth.users where id in ('d0500000-0000-4000-8000-000000000001','d0500000-0000-4000-8000-000000000002');
SQL
pg "$work" <"$fixture_dir/duardin-combat-provenance.test.sql"
node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" journey
test "$(pg "$work" -c 'select not exists(select 1 from auth.users) and not exists(select 1 from public.chaotic_lobbies)
 and not exists(select 1 from public.chaotic_game_nodes)
 and not exists(select 1 from chaotic_internal.duardin_capture_receipts);')" = t

docker exec "$container" createdb -U postgres -T template0 "$restored"
databases+=("$restored")
docker exec -i "$container" pg_restore -U postgres --exit-on-error -d "$restored" <"$temp/baseline.dump"
test "$(schema_digest "$restored")" = "$original_schema"
test "$(legacy_digest "$restored")" = "$original_data"
echo 'PASS: a separate PostgreSQL database restored the pre-install schema, permissions and legacy rows from the backup.'
