#!/usr/bin/env bash
# Use a disposable PostgreSQL container with --network none and the pilot installed.
set -euo pipefail
if [[ $# -ne 2 ]]; then
  echo "Usage: bash $0 CONTAINER TEST_DATABASE" >&2
  exit 2
fi
container=$1
if [[ "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$container")" != none ]]; then
  echo "The PostgreSQL container must have --network none." >&2
  exit 2
fi
pg=(docker exec -i "$container" psql -X -qAt -v ON_ERROR_STOP=1 -U postgres -d "$2")
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from public.chaotic_lobbies)')" != t ]]; then
  echo "The disposable database must have an empty lobby table." >&2
  exit 2
fi

ids=$("${pg[@]}" -F ' ' -c 'select gen_random_uuid(),gen_random_uuid(),gen_random_uuid()')
read -r lobby host guest <<< "$ids"
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
receipts=$(mktemp -d)
first_pid=
second_pid=
cleanup(){
  local status=$?
  if [[ -n "$first_pid" ]]; then wait "$first_pid" || true; fi
  if [[ -n "$second_pid" ]]; then wait "$second_pid" || true; fi
  if ! "${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
begin;
delete from public.chaotic_preview_3x3_attack_spends where lobby_id=:'lobby';
delete from public.chaotic_lobbies where id=:'lobby';
delete from auth.users where id in (:'host',:'guest');
commit;
SQL
  then status=1; fi
  rm -f "$receipts/first" "$receipts/second"
  rmdir "$receipts"
  exit "$status"
}
trap cleanup EXIT

"${pg[@]}" -v sonar_110_concurrency=1 -v lobby="$lobby" -v host="$host" -v guest="$guest" -f - \
  < "$fixture_dir/duardin-110-integration.test.sql" > /dev/null
wait_for_session(){
  local session=$1 predicate=$2
  for _ in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$session' and $predicate")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  echo "Did not observe the expected concurrent state in $session." >&2
  return 1
}
race(){
  local label=$1 actor=$2 statement=$3 first_session second_session
  first_session="duardin-110-$label-first-$$"
  second_session="duardin-110-$label-second-$$"
  "${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$actor'; begin; $statement select pg_sleep(6); commit;" > "$receipts/first" &
  first_pid=$!
  wait_for_session "$first_session" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$actor'; $statement" > "$receipts/second" &
  second_pid=$!
  wait_for_session "$second_session" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  first_receipt=$(head -n 1 "$receipts/first")
  test -n "$first_receipt"
  test "$first_receipt" = "$(cat "$receipts/second")"
}
race choice "$guest" "select public.chaotic_preview_duardin_110_protection('$lobby',1,'duardin_refletir');"
race settle "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_sonar_110('$lobby',1));"

state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_110_intents i
    join public.chaotic_preview_3x3_training_damage_events e using(lobby_id,turn_no)
    where i.lobby_id=:'lobby' and i.raw_damage=e.base_damage+e.elemental_bonus_damage and i.settled),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby' and catalog_attack_id='110'),
 (select count(*) from chaotic_internal.duardin_110_reflections where lobby_id=:'lobby' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes
   where lobby_id=:'lobby' and winner_id is null and defeated_id is null and duardin_reflection),
 (select count(*) from public.chaotic_training_match_history where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_3x3_sonar_search_events where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_3x3_attack_spends where lobby_id=:'lobby'
   and resolution_status='training_elemental_sonar_110_search_closed_terminal'),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4),
 (select status from public.chaotic_match_turns where lobby_id=:'lobby');
SQL
)
test "$state" = '1|1|1|1|0|0|1|0|finished'
echo "PASS: concurrent 110 choices and settlement produced one reflection and one draw, closing search without moving a card."
