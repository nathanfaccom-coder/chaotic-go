#!/usr/bin/env bash
# Exercise borrower and defender retries in an empty local test database.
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
delete from public.chaotic_preview_3x3_borrowed_105_plans where lobby_id=:'lobby';
delete from public.chaotic_preview_3x3_temporary_card_custody where lobby_id=:'lobby';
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
for file in duardin-113-114-integration.test.sql duardin-borrowed-105.test.sql; do
  docker cp "$fixture_dir/$file" "$container:$container_dir/$file"
done
"${pg[@]}" -v borrowed_concurrency=1 -v lobby="$lobby" -v host="$host" -v guest="$guest"   -f "$container_dir/duardin-borrowed-105.test.sql" >/dev/null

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
race(){
  local label=$1 actor=$2 statement=$3 first_session second_session receipt
  first_session="duardin-loan-$label-first-$$"
  second_session="duardin-loan-$label-second-$$"
  "${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$actor'; begin; $statement select pg_sleep(6); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first_session" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$actor'; $statement" >"$receipts/second" &
  second_pid=$!
  wait_for_session "$second_session" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  receipt=$(head -n 1 "$receipts/first")
  test -n "$receipt"
  test "$receipt" = "$(cat "$receipts/second")"
}
race defense "$guest" "select public.chaotic_preview_duardin_borrowed_105_protection('$lobby',3,'duardin_refletir');"
race settle "$host" "select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base('$lobby',3);"

state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
select set_config('request.jwt.claim.sub',:'host',false) as actor \gset
select
 (select count(*) from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=:'lobby' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_duardin_105_knockouts(:'lobby') where duardin_reflection and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby'
   and duardin_reflection and winner_id is null and defeated_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4),
 (select count(*) from public.chaotic_preview_3x3_temporary_card_custody where lobby_id=:'lobby' and custody_state='released' and released_turn=3);
SQL
)
test "$state" = '1|1|1|1|1|0|1'
echo 'PASS: concurrent borrowed choices and settlement recorded one draw and one custody return.'
