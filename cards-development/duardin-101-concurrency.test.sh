#!/usr/bin/env bash
# The named PostgreSQL container must be disposable, with no network and
# the full staged schema already installed in an empty database.
set -euo pipefail
if [[ $# -ne 2 ]]; then
  echo "Usage: bash $0 CONTAINER TEST_DATABASE" >&2
  exit 2
fi

container=$1
database=$2
if [[ "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$container")" != none ]]; then
  echo "Use a disposable PostgreSQL container with --network none." >&2
  exit 2
fi
pg=(docker exec -i "$container" psql -X -qAt -v ON_ERROR_STOP=1 -U postgres -d "$database")
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from public.chaotic_lobbies)')" != t ]]; then
  echo "The test database must have an empty lobby table." >&2
  exit 2
fi

fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
receipts=$(mktemp -d)
fixture_created=false
first_pid=
second_pid=
cleanup(){
  local status=$?
  if [[ -n "$first_pid" ]]; then wait "$first_pid" || true; fi
  if [[ -n "$second_pid" ]]; then wait "$second_pid" || true; fi
  if [[ "$fixture_created" == true ]]; then
    if ! "${pg[@]}" <<'SQL'
begin;
-- Spent cards remain referenced until the corresponding payment is deleted.
delete from public.chaotic_preview_3x3_attack_spends
 where lobby_id in (select lobby_id from chaotic_internal.duardin_101_concurrency_fixture);
delete from public.chaotic_lobbies
 where id in (select lobby_id from chaotic_internal.duardin_101_concurrency_fixture);
delete from auth.users where id in (
 select host_id from chaotic_internal.duardin_101_concurrency_fixture
 union all
 select guest_id from chaotic_internal.duardin_101_concurrency_fixture
);
drop table chaotic_internal.duardin_101_concurrency_fixture;
commit;
SQL
    then status=1; fi
  fi
  rm -f "$receipts/first" "$receipts/second"
  rmdir "$receipts"
  exit "$status"
}
trap cleanup EXIT

"${pg[@]}" -v acid_101_concurrency_fixture=1 -f - < "$fixture_dir/duardin-101-protection.test.sql" > /dev/null
fixture_created=true
first_session="duardin-acid-101-first-$$"
second_session="duardin-acid-101-second-$$"
auth="select set_config('request.jwt.claim.sub',host_id::text,false) from chaotic_internal.duardin_101_concurrency_fixture;"
settle="select row_to_json(public.chaotic_apply_preview_3x3_training_acid_101(lobby_id,1)) from chaotic_internal.duardin_101_concurrency_fixture;"
wait_for_session(){
  local session=$1 predicate=$2 attempt
  for attempt in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$session' and $predicate;")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  echo "Did not observe the expected concurrent state in $session." >&2
  return 1
}
"${pg[@]}" -c "set application_name='$first_session'; $auth begin; $settle select pg_sleep(6); commit;" > "$receipts/first" &
first_pid=$!
wait_for_session "$first_session" "wait_event='PgSleep'"
"${pg[@]}" -c "set application_name='$second_session'; $auth $settle" > "$receipts/second" &
second_pid=$!
wait_for_session "$second_session" "wait_event_type='Lock'"
wait "$first_pid"
wait "$second_pid"
first_pid=
second_pid=
receipt=$(sed -n '2p' "$receipts/first")
test -n "$receipt"
test "$receipt" = "$(sed -n '2p' "$receipts/second")"

state=$("${pg[@]}" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=f.lobby_id),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=f.lobby_id and catalog_attack_id='101'),
 (select count(*) from chaotic_internal.duardin_101_reflections where lobby_id=f.lobby_id and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes
   where lobby_id=f.lobby_id and winner_id is null and defeated_id is null and duardin_reflection),
 (select count(*) from public.chaotic_training_match_history where lobby_id=f.lobby_id),
 (select status from public.chaotic_match_turns where lobby_id=f.lobby_id),
 (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=f.lobby_id and actor_id=f.guest_id and position=4),
 (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=f.lobby_id and actor_id=f.host_id and position=4),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=f.lobby_id and actor_id=f.guest_id and position=4)
from chaotic_internal.duardin_101_concurrency_fixture f;
SQL
)
test "$state" = '1|1|1|1|0|finished|0|0|0'
echo "PASS: concurrent 101 settlement returned identical receipts and recorded two knockouts and one draw."
