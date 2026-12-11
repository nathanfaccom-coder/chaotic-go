#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 2 || "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK TEST_DATABASE" >&2
  exit 2
fi

container=$1
pg=(docker exec -i "$container" psql -X -qAt -U postgres -d "$2" -v ON_ERROR_STOP=1)
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from public.chaotic_lobbies)')" != t ]]; then
  echo "Use a disposable database with an empty lobby table." >&2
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
-- The original spend holds a NO ACTION reference to the dealt card.
delete from public.chaotic_preview_3x3_attack_spends where lobby_id=:'lobby';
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

for file in duardin-113-114-integration.test.sql duardin-3x3-bomb-205.test.sql; do
  docker cp "$fixture_dir/$file" "$container:$container_dir/$file"
done
"${pg[@]}" -v bomb_205_3x3_concurrency=1 -v lobby="$lobby" -v host="$host" -v guest="$guest" \
  -f "$container_dir/duardin-3x3-bomb-205.test.sql" >/dev/null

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

first_session="duardin-3x3-bomb-first-$$"
second_session="duardin-3x3-bomb-second-$$"
statement="select public.chaotic_reserve_preview_3x3_bomb_205('$lobby',1,'gear-205');"
"${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$guest'; set role authenticated; begin; $statement select pg_sleep(5); commit;" >"$receipts/first" &
first_pid=$!
wait_for_session "$first_session" "wait_event='PgSleep'"
"${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$guest'; set role authenticated; $statement" >"$receipts/second" &
second_pid=$!
wait_for_session "$second_session" "wait_event_type='Lock'"
wait "$first_pid"
wait "$second_pid"
first_pid=
second_pid=

receipt=$(head -n 1 "$receipts/first")
[[ "$receipt" == *'"status": "reserved"'* ]]
test "$receipt" = "$(cat "$receipts/second")"

state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reservations where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_3x3_private_equipment_checks where lobby_id=:'lobby'),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=:'lobby' and actor_id=:'guest' and position=4),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby');
SQL
)
test "$state" = '1|1|1|5|0'
echo 'PASS: concurrent Bomb 205 reservations returned identical receipts with one original equipment check and one reservation.'
