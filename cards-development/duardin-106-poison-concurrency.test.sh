#!/usr/bin/env bash
# Exercise two independent database sessions in a disposable container.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: bash $0 CONTAINER TEST_DATABASE" >&2
  exit 2
fi
container=$1
if [[ "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$container")" != none ]]; then
  echo "Use a PostgreSQL container with --network none." >&2
  exit 2
fi
pg=(docker exec -i "$container" psql -X -qAt -U postgres -d "$2" -v ON_ERROR_STOP=1)
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from public.chaotic_lobbies)')" != t ]]; then
  echo "The disposable database must have an empty lobby table." >&2
  exit 2
fi
read -r lobby host guest <<< "$("${pg[@]}" -F ' ' -c 'select gen_random_uuid(),gen_random_uuid(),gen_random_uuid()')"
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
container_dir=$(docker exec "$container" mktemp -d)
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
delete from public.chaotic_training_match_history where lobby_id=:'lobby';
delete from public.chaotic_lobbies where id=:'lobby';
delete from auth.users where id in (:'host',:'guest');
commit;
SQL
  then status=1; fi
  docker exec "$container" rm -rf -- "$container_dir"
  rm -rf -- "$receipts"
  exit "$status"
}
trap cleanup EXIT
for file in duardin-113-114-integration.test.sql duardin-106-poison-turn.test.sql; do
  docker cp "$fixture_dir/$file" "$container:$container_dir/$file"
done
"${pg[@]}" -v tick_concurrency=1 -v lobby="$lobby" -v host="$host" -v guest="$guest"   -f "$container_dir/duardin-106-poison-turn.test.sql" >/dev/null

wait_for_session(){
  local session=$1 predicate=$2
  for _ in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$session' and $predicate")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  echo "Expected concurrent state in $session." >&2
  return 1
}

race_tick(){
  local turn=$1 choice=$2 first_session second_session
  first_session="duardin-viper-$turn-first-$$"
  second_session="duardin-viper-$turn-second-$$"
  local statement="select row_to_json(public.chaotic_pass_turn_with_duardin_106('$lobby',$turn,'{\"4\":\"$choice\"}'));"
  "${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$guest'; begin; $statement select pg_sleep(6); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first_session" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$guest'; $statement" >"$receipts/second" &
  second_pid=$!
  wait_for_session "$second_session" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  local first_receipt
  first_receipt=$(head -n 1 "$receipts/first")
  test -n "$first_receipt"
  test "$first_receipt" = "$(cat "$receipts/second")"
}

race_tick 2 duardin_proteger
"${pg[@]}" -c "set request.jwt.claim.sub='$host'; select public.chaotic_pass_turn('$lobby',3);" >/dev/null
race_tick 4 pass

state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=:'lobby'),
 (select count(*) from chaotic_internal.duardin_106_poison_ticks
   where lobby_id=:'lobby' and turn_no=2 and hp_before=5 and hp_after=5 and protected),
 (select count(*) from chaotic_internal.duardin_106_poison_ticks
   where lobby_id=:'lobby' and turn_no=4 and hp_before=5 and hp_after=0 and not protected),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes
   where lobby_id=:'lobby' and decided_turn=4 and viper_source_turn=1 and winner_id=:'host' and defeated_id=:'guest'),
 (select count(*) from public.chaotic_training_match_history where lobby_id=:'lobby'),
 (select status from public.chaotic_match_turns where lobby_id=:'lobby');
SQL
)
test "$state" = '2|1|1|1|1|1|finished'
echo 'PASS: concurrent protected and lethal Viper turns returned identical receipts, one token debit and one victory.'
