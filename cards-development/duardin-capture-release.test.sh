#!/usr/bin/env bash
# Use a disposable, empty PostgreSQL container. Capture mode expects the combat pilots.
set -euo pipefail
mode=${3:-capture}
if [[ $# -lt 2 || $# -gt 3 || ( "$mode" != capture && "$mode" != full ) ||
  "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK COMPATIBLE_DATABASE [capture|full]" >&2
  exit 2
fi
container=$1
baseline=$2
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
work="duardin_install_$$"
failed="duardin_install_failed_$$"
restored="duardin_restore_$$"
legacy="duardin_legacy_client_$$"
temp=$(mktemp -d)
databases=()
first_pid=
second_pid=
cleanup(){
  local status=$?
  if [[ -n "$first_pid" ]]; then wait "$first_pid" || true; fi
  if [[ -n "$second_pid" ]]; then wait "$second_pid" || true; fi
  for db in "${databases[@]}"; do
    docker exec "$container" dropdb -U postgres "$db" || status=1
  done
  rm -f -- "$temp/capture.sql" "$temp/failure.log" "$temp/baseline.dump" "$temp/first-install.log" "$temp/second-install.log"
  rm -f -- "$temp/restore-schema.sql" "$temp/restore-data.sql"
  rmdir -- "$temp"
  exit "$status"
}
trap cleanup EXIT

pg(){
  local db=$1
  shift
  docker exec -i "$container" psql -XqAt -U postgres -d "$db" -v ON_ERROR_STOP=1 "$@"
}

restore_split_backup(){
  local db=$1
  {
    cat "$temp/restore-schema.sql" &&
      printf '\nset local session_replication_role = replica;\n' &&
      cat "$temp/restore-data.sql" &&
      printf '\n%s\n' "${2:-}"
  } | pg "$db" --single-transaction -f -
}

release_readiness(){
  pg "$1" -c 'set search_path = pg_catalog' -f - <"$fixture_dir/duardin-release-readiness.sql"
}

backup_inventory(){
  pg "$1" -f - <"$fixture_dir/duardin-backup-inventory.sql"
}

backup_integrity(){
  pg "$1" -f - <"$fixture_dir/duardin-backup-integrity.sql"
}

backup_combat_values(){
  local database=$1
  shift
  pg "$database" "$@" -f - <"$fixture_dir/duardin-backup-combat-values.sql"
}

backup_access(){
  pg "$1" -f - <"$fixture_dir/duardin-backup-access.sql"
}

release_function_signatures(){
  pg "$1" -c 'set search_path = pg_catalog' -f - <<'SQL' | LC_ALL=C sort -u
select format('%I.%I(%s)', n.nspname, p.proname, replace(oidvectortypes(p.proargtypes), ', ', ','))
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname in ('public','chaotic_internal') and p.prokind='f';
SQL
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
  local db=$1
  shift
  pg "$db" "$@" -f - <<'SQL'
select md5(jsonb_build_object(
 'users',(select jsonb_agg(to_jsonb(a) order by a.id) from auth.users a),
 'lobbies',(select jsonb_agg(to_jsonb(l) order by l.id) from public.chaotic_lobbies l),
 'nodes',(select jsonb_agg(to_jsonb(n) order by n.user_id,n.node_path) from public.chaotic_game_nodes n),
 'turns',(select jsonb_agg(to_jsonb(m) order by m.lobby_id) from public.chaotic_match_turns m),
 'events',(select jsonb_agg(to_jsonb(e) order by e.lobby_id,e.seq) from public.chaotic_match_events e),
 'training_hp',(select jsonb_agg(to_jsonb(w) order by w.lobby_id,w.actor_id) from public.chaotic_preview_hp_wallets w),
 'training_history',(select jsonb_agg(to_jsonb(h) order by h.lobby_id) from public.chaotic_training_match_history h)
)::text
);
SQL
}

expect_rollback(){
  local reason=$1
  local schema
  schema=$(schema_digest "$failed")
  if pg "$failed" <"$temp/capture.sql" >"$temp/failure.log" 2>&1; then
    echo 'The intentional late migration failure was accepted' >&2
    exit 1
  fi
  rg -q "$reason" "$temp/failure.log"
  test "$(schema_digest "$failed")" = "$schema"
  test "$(legacy_digest "$failed")" = "$original_data"
}

wait_for_installation_lock(){
  local database=$1 condition=$2
  for _ in {1..40}; do
    if [[ "$(pg "$database" -c "select exists($condition)")" == t ]]; then return; fi
    sleep 0.1
  done
  echo 'The installation sessions did not reach the expected lock state.' >&2
  return 1
}

install_concurrently(){
  local database=$1 first_outcome=$2
  local first="duardin-install-first-$$" second="duardin-install-second-$$"
  local -a before_commit=(-e '/^commit;$/i select pg_sleep(8);')
  if [[ "$first_outcome" == rollback ]]; then
    before_commit+=(-e "/^commit;\$/i do \$\$begin raise exception 'forced rollback before Duardin commit';end\$\$;")
  fi
  test "$(rg -c '^commit;$' "$temp/capture.sql")" = 1
  sed "${before_commit[@]}" "$temp/capture.sql" |
    pg "$database" -c "set application_name='$first'; set search_path=pg_catalog; set lock_timeout='20s'" \
    -f - -c 'show search_path' >"$temp/first-install.log" 2>&1 &
  first_pid=$!
  wait_for_installation_lock "$database" "select 1 from pg_stat_activity where application_name='$first' and wait_event='PgSleep'"
  pg "$database" -c "set application_name='$second'; set search_path=pg_catalog; set default_transaction_isolation='repeatable read'; set lock_timeout='20s'" \
    -f - -c 'show search_path' <"$temp/capture.sql" >"$temp/second-install.log" 2>&1 &
  second_pid=$!
  wait_for_installation_lock "$database" "select 1 from pg_stat_activity pending join pg_stat_activity owner
    on owner.pid=any(pg_blocking_pids(pending.pid)) where pending.application_name='$second'
    and pending.wait_event='advisory' and owner.application_name='$first'"
  test "$(pg "$database" -c "select to_regprocedure('public.chaotic_get_duardin_client_capabilities()') is null")" = t
  if [[ "$first_outcome" == rollback ]]; then
    if wait "$first_pid"; then
      echo 'The installer accepted the forced rollback scenario.' >&2
      exit 1
    fi
    first_pid=
    rg -q 'forced rollback before Duardin commit' "$temp/first-install.log"
    wait "$second_pid"
    second_pid=
    test "$(tail -n 1 "$temp/second-install.log")" = pg_catalog
    test "$(pg "$database" -c 'select enabled from chaotic_internal.duardin_capture_control where singleton')" = f
    echo 'PASS: the waiting installer completed after the first rolled back and left capture paused.'
    return
  fi
  wait "$first_pid"
  first_pid=
  if wait "$second_pid"; then
    echo 'Both concurrent installations were accepted.' >&2
    exit 1
  fi
  second_pid=
  rg -q 'instalação total ou parcial' "$temp/second-install.log"
  test "$(tail -n 1 "$temp/first-install.log")" = pg_catalog
  echo 'PASS: the concurrent installer waited for the release lock and was rejected after the first commit.'
}

test "$(pg "$baseline" -c "select not exists(select 1 from auth.users)
  and not exists(select 1 from public.chaotic_lobbies)
  and to_regclass('chaotic_internal.duardin_capture_receipts') is null;")" = t
if [[ "$mode" == full ]]; then
  test "$(pg "$baseline" -c "select to_regclass('chaotic_internal.duardin_105_intents') is null")" = t
  readiness=$(release_readiness "$baseline")
  if [[ "$readiness" != *'|0|[]' ]]; then
    printf 'Unexpected release prerequisites: %s\n' "$readiness" >&2
    exit 1
  fi
  node "$fixture_dir/duardin-release-bundle.mjs" >"$temp/capture.sql"
  docker exec "$container" createdb -U postgres -T "$baseline" "$legacy"
  databases+=("$legacy")
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$legacy" legacy-activation
else
  node "$fixture_dir/duardin-capture-bundle.mjs" >"$temp/capture.sql"
fi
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
insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,last_player,turn_no,status)
 values('d0500000-0000-4000-8000-000000000003','d0500000-0000-4000-8000-000000000001',
  'd0500000-0000-4000-8000-000000000002','d0500000-0000-4000-8000-000000000002',
  'd0500000-0000-4000-8000-000000000001',2,'active');
insert into public.chaotic_match_events(lobby_id,seq,actor_id,event_type,turn_no)
 values('d0500000-0000-4000-8000-000000000003',1,'d0500000-0000-4000-8000-000000000001','start',1),
       ('d0500000-0000-4000-8000-000000000003',2,'d0500000-0000-4000-8000-000000000001','pass',2);
insert into public.chaotic_preview_loadouts(lobby_id,actor_id,card_instance_id,creature_name,tribe,position,deck_slot,stats)
 values('d0500000-0000-4000-8000-000000000003','d0500000-0000-4000-8000-000000000001',
  '10','Johnes','Azul',6,1,'{"c":50,"p":50,"s":50,"v":50,"e":60}'),
 ('d0500000-0000-4000-8000-000000000003','d0500000-0000-4000-8000-000000000002',
  'legacy-guest-unit','Kiru','Azul',6,1,'{"c":50,"p":50,"s":50,"v":50,"e":55}');
insert into public.chaotic_preview_hp_wallets(lobby_id,actor_id,creature_instance_id,init_turn,location_id,hp_max,hp_remaining,projected_hits)
 values('d0500000-0000-4000-8000-000000000003','d0500000-0000-4000-8000-000000000001','10',1,501,60,47,1),
 ('d0500000-0000-4000-8000-000000000003','d0500000-0000-4000-8000-000000000002','legacy-guest-unit',1,501,55,55,0);
insert into public.chaotic_training_match_history(lobby_id,winner_id,defeated_id,decided_turn,recorded_at)
 values('d0500000-0000-4000-8000-000000000004','d0500000-0000-4000-8000-000000000001',
  'd0500000-0000-4000-8000-000000000002',7,'2026-12-12T00:00:00Z');
SQL
original_schema=$(schema_digest "$work")
original_data=$(legacy_digest "$work")
test -n "$original_data"
original_inventory=$(backup_inventory "$work")
test -n "$original_inventory"
if [[ "$mode" == full ]]; then
  original_combat_values=$(backup_combat_values "$work")
  test -n "$original_combat_values"
  original_access=$(backup_access "$work")
  test -n "$original_access"
fi
docker exec "$container" pg_dump -U postgres --format=custom "$work" >"$temp/baseline.dump"

docker exec "$container" createdb -U postgres -T "$work" "$failed"
databases+=("$failed")
if [[ "$mode" == full ]]; then
  pg "$failed" -c "insert into public.chaotic_preview_card_reference(kind,card_id,card_name,energy_base)
    values('creature','17','Duardin catalog collision fixture',70)"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq 'public.chaotic_preview_card_reference Duardin catalog entry' <<<"$readiness"
  rg -Fq '"observed": "conflicting entry"' <<<"$readiness"
  expect_rollback 'Duardin: conflicting canonical creature identity or stats'
  pg "$failed" -c "delete from public.chaotic_preview_card_reference
    where kind='creature' and card_id='17' and card_name='Duardin catalog collision fixture'"

  pg "$failed" -c "insert into public.chaotic_preview_mugic_token_catalog(creature_name,starting_tokens) values('Duardin',1)"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq 'public.chaotic_preview_mugic_token_catalog Duardin catalog entry' <<<"$readiness"
  rg -Fq '"observed": "conflicting entry"' <<<"$readiness"
  expect_rollback 'Duardin: conflicting initial token count'
  pg "$failed" -c "delete from public.chaotic_preview_mugic_token_catalog where creature_name='Duardin'"
  echo 'PASS: readiness detected independent Duardin catalog collisions and the package rolled back.'

  pg "$failed" -c "insert into public.chaotic_preview_card_reference
    (kind,card_id,card_name,energy_base,creature_elements,creature_stats)
    values('creature','17','Duardin',70,'[\"fogo\",\"terra\"]',
     '{\"coragem\":90,\"poder\":55,\"sabedoria\":70,\"velocidade\":40,\"energia\":70}');
    insert into public.chaotic_preview_mugic_token_catalog(creature_name,starting_tokens) values('Duardin',2);"
  readiness=$(release_readiness "$failed")
  [[ "$readiness" == *'|0|[]' ]]
  pg "$failed" -c "delete from public.chaotic_preview_card_reference
    where kind='creature' and card_id='17' and card_name='Duardin';
    delete from public.chaotic_preview_mugic_token_catalog where creature_name='Duardin';"
  pg "$failed" -c 'alter table public.chaotic_preview_card_reference rename column energy_base to duardin_test_energy_base'
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq 'public.chaotic_preview_card_reference Duardin catalog entry' <<<"$readiness"
  rg -Fq '"observed": "missing columns"' <<<"$readiness"
  pg "$failed" -c 'alter table public.chaotic_preview_card_reference rename column duardin_test_energy_base to energy_base'
  echo 'PASS: readiness accepted canonical Duardin rows and reported a missing catalog column.'

  pg "$failed" -c "alter table public.chaotic_preview_card_reference drop constraint chaotic_preview_card_reference_pkey;
    create unique index duardin_test_partial_catalog_key on public.chaotic_preview_card_reference(kind,card_id,card_name)
      where kind='creature'"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq 'public.chaotic_preview_card_reference Duardin conflict key' <<<"$readiness"
  rg -Fq '"observed": "missing matching unique index"' <<<"$readiness"
  expect_rollback 'there is no unique or exclusion constraint matching the ON CONFLICT specification'
  pg "$failed" -c 'drop index public.duardin_test_partial_catalog_key;
    create unique index duardin_test_catalog_key on public.chaotic_preview_card_reference(card_name,card_id,kind) include(energy_base)'
  readiness=$(release_readiness "$failed")
  [[ "$readiness" == *'|0|[]' ]]
  pg "$failed" -c 'drop index public.duardin_test_catalog_key;
    alter table public.chaotic_preview_card_reference add constraint chaotic_preview_card_reference_pkey primary key(kind,card_id,card_name);
    alter table public.chaotic_preview_mugic_token_catalog add constraint duardin_test_deferred_catalog_key unique(creature_name) deferrable'
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq 'public.chaotic_preview_mugic_token_catalog Duardin conflict key' <<<"$readiness"
  rg -Fq '"observed": "deferrable unique index"' <<<"$readiness"
  expect_rollback 'ON CONFLICT does not support deferrable unique constraints/exclusion constraints as arbiters'
  pg "$failed" -c 'alter table public.chaotic_preview_mugic_token_catalog drop constraint duardin_test_deferred_catalog_key'
  echo 'PASS: readiness rejected partial and deferrable conflict keys and accepted a reordered key with an included column.'

  pg "$failed" -c 'create schema if not exists chaotic_internal'
  for object in public.chaotic_preview_duardin_1x1_reactions chaotic_internal.duardin_105_reflections; do
    pg "$failed" -c "create table $object (fixture integer)"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"$object\"" <<<"$readiness"
    rg -q '"observed": "present"' <<<"$readiness"
    expect_rollback "relation \"${object##*.}\" already exists"
    pg "$failed" -c "drop table $object"
  done
  echo 'PASS: readiness detected isolated Duardin tables left by a partial installation and the package rolled back.'
  pg "$failed" -c "create function public.duardin_test_noop_trigger() returns trigger language plpgsql as 'begin return new; end'"
  for object in public.chaotic_game_nodes.protect_claimed_duardin_album \
    public.chaotic_preview_3x3_defense_windows.chaotic_guard_duardin_105_defense_choice; do
    relation=${object%.*}
    trigger=${object##*.}
    pg "$failed" -c "create trigger $trigger before update on $relation
      for each row execute function public.duardin_test_noop_trigger()"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"$object\"" <<<"$readiness"
    rg -Fq '"observed": "present"' <<<"$readiness"
    expect_rollback "trigger \"$trigger\" for relation \"${relation##*.}\" already exists"
    pg "$failed" -c "drop trigger $trigger on $relation"
  done
  pg "$failed" -c 'drop function public.duardin_test_noop_trigger()'
  pg "$failed" -c 'create table chaotic_internal.duardin_install_index_fixture(id integer)'
  for index in duardin_3x3_bomb_205_single_open_blast duardin_claimed_capture_owner; do
    pg "$failed" -c "create index $index on chaotic_internal.duardin_install_index_fixture(id)"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"chaotic_internal.$index\"" <<<"$readiness"
    rg -Fq '"observed": "present"' <<<"$readiness"
    expect_rollback "relation \"$index\" already exists"
    pg "$failed" -c "drop index chaotic_internal.$index"
  done
  pg "$failed" -c 'drop table chaotic_internal.duardin_install_index_fixture'
  echo 'PASS: readiness detected isolated Duardin trigger and index collisions and the package rolled back.'
  for signature in 'public.chaotic_preview_duardin_capture(uuid)' \
    'public.chaotic_scan_duardin_frame(uuid,uuid,integer)' \
    'public.chaotic_preview_duardin_borrowed_105_reflection(uuid,integer,text)' \
    'public.chaotic_respond_preview_duardin_1x1_reflection(uuid,integer,text)'; do
    pg "$failed" -c "create function $signature returns jsonb language sql as 'select null::jsonb'"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"$signature\"" <<<"$readiness"
    rg -q '"observed": "present"' <<<"$readiness"
    function_name=${signature%%\(*}
    expect_rollback "function \"${function_name##*.}\" already exists with same argument types"
    pg "$failed" -c "drop function $signature"
  done
  echo 'PASS: readiness detected isolated capture, radar and combat functions and the package rolled back.'
  for column in public.chaotic_preview_3x3_training_damage_events.duardin_prevented_damage \
    public.chaotic_preview_3x3_training_outcomes.evidence_contact_turn; do
    relation=${column%.*}
    column_name=${column##*.}
    pg "$failed" -c "alter table $relation add column $column_name integer"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"$column\"" <<<"$readiness"
    rg -q '"observed": "present"' <<<"$readiness"
    expect_rollback "column \"$column_name\" of relation \"${relation##*.}\" already exists"
    pg "$failed" -c "alter table $relation drop column $column_name"
  done
  echo 'PASS: readiness detected Duardin columns left on native tables and the package rolled back.'
  for column in public.chaotic_preview_3x3_defense_windows.status public.chaotic_preview_loadouts.creature_name; do
    relation=${column%.*}
    column_name=${column##*.}
    pg "$failed" -c "alter table $relation rename column $column_name to duardin_fixture_$column_name"
    readiness=$(release_readiness "$failed")
    test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
    rg -Fq "\"object\": \"$column\"" <<<"$readiness"
    rg -Fq '"observed": "absent"' <<<"$readiness"
    expect_rollback "column (old|new)[.]$column_name does not exist"
    pg "$failed" -c "alter table $relation rename column duardin_fixture_$column_name to $column_name"
  done
  echo 'PASS: readiness detected missing native trigger columns and the package rolled back.'
  knockout_table=public.chaotic_preview_3x3_hp_wallets
  knockout_trigger=chaotic_preview_3x3_training_knockout_after_hp
  pg "$failed" -c "alter table $knockout_table disable trigger $knockout_trigger"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$knockout_table.$knockout_trigger\"" <<<"$readiness"
  rg -q '"observed": "disabled"' <<<"$readiness"
  pg "$failed" -c "alter table $knockout_table enable replica trigger $knockout_trigger"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$knockout_table.$knockout_trigger\"" <<<"$readiness"
  rg -q '"observed": "replica only"' <<<"$readiness"
  pg "$failed" -c "alter table $knockout_table enable trigger $knockout_trigger"
  archive_table=public.chaotic_preview_3x3_training_outcomes
  archive_trigger=chaotic_archive_verified_training_result_after_insert
  archive_definition=$(pg "$failed" -c "select pg_get_triggerdef(oid) from pg_trigger
    where tgrelid='$archive_table'::regclass and tgname='$archive_trigger'")
  pg "$failed" -c "drop trigger $archive_trigger on $archive_table"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$archive_table.$archive_trigger\"" <<<"$readiness"
  rg -q '"observed": null' <<<"$readiness"
  expect_rollback "trigger \"$archive_trigger\" for table \"${archive_table##*.}\" does not exist"
  pg "$failed" -c "$archive_definition"
  echo 'PASS: readiness detected missing, disabled and replica-only native triggers.'
  pg "$failed" -c 'alter publication supabase_realtime rename to duardin_test_native_realtime'
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -q 'supabase_realtime publication' <<<"$readiness"
  rg -q '"observed": null' <<<"$readiness"
  expect_rollback 'publication "supabase_realtime" does not exist'
  pg "$failed" -c 'create publication supabase_realtime for all tables'
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -q 'supabase_realtime publication' <<<"$readiness"
  rg -q '"observed": "FOR ALL TABLES"' <<<"$readiness"
  expect_rollback 'publication "supabase_realtime" is defined as FOR ALL TABLES'
  echo 'PASS: readiness identified incompatible Realtime publications and both installation failures rolled back.'
  pg "$failed" <<'SQL'
drop publication supabase_realtime;
create publication supabase_realtime for table public.chaotic_game_nodes,public.chaotic_lobbies,
 public.chaotic_match_events,public.chaotic_match_turns,public.chaotic_preview_3x3_defense_windows,
 public.chaotic_preview_3x3_training_damage_events,public.chaotic_preview_3x3_training_knockouts,
 public.chaotic_preview_3x3_training_outcomes with (publish='insert,delete');
SQL
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq '"object": "supabase_realtime operations"' <<<"$readiness"
  rg -Fq '"observed": "insert,delete"' <<<"$readiness"
  pg "$failed" <<'SQL'
alter publication supabase_realtime set (publish='insert,update,delete');
alter publication supabase_realtime drop table public.chaotic_game_nodes, public.chaotic_match_turns;
SQL
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 2
  rg -Fq '"object": "supabase_realtime public.chaotic_game_nodes"' <<<"$readiness"
  rg -Fq '"object": "supabase_realtime public.chaotic_match_turns"' <<<"$readiness"
  rg -Fq '"observed": "missing"' <<<"$readiness"
  echo 'PASS: readiness detected omitted Realtime updates and missing album and turn subscriptions.'
  pg "$failed" <<'SQL'
alter publication supabase_realtime add table public.chaotic_match_turns,
 public.chaotic_game_nodes (user_id,node_path);
SQL
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq '"object": "supabase_realtime public.chaotic_game_nodes"' <<<"$readiness"
  rg -Fq '"observed": "missing columns: data"' <<<"$readiness"
  pg "$failed" <<'SQL'
alter publication supabase_realtime drop table public.chaotic_game_nodes;
alter publication supabase_realtime add table public.chaotic_game_nodes where (node_path <> 'album');
SQL
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq '"object": "supabase_realtime public.chaotic_game_nodes"' <<<"$readiness"
  rg -Fq '"observed": "row filter"' <<<"$readiness"
  pg "$failed" <<'SQL'
drop publication supabase_realtime;
alter publication duardin_test_native_realtime rename to supabase_realtime;
SQL
  readiness=$(release_readiness "$failed")
  [[ "$readiness" == *'|0|[]' ]]
  echo 'PASS: readiness detected missing Realtime album payload columns and row filters.'
  damage_table=public.chaotic_preview_3x3_training_damage_events
  hp_check=chaotic_preview_3x3_training_elemental_hp_after
  hp_definition=$(pg "$failed" -c "select pg_get_constraintdef(oid) from pg_constraint
    where conrelid='$damage_table'::regclass and conname='$hp_check'")
  pg "$failed" -c "alter table $damage_table drop constraint $hp_check"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$hp_check\"" <<<"$readiness"
  rg -Fq '"observed": null' <<<"$readiness"
  expect_rollback "constraint \"$hp_check\" of relation \"${damage_table##*.}\" does not exist"
  pg "$failed" -c "alter table $damage_table add constraint $hp_check $hp_definition not valid"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$hp_check\"" <<<"$readiness"
  rg -Fq '"observed": "not validated"' <<<"$readiness"
  pg "$failed" -c "alter table $damage_table validate constraint $hp_check"
  spend_table=public.chaotic_preview_3x3_attack_spends
  spend_check=chaotic_preview_3x3_training_settlement_consistency
  spend_definition=$(pg "$failed" -c "select pg_get_constraintdef(oid) from pg_constraint
    where conrelid='$spend_table'::regclass and conname='$spend_check'")
  pg "$failed" -c "alter table $spend_table drop constraint $spend_check, add constraint $spend_check check (true)"
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 1
  rg -Fq "\"object\": \"$spend_check\"" <<<"$readiness"
  rg -q '"observed": "[0-9a-f]{32}"' <<<"$readiness"
  expect_rollback 'As regras de pagamento mudaram; revise a integração Duardin 107'
  pg "$failed" -c "alter table $spend_table drop constraint $spend_check, add constraint $spend_check $spend_definition"
  readiness=$(release_readiness "$failed")
  [[ "$readiness" == *'|0|[]' ]]
  echo 'PASS: readiness detected missing, unvalidated and changed native combat constraints.'
  pg "$failed" <<'SQL'
do $test$
declare native text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_sopro_115(uuid,integer)'::regprocedure);
 edited text;
begin
 edited:=replace(native,'Apenas o atacante no turno ativo aplica dano de treino','Apenas o atacante no turno ativo aplica dano de treino.');
 if native=edited then raise exception 'Esperava o RPC original do SOPRO 115 no fixture';end if;
 execute edited;
end;
$test$;
SQL
  expect_rollback 'A liquidação original do ataque 115 mudou'
  echo 'PASS: a late native combat mismatch rolled back the whole release.'
  pg "$failed" -c 'alter function public.chaotic_apply_preview_3x3_training_tornado_109(uuid,integer) rename to duardin_test_missing_tornado'
  pg "$failed" -c 'revoke select on public.chaotic_match_turns from authenticated'
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 3
  rg -q 'chaotic_apply_preview_3x3_training_sopro_115' <<<"$readiness"
  rg -q 'chaotic_apply_preview_3x3_training_tornado_109' <<<"$readiness"
  rg -q 'authenticated SELECT on public.chaotic_match_turns' <<<"$readiness"
  echo 'PASS: read-only readiness detected native function drift, a missing function and a missing grant.'
  pg "$failed" <<'SQL'
alter policy chaotic_match_member_read on public.chaotic_match_turns using (true);
create policy duardin_test_extra_select on public.chaotic_match_turns for select to public using (true);
revoke execute on function public.chaotic_get_preview_3x3_safe_inspections(uuid) from public,authenticated;
SQL
  readiness=$(release_readiness "$failed")
  test "$(cut -d '|' -f 3 <<<"$readiness")" = 6
  rg -q 'chaotic_match_member_read SELECT policy' <<<"$readiness"
  rg -q 'additional SELECT policies for authenticated' <<<"$readiness"
  rg -q 'authenticated EXECUTE on public.chaotic_get_preview_3x3_safe_inspections' <<<"$readiness"
  echo 'PASS: read-only readiness detected changed membership, additional room access and a revoked RPC grant.'
  docker exec "$container" dropdb -U postgres "$failed"
  docker exec "$container" createdb -U postgres -T "$work" "$failed"
fi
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
expect_rollback 'A preparação original 3x3 mudou'
echo 'PASS: a late provenance failure rolled back the whole bundle with the original legacy rows intact.'

if [[ "$mode" == full ]]; then
  docker exec "$container" dropdb -U postgres "$failed"
  docker exec "$container" createdb -U postgres -T "$work" "$failed"
  install_concurrently "$failed" rollback
  install_concurrently "$work" commit
  test "$(schema_digest "$failed")" = "$(schema_digest "$work")"
  test "$(legacy_digest "$failed")" = "$original_data"
  native_functions=$(release_function_signatures "$baseline")
  installed_functions=$(release_function_signatures "$work")
  new_functions=$(LC_ALL=C comm -13 <(printf '%s\n' "$native_functions") <(printf '%s\n' "$installed_functions"))
  readiness=$(release_readiness "$work")
  reported_functions=$(node -e '
    const {readFileSync} = require("node:fs");
    const differences = JSON.parse(readFileSync(0, "utf8").trim().split("|").slice(3).join("|"));
    for (const {object, expected, observed} of differences) {
      if (expected === "absent" && observed === "present" && object.endsWith(")")) console.log(object);
    }
  ' <<<"$readiness" | LC_ALL=C sort -u)
  diff -u <(printf '%s\n' "$new_functions") <(printf '%s\n' "$reported_functions")
  echo 'PASS: readiness matched every function added by the package, including overloads.'
else
  session_path=$(pg "$work" -c 'set search_path = pg_catalog' -f - -c 'show search_path' <"$temp/capture.sql" | tail -n 1)
  test "$session_path" = pg_catalog
fi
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
echo 'PASS: install and repeat attempt preserved the legacy album, deck, room, active turn, training HP and archived training history.'

pg "$work" <<'SQL'
delete from public.chaotic_lobbies where id='d0500000-0000-4000-8000-000000000003';
delete from auth.users where id in ('d0500000-0000-4000-8000-000000000001','d0500000-0000-4000-8000-000000000002');
SQL
pg "$work" <"$fixture_dir/duardin-capture-pause.test.sql"
if [[ "$mode" == full ]]; then
  pg "$work" <"$fixture_dir/duardin-client-capabilities.test.sql"
  pg "$work" -c "alter table $knockout_table disable trigger $knockout_trigger"
  if pg "$work" <"$fixture_dir/duardin-105-integration.test.sql" >"$temp/failure.log" 2>&1; then
    echo 'The attack 105 fixture accepted a disabled native knockout trigger.' >&2
    exit 1
  fi
  rg -q 'Wrong knockout count scenario 9' "$temp/failure.log"
  pg "$work" -c "alter table $knockout_table enable trigger $knockout_trigger"
  echo 'PASS: the attack 105 fixture caught a disabled native knockout trigger.'
  pg "$work" <"$fixture_dir/duardin-105-integration.test.sql"
  bash "$fixture_dir/duardin-1x1-concurrency.test.sh" "$container" "$work" combined-reflection
  bash "$fixture_dir/duardin-3x3-bomb-205-concurrency.test.sh" "$container" "$work" reflection
fi
pg "$work" -c 'update chaotic_internal.duardin_capture_control set enabled=true where singleton'
pg "$work" <"$fixture_dir/duardin-capture.test.sql"
pg "$work" <"$fixture_dir/duardin-combat-provenance.test.sql"
if [[ "$mode" == full ]]; then
  bash "$fixture_dir/duardin-capture-concurrency.test.sh" "$container" "$work" album
fi
bash "$fixture_dir/duardin-scanner-concurrency.test.sh" "$container" "$work" pause
browser_mode=journey-paused
if [[ "$mode" == full ]]; then
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" scan-final-replay
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" scan-final-restore
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" scan-resume-expiry
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-reload
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-restore
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-intent
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-account
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" preview-expiry
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" preview-discarded
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" preview-saved
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" preview-session
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-expiry
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-expiry-click
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-session
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-session-click
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-album
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-stale
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-discarded
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-discarded-stale
  node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" claim-discard-restore
  browser_mode=journey-activated
fi
node "$fixture_dir/duardin-scanner-browser.test.mjs" "$container" "$work" "$browser_mode"
test "$(pg "$work" -c 'select not exists(select 1 from auth.users) and not exists(select 1 from public.chaotic_lobbies)
 and not exists(select 1 from public.chaotic_game_nodes)
 and not exists(select 1 from public.chaotic_preview_hp_wallets)
 and not exists(select 1 from public.chaotic_training_match_history)
 and not exists(select 1 from chaotic_internal.duardin_capture_receipts);')" = t

docker exec "$container" createdb -U postgres -T template0 "$restored"
databases+=("$restored")
if [[ "$mode" == full ]]; then
  # The fixture container already has the native roles. Split one snapshot into schema and data,
  # then rehearse the transaction used for a Supabase logical restore.
  docker exec -i "$container" pg_restore --schema-only --file=- <"$temp/baseline.dump" >"$temp/restore-schema.sql"
  docker exec -i "$container" pg_restore --data-only --file=- <"$temp/baseline.dump" >"$temp/restore-data.sql"
  empty_schema=$(schema_digest "$restored")
  if restore_split_backup "$restored" 'select 1 / 0;' >"$temp/failure.log" 2>&1; then
    echo 'The split restore accepted the intentional error after importing data.' >&2
    exit 1
  fi
  rg -Fq 'division by zero' "$temp/failure.log"
  test "$(schema_digest "$restored")" = "$empty_schema"
  restore_split_backup "$restored"
  echo 'PASS: the split logical restore rolled back schema and data on a late error, then restored the same backup in one transaction.'
else
  docker exec -i "$container" pg_restore -U postgres --exit-on-error -d "$restored" <"$temp/baseline.dump"
fi
test "$(schema_digest "$restored")" = "$original_schema"
test "$(legacy_digest "$restored")" = "$original_data"
test "$(backup_inventory "$restored")" = "$original_inventory"
# Each probe rolls back on disconnect and must change the digest independently.
changed_turn=$(legacy_digest "$restored" -c 'begin; update public.chaotic_match_turns set current_player=last_player')
changed_events=$(legacy_digest "$restored" -c 'begin; delete from public.chaotic_match_events where seq=2')
changed_training_hp=$(legacy_digest "$restored" -c 'begin; update public.chaotic_preview_hp_wallets set hp_remaining=hp_max,projected_hits=0 where hp_remaining<hp_max')
changed_training_history=$(legacy_digest "$restored" -c 'begin; delete from public.chaotic_training_match_history')
[[ -n "$changed_turn" && "$changed_turn" != "$original_data" ]]
[[ -n "$changed_events" && "$changed_events" != "$original_data" ]]
[[ -n "$changed_training_hp" && "$changed_training_hp" != "$original_data" ]]
[[ -n "$changed_training_history" && "$changed_training_history" != "$original_data" ]]
test "$(legacy_digest "$restored")" = "$original_data"
echo 'PASS: the backup restored schema, permissions and legacy rows, and the check detects turn, event, training HP and archived training history damage.'

if [[ "$mode" == full ]]; then
  readiness=$(release_readiness "$restored")
  [[ "$readiness" == *'|0|[]' ]]
  test "$(backup_integrity "$restored")" = '9|0|[]'
  test "$(backup_access "$restored")" = "$original_access"
  original_loadout_policy=$(pg "$restored" -c "select pg_get_expr(polqual,polrelid) from pg_policy
    where polrelid='public.chaotic_preview_loadouts'::regclass and polname='chaotic_preview_loadout_members_read'")
  test -n "$original_loadout_policy"
  pg "$restored" -c 'alter policy chaotic_preview_loadout_members_read on public.chaotic_preview_loadouts using (false)'
  test "$(release_readiness "$restored")" = "$readiness"
  test "$(backup_combat_values "$restored")" = "$original_combat_values"
  test "$(pg "$restored" -c "set role authenticated; set request.jwt.claim.sub='d0500000-0000-4000-8000-000000000001'" \
  -c 'select count(*) from public.chaotic_preview_loadouts')" = 0
  printf '%s\n%s\n' "$original_access" "$(backup_access "$restored")" | node -e '
    const assert = require("node:assert/strict");
    const [before, after] = require("node:fs").readFileSync(0, "utf8").trim().split("\n").map(JSON.parse);
    const table = "chaotic_preview_loadouts";
    assert.equal(Object.keys(before).length, 7);
    assert.notEqual(after[table].policy_fingerprint, before[table].policy_fingerprint);
    after[table].policy_fingerprint = before[table].policy_fingerprint;
    assert.deepEqual(after, before);
  '
  pg "$restored" -c "alter policy chaotic_preview_loadout_members_read on public.chaotic_preview_loadouts
    using ($original_loadout_policy)"
  test "$(backup_access "$restored")" = "$original_access"
  test "$(pg "$restored" -c "set role authenticated; set request.jwt.claim.sub='d0500000-0000-4000-8000-000000000001'" \
  -c 'select count(*) from public.chaotic_preview_loadouts')" = 2
  echo 'PASS: the backup access report detected the changed loadout policy and restoring it recovered both visible formations.'

  test "$(backup_combat_values "$restored" -c "set time zone 'America/Sao_Paulo'")" = "$original_combat_values"
  # A legal change to a formation can preserve the existing digest, inventory and references.
  pg "$restored" -c "update public.chaotic_preview_loadouts set stats=jsonb_set(stats,'{c}','51')
    where actor_id='d0500000-0000-4000-8000-000000000001';"
  test "$(legacy_digest "$restored")" = "$original_data"
  test "$(backup_inventory "$restored")" = "$original_inventory"
  test "$(backup_integrity "$restored")" = '9|0|[]'
  printf '%s\n%s\n' "$original_combat_values" "$(backup_combat_values "$restored")" | node -e '
    const assert = require("node:assert/strict");
    const [before, after] = require("node:fs").readFileSync(0, "utf8").trim().split("\n").map(JSON.parse);
    assert.equal(Object.keys(before).length, 5);
    assert.deepEqual(Object.keys(after), Object.keys(before));
    assert.deepEqual(Object.keys(before).filter(table => before[table] !== after[table]), ["chaotic_preview_loadouts"]);
  '
  pg "$restored" -c "update public.chaotic_preview_loadouts set stats=jsonb_set(stats,'{c}','50')
    where actor_id='d0500000-0000-4000-8000-000000000001';"
  test "$(backup_combat_values "$restored")" = "$original_combat_values"
  echo 'PASS: the backup combat fingerprints detected stale formation values with the same counts and references.'

  pg "$restored" -f - <"$temp/capture.sql"
  test "$(schema_digest "$restored")" = "$installed_schema"
  test "$(legacy_digest "$restored")" = "$original_data"
  test "$(pg "$restored" -c 'select enabled from chaotic_internal.duardin_capture_control where singleton')" = f
  pg "$restored" <"$fixture_dir/duardin-105-integration.test.sql"
  test "$(legacy_digest "$restored")" = "$original_data"
  echo 'PASS: the complete package installed on the restored backup with capture paused, and the 105 fixture preserved the recovered rows.'

  recovered_inventory=$(backup_inventory "$restored")
  # A split import can leave validated foreign keys with orphaned rows, even when counts match.
  pg "$restored" -c "begin; set local session_replication_role=replica;
    update public.chaotic_preview_loadouts set actor_id='d0500000-0000-4000-8000-000000000009'
    where actor_id='d0500000-0000-4000-8000-000000000001'; commit;"
  test "$(backup_inventory "$restored")" = "$recovered_inventory"
  test "$(legacy_digest "$restored")" = "$original_data"
  integrity=$(backup_integrity "$restored")
  test "$integrity" = '9|2|[{"orphan_rows": 1, "relationship": "loadout_actor"}, {"orphan_rows": 1, "relationship": "training_hp_loadout"}]'
  pg "$restored" -c "update public.chaotic_preview_loadouts set actor_id='d0500000-0000-4000-8000-000000000001'
    where actor_id='d0500000-0000-4000-8000-000000000009';"
  test "$(backup_integrity "$restored")" = '9|0|[]'
  echo 'PASS: the backup integrity check detected broken formation and HP references without a change in row counts.'

  # Simulate one omitted parent row after a split import with foreign-key triggers suspended.
  pg "$restored" -c "begin; set local session_replication_role=replica;
    delete from public.chaotic_preview_loadouts where actor_id='d0500000-0000-4000-8000-000000000001'; commit;"
  test "$(legacy_digest "$restored")" = "$original_data"
  printf '%s\n%s\n' "$recovered_inventory" "$(backup_inventory "$restored")" | node -e '
    const assert = require("node:assert/strict");
    const [before, after] = require("node:fs").readFileSync(0, "utf8").trim().split("\n").map(JSON.parse);
    const table = "public.chaotic_preview_loadouts";
    assert.deepEqual(before.find(entry => entry.table === table), {table, status: "counted", rows: 2});
    assert.deepEqual(after.find(entry => entry.table === table), {table, status: "counted", rows: 1});
  '
  echo 'PASS: the backup inventory detected a lost combat loadout in a restored copy with the same legacy digest.'
fi
