#!/usr/bin/env bash
# Exercise targeting and each damage response in independent database sessions.
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 || ( ${3:-duardin_proteger} != duardin_proteger && ${3:-pass} != pass ) ]]; then
  echo "Usage: bash $0 CONTAINER TEST_DATABASE [duardin_proteger|pass]" >&2
  exit 2
fi
container=$1
reaction=${3:-duardin_proteger}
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

for file in duardin-1x1-viper.test.sql duardin-1x1-bomb-205.test.sql; do
  docker cp "$fixture_dir/$file" "$container:$container_dir/$file"
done
"${pg[@]}" -v bomb_205_concurrency=1 -v lobby="$lobby" -v host="$host" -v guest="$guest" \
  -f "$container_dir/duardin-1x1-bomb-205.test.sql" >/dev/null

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

race_choice(){
  local actor=$1 choice=$2 target=$3 expected=$4
  local first_session="duardin-bomb-$choice-first-$$" second_session="duardin-bomb-$choice-second-$$"
  local statement="select public.chaotic_respond_preview_1x1_bomb_205('$lobby',3,'$choice',$target);"
  local first_receipt
  "${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$actor'; set role authenticated; begin; $statement select pg_sleep(6); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first_session" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$actor'; set role authenticated; $statement" >"$receipts/second" &
  second_pid=$!
  wait_for_session "$second_session" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  first_receipt=$(head -n 1 "$receipts/first")
  test "$first_receipt" = "$(cat "$receipts/second")"
  [[ "$first_receipt" == *"\"status\": \"$expected\""* ]]
}

race_choice "$guest" target "'$host'" awaiting_choice
race_choice "$host" "$reaction" null settled

state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v reaction="$reaction" <<'SQL'
select set_config('request.jwt.claim.sub',:'host',false) as actor \gset
select
 (select count(*) from chaotic_internal.duardin_1x1_bomb_205_events where lobby_id=:'lobby'),
 (select count(*) from chaotic_internal.duardin_1x1_bomb_205_events
   where lobby_id=:'lobby' and target_confirmed and hp_before=25 and choice=:'reaction'),
 (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
   where lobby_id=:'lobby' and actor_id=:'host'),
 (select count(*) from public.chaotic_preview_hp_events where lobby_id=:'lobby'),
 (public.chaotic_get_preview_1x1_bomb_205(:'lobby')->>'winner_id' is not distinct from
   case when :'reaction'='duardin_proteger' then :'host' end),
 (public.chaotic_get_preview_1x1_bomb_205(:'lobby')->>'draw'),
 (select count(*) from chaotic_internal.duardin_1x1_outcomes where lobby_id=:'lobby'),
 (select status from public.chaotic_match_turns where lobby_id=:'lobby');
SQL
)
if [[ "$reaction" == duardin_proteger ]]; then
  test "$state" = '1|1|25|1|1|t|false|1|finished'
  echo 'PASS: concurrent Bomb 205 targeting and protection returned identical receipts, one debit and one result.'
else
  test "$state" = '1|1|0|2|1|t|true|1|finished'
  echo 'PASS: concurrent Bomb 205 targeting and refusal returned identical receipts, one lethal event and one draw.'
fi
