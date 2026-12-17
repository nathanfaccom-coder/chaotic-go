#!/usr/bin/env bash
set -euo pipefail
mode=${3:-}
if [[ $# -lt 2 || $# -gt 3 || ( -n "$mode" && "$mode" != map && "$mode" != pause ) ||
  "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK TEST_DATABASE [map|pause]" >&2
  exit 2
fi
pg=(docker exec -i "$1" psql -X -qAt -U postgres -d "$2" -v ON_ERROR_STOP=1)
test "$("${pg[@]}" -c 'select not exists(select 1 from auth.users)')" = t
if [[ "$mode" == pause ]]; then
  test "$("${pg[@]}" -c 'select enabled from chaotic_internal.duardin_capture_control where singleton')" = t
fi
ids=$("${pg[@]}" -F ' ' -c 'select gen_random_uuid(),gen_random_uuid(),gen_random_uuid()')
read -r owner encounter press <<< "$ids"
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
receipts=$(mktemp -d)
first_pid=
second_pid=
cleanup(){
  local status=$?
  if [[ -n "$first_pid" ]]; then wait "$first_pid" || true; fi
  if [[ -n "$second_pid" ]]; then wait "$second_pid" || true; fi
  if [[ "$mode" == pause ]]; then
    "${pg[@]}" -c 'update chaotic_internal.duardin_capture_control set enabled=true where singleton' || status=1
  fi
  if ! "${pg[@]}" -v owner="$owner" <<'SQL'
delete from auth.users where id=:'owner';
SQL
  then status=1; fi
  rm -rf -- "$receipts"
  exit "$status"
}
trap cleanup EXIT
"${pg[@]}" -v duardin_scanner_race=1 -v owner="$owner" -v encounter="$encounter" \
  <"$fixture_dir/duardin-scanner.test.sql" >/dev/null

wait_for_session(){
  local name=$1 predicate=$2
  for _ in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$name' and $predicate")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  return 1
}

first="duardin-scan-first-$$"
second="duardin-scan-second-$$"
wait_for_second_to_block(){
  wait_for_session "$second" "wait_event_type='Lock' and exists (
    select 1 from pg_stat_activity blocker where blocker.application_name='$first'
      and blocker.pid=any(pg_blocking_pids(pg_stat_activity.pid)))"
}
authenticate="set request.jwt.claim.sub='$owner'; set role authenticated;"
attempt="select public.chaotic_scan_duardin_frame('$encounter','$press',19);"
"${pg[@]}" -c "set application_name='$first'; begin;
 update chaotic_internal.duardin_scanner_encounters set started_at=clock_timestamp()-interval '7620 milliseconds'
 where encounter_id='$encounter'; $authenticate $attempt select pg_sleep(5); commit;" >"$receipts/first" &
first_pid=$!
wait_for_session "$first" "wait_event='PgSleep'"
"${pg[@]}" -c "set application_name='$second'; $authenticate $attempt" >"$receipts/second" &
second_pid=$!
wait_for_second_to_block
wait "$first_pid"
wait "$second_pid"
first_pid=
second_pid=
receipt=$(head -n 1 "$receipts/first")
[[ "$receipt" == *'"status": "won"'* ]]
test "$receipt" = "$(cat "$receipts/second")"
state=$("${pg[@]}" -v encounter="$encounter" -v owner="$owner" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_scanner_presses where encounter_id=:'encounter' and frame=19),
 (select count(*) from chaotic_internal.duardin_capture_receipts where capture_id=:'encounter' and owner_id=:'owner'),
 (select count(*) from public.chaotic_game_nodes where user_id=:'owner' and node_path='album');
SQL
)
test "$state" = '1|1|0'
echo 'PASS: concurrent fourth hits returned one winning receipt and issued one unpublished DNA card.'

