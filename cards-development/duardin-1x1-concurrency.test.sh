#!/usr/bin/env bash
# Run against an empty training database in a disposable --network none container.
set -euo pipefail
mode=${3:-protection}
if [[ $# -lt 2 || $# -gt 3 || ! "$mode" =~ ^(protection|reflection|viper|combined-protection|combined-reflection)$ ]]; then
  echo "Usage: bash $0 CONTAINER TEST_DATABASE [protection|reflection|viper|combined-protection|combined-reflection]" >&2
  exit 2
fi
container=$1
if [[ "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$container")" != none ]]; then
  echo "Use a disposable PostgreSQL container with --network none." >&2
  exit 2
fi
pg=(docker exec -i "$container" psql -X -qAt -v ON_ERROR_STOP=1 -U postgres -d "$2")
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from public.chaotic_lobbies)')" != t ]]; then
  echo "The test database must have an empty lobby table." >&2
  exit 2
fi

fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
ids=$("${pg[@]}" -F ' ' -c 'select gen_random_uuid(),gen_random_uuid(),gen_random_uuid()')
read -r lobby host guest <<< "$ids"
receipts=$(mktemp -d)
first_pid=
second_pid=
container_dir=
cleanup() {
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
  if [[ -n "$container_dir" ]]; then docker exec "$container" rm -rf -- "$container_dir"; fi
  rm -f "$receipts/first" "$receipts/second"
  rmdir "$receipts"
  exit "$status"
}
trap cleanup EXIT

fixture=duardin-1x1-protection.test.sql
fixture_options=(-v duardin_1x1_concurrency=1)
raw_damage=75
reflection_damage=150
if [[ "$mode" == combined-* ]]; then
  fixture=duardin-1x1-combined.test.sql
  fixture_options=(-v duardin_1x1_combined_concurrency=1)
  raw_damage=5
  reflection_damage=10
  if [[ "$mode" == combined-reflection ]]; then
    fixture_options+=(-v duardin_1x1_combined_reflection=1)
    responder=$host
    settle="select public.chaotic_respond_preview_duardin_1x1_reflection('$lobby',3,'pass');"
    expected='1|1|0|0|1|1|finished'
  else
    responder=$guest
    settle="select public.chaotic_respond_preview_duardin_1x1('$lobby',3,'duardin_proteger');"
    expected='1|1|5|1|0|0|active'
  fi
elif [[ "$mode" == reflection ]]; then
  fixture_options+=(-v duardin_1x1_reflection_concurrency=1)
  responder=$host
  settle="select public.chaotic_respond_preview_duardin_1x1_reflection('$lobby',2,'pass');"
  expected='1|1|0|0|1|1|finished'
elif [[ "$mode" == viper ]]; then
  fixture=duardin-1x1-viper.test.sql
  fixture_options=(-v viper_1x1_concurrency=1)
  responder=$guest
  raw_damage=15
  settle="select public.chaotic_respond_preview_duardin_1x1('$lobby',3,'pass');"
  expected='1|1|55|2|0|0|active'
else
  responder=$guest
  settle="select public.chaotic_respond_preview_duardin_1x1('$lobby',1,'duardin_proteger');"
  expected='1|1|70|1|0|0|active'
fi
fixture_vars=(-v lobby="$lobby" -v host="$host" -v guest="$guest")
if [[ "$mode" == combined-* ]]; then
  container_dir=$(docker exec "$container" mktemp -d)
  for file in "$fixture" duardin-1x1-viper.test.sql; do
    docker cp "$fixture_dir/$file" "$container:$container_dir/"
  done
  "${pg[@]}" "${fixture_options[@]}" "${fixture_vars[@]}" -f "$container_dir/$fixture" >/dev/null
else
  "${pg[@]}" "${fixture_options[@]}" "${fixture_vars[@]}" -f - <"$fixture_dir/$fixture" >/dev/null
fi
first_session="duardin-1x1-first-$$"
second_session="duardin-1x1-second-$$"
authenticate="set request.jwt.claim.sub='$responder'; set role authenticated;"
wait_for_session() {
  local session=$1 predicate=$2
  for _ in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$session' and $predicate;")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  echo "Did not observe the expected concurrent state in $session." >&2
  return 1
}
"${pg[@]}" -c "set application_name='$first_session'; $authenticate begin; $settle select pg_sleep(6); commit;" > "$receipts/first" &
first_pid=$!
wait_for_session "$first_session" "wait_event='PgSleep'"
"${pg[@]}" -c "set application_name='$second_session'; $authenticate $settle" > "$receipts/second" &
second_pid=$!
wait_for_session "$second_session" "wait_event_type='Lock'"
wait "$first_pid"
wait "$second_pid"
first_pid=
second_pid=
receipt=$(head -n 1 "$receipts/first")
test -n "$receipt"
test "$receipt" = "$(cat "$receipts/second")"

state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v raw_damage="$raw_damage" -v reflection_damage="$reflection_damage" <<'SQL'
select
 (select count(*) from public.chaotic_preview_hp_events where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_duardin_1x1_reactions
   where lobby_id=:'lobby' and receipt is not null and raw_damage=:'raw_damage'),
 (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=:'lobby' and actor_id=:'guest'),
 (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
   where lobby_id=:'lobby' and actor_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_1x1_reflections
   where lobby_id=:'lobby' and raw_damage=:'reflection_damage' and hp_after=0),
 (select count(*) from chaotic_internal.duardin_1x1_outcomes
   where lobby_id=:'lobby' and attacker_knocked_out and defender_knocked_out and winner_id is null),
 (select status from public.chaotic_match_turns where lobby_id=:'lobby');
SQL
)
test "$state" = "$expected"
if [[ "$mode" == viper ]]; then
  provenance=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
select
 (select count(*) from public.chaotic_preview_1x1_viper_statuses where lobby_id=:'lobby'
  and victim_id=:'guest' and source_turn=3 and source_attacker_id=:'host' and source_attack_instance_id='viper-one'),
 (select spent_points from public.chaotic_preview_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$provenance" = '1|3'
fi
if [[ "$mode" == combined-* ]]; then
  paid=$("${pg[@]}" "${fixture_vars[@]}" <<'SQL'
select
 (select count(*) from public.chaotic_preview_attack_hand where lobby_id=:'lobby' and actor_id=:'host'
  and attack_instance_id='vento-one' and spent_turn=3 and spent_reason='attack'),
 (select spent_points from public.chaotic_preview_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select count(*) from chaotic_internal.duardin_1x1_bomb_205_events where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_1x1_viper_statuses where lobby_id=:'lobby');
SQL
)
  test "$paid" = '1|1|0|0'
fi
echo "PASS: concurrent 1x1 $mode responses returned the same receipt with one settlement."