if [[ -n "$mode" ]]; then
  marker=$("${pg[@]}" -c 'select gen_random_uuid()')
  expect_expired_grant(){
    local lock_marker=$1 transaction_end=$2
    "${pg[@]}" -c "set application_name='$first'; begin;
      $lock_marker select pg_sleep(5); $transaction_end;" >"$receipts/first" &
    first_pid=$!
    wait_for_session "$first" "wait_event='PgSleep'"
    "${pg[@]}" -c "set application_name='$second'; set role service_role;
      select public.chaotic_allow_duardin_map_encounter('$marker','$owner',statement_timestamp()+interval '2 seconds',0,0);" \
      >"$receipts/second" 2>&1 &
    second_pid=$!
    wait_for_second_to_block
    wait "$first_pid"
    if wait "$second_pid"; then
      echo 'The radar reported success for a grant that expired while waiting for a lock.' >&2
      exit 1
    fi
    first_pid=
    second_pid=
    rg -q 'Encontro expirado ou já registrado com dados diferentes' "$receipts/second"
    test "$("${pg[@]}" -c "select not exists(select 1 from chaotic_internal.duardin_scanner_encounters where encounter_id='$marker')")" = t
  }
  expect_expired_grant 'select enabled from chaotic_internal.duardin_capture_control where singleton for update;' commit
  expect_expired_grant "insert into chaotic_internal.duardin_scanner_encounters(encounter_id,owner_id,available_until)
    values('$marker','$owner',now()+interval '1 hour');" rollback
  "${pg[@]}" -c "set role service_role;
    select public.chaotic_allow_duardin_map_encounter('$marker','$owner',now()+interval '1 hour',0,0);" >/dev/null
  echo 'PASS: grants that expired behind either lock left no marker and allowed a fresh grant with the same ID.'
  attempt="select public.chaotic_begin_duardin_map_encounter('$marker',0,0)-'server_time';"
fi
if [[ "$mode" == map ]]; then
  "${pg[@]}" -c "set application_name='$first'; begin; $authenticate $attempt select pg_sleep(3); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second'; $authenticate $attempt" >"$receipts/second" &
  second_pid=$!
  wait_for_second_to_block
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  snapshot=$(head -n 1 "$receipts/first")
  [[ "$snapshot" == *'"status": "active"'* ]]
  test "$snapshot" = "$(cat "$receipts/second")"
  echo 'PASS: concurrent radar openings started one scanner and returned the same schedule and deadline.'
fi

if [[ "$mode" == pause ]]; then
  pause="update chaotic_internal.duardin_capture_control set enabled=false where singleton;"
  "${pg[@]}" -c "set application_name='$first'; begin;
    $pause select pg_sleep(5); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second'; $authenticate $attempt" >"$receipts/second" 2>&1 &
  second_pid=$!
  wait_for_second_to_block
  wait "$first_pid"
  if wait "$second_pid"; then
    echo 'Starting a new scan succeeded after a concurrent pause committed.' >&2
    exit 1
  fi
  first_pid=
  second_pid=
  rg -q 'Captura de Duardin temporariamente suspensa' "$receipts/second"
  test "$("${pg[@]}" -c "select started_at is null from chaotic_internal.duardin_scanner_encounters where encounter_id='$marker'")" = t
  echo 'PASS: a radar start waited for the concurrent pause and left its marker unstarted.'

  "${pg[@]}" -c 'update chaotic_internal.duardin_capture_control set enabled=true where singleton'
  "${pg[@]}" -c "set application_name='$first'; begin; $authenticate $attempt select pg_sleep(4); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second'; $pause" >"$receipts/second" &
  second_pid=$!
  wait_for_second_to_block
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  test "$("${pg[@]}" -c 'select enabled from chaotic_internal.duardin_capture_control where singleton')" = f
  snapshot=$(head -n 1 "$receipts/first")
  [[ "$snapshot" == *'"status": "active"'* ]]
  test "$snapshot" = "$("${pg[@]}" -c "$authenticate $attempt")"
  echo 'PASS: the pause waited for the admitted radar opening, then the scanner resumed with the same schedule and deadline.'
fi
