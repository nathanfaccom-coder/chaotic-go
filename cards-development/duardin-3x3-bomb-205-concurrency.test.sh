#!/usr/bin/env bash
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK TEST_DATABASE [reservation|viper|blast-pass|blast-protect|poison|reflection|vento|borrowed|borrowed-reflection|acid|fire|vine|sonar|hands-111|hands-112|fallen-113|fallen-114|hand-108|hand-109|hand-115]" >&2
  exit 2
fi

container=$1
mode=${3:-reservation}
blast_reaction=pass
case "$mode" in
  reservation) fixture=duardin-3x3-bomb-205.test.sql; flag=bomb_205_3x3_concurrency ;;
  viper) fixture=duardin-3x3-bomb-205-viper.test.sql; flag=bomb_viper_concurrency ;;
  poison) fixture=duardin-3x3-bomb-205-poison.test.sql; flag=bomb_poison_concurrency ;;
  reflection) fixture=duardin-3x3-bomb-205-reflection.test.sql; flag=bomb_reflection_concurrency ;;
  borrowed) fixture=duardin-3x3-bomb-205-borrowed.test.sql; flag=bomb_borrowed_concurrency ;;
  borrowed-reflection) fixture=duardin-3x3-bomb-205-borrowed-reflection.test.sql; flag=bomb_borrowed_reflection_concurrency ;;
  hands-111|hands-112) fixture=duardin-3x3-bomb-205-hands.test.sql; flag=bomb_hands_concurrency ;;
  fallen-113|fallen-114) fixture=duardin-3x3-bomb-205-fallen.test.sql; flag=bomb_fallen_bomb_concurrency ;;
  hand-108|hand-109|hand-115) fixture=duardin-3x3-bomb-205-hand-effects.test.sql; flag=bomb_hand_effect_concurrency ;;
  sonar) fixture=duardin-3x3-bomb-205-sonar.test.sql; flag=bomb_sonar_concurrency ;;
  vine) fixture=duardin-3x3-bomb-205-vine.test.sql; flag=bomb_vine_concurrency ;;
  fire) fixture=duardin-3x3-bomb-205-fire.test.sql; flag=bomb_fire_concurrency ;;
  acid) fixture=duardin-3x3-bomb-205-acid.test.sql; flag=bomb_acid_concurrency ;;
  vento) fixture=duardin-3x3-bomb-205-vento.test.sql; flag=bomb_vento_concurrency ;;
  blast-pass|blast-protect)
    fixture=duardin-3x3-bomb-205-blast.test.sql
    flag=bomb_blast_concurrency
    if [[ "$mode" == blast-protect ]]; then blast_reaction=duardin_proteger; fi ;;
  *) echo "Unknown fixture: $mode" >&2; exit 2 ;;
esac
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
if [[ "$mode" != reservation ]]; then
  docker cp "$fixture_dir/duardin-3x3-bomb-205-viper.test.sql" "$container:$container_dir/"
fi
if [[ "$mode" != reservation && "$mode" != viper ]]; then
  docker cp "$fixture_dir/$fixture" "$container:$container_dir/"
fi
if [[ "$mode" == borrowed-reflection ]]; then
  docker cp "$fixture_dir/duardin-3x3-bomb-205-borrowed.test.sql" "$container:$container_dir/"
fi
if [[ "$mode" == fire || "$mode" == vine || "$mode" == sonar || "$mode" == hands-* || "$mode" == fallen-* || "$mode" == hand-* ]]; then
  docker cp "$fixture_dir/duardin-3x3-bomb-205-acid.test.sql" "$container:$container_dir/"
fi
fixture_vars=()
if [[ "$mode" == hands-* || "$mode" == fallen-* ]]; then fixture_vars=(-v "attack_id=${mode#*-}"); fi
if [[ "$mode" == hand-* ]]; then fixture_vars=(-v "attack_id=${mode#*-}" -v hold_defense=false); fi
"${pg[@]}" "${fixture_vars[@]}" -v "$flag=1" -v lobby="$lobby" -v host="$host" -v guest="$guest" \
  -v blast_reaction="$blast_reaction" -f "$container_dir/$fixture" >/dev/null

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
  local actor=$1 statement=$2 expected=$3
  local first_session="duardin-3x3-bomb-first-$$" second_session="duardin-3x3-bomb-second-$$" receipt
  "${pg[@]}" -c "set application_name='$first_session'; set request.jwt.claim.sub='$actor'; set role authenticated; begin; $statement select pg_sleep(5); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first_session" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_session'; set request.jwt.claim.sub='$actor'; set role authenticated; $statement" >"$receipts/second" &
  second_pid=$!
  wait_for_session "$second_session" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
  receipt=$(head -n 1 "$receipts/first")
  [[ "$receipt" == *"$expected"* ]]
  test "$receipt" = "$(cat "$receipts/second")"
}

if [[ "$mode" == hand-* ]]; then
  attack_id=${mode#hand-}
  case "$attack_id" in
    108) rpc=chaotic_apply_preview_3x3_training_speed_108; host_hand=3; guest_hand=2; discarded=0 ;;
    109) rpc=chaotic_apply_preview_3x3_training_tornado_109; host_hand=2; guest_hand=2; discarded=0 ;;
    115) rpc=chaotic_apply_preview_3x3_training_sopro_115; host_hand=2; guest_hand=1; discarded=1 ;;
  esac
  race "$host" "select row_to_json(public.$rpc('$lobby',7));" '"damage_dealt":0'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" -v attack_id="$attack_id" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=:'lobby' and turn_no=7
    and catalog_attack_id=:'attack_id' and hp_before=hp_after and effects_fully_resolved),
 (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=:'lobby' and actor_id=:'host' and card_state='hand'),
 (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=:'lobby' and actor_id=:'guest' and card_state='hand'),
 (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=:'lobby' and actor_id=:'guest' and spent_reason='discard'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = "1|$host_hand|$guest_hand|$discarded|0|3"
  echo "PASS: concurrent $attack_id calls returned the same zero-damage receipt with one private hand effect."
  exit
fi

if [[ "$mode" == fallen-* ]]; then
  attack_id=${mode#fallen-}
  race "$guest" "select public.chaotic_preview_duardin_fallen_allies_protection('$lobby',7,'pass');" '"choice": "pass"'
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_fallen_allies('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" -v attack_id="$attack_id" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events e
    join chaotic_internal.duardin_fallen_allies_intents i using(lobby_id,turn_no)
    where e.lobby_id=:'lobby' and e.turn_no=7 and e.catalog_attack_id=:'attack_id' and e.hp_after=0
      and e.defeated_allies_count=2 and e.bonus_damage=10 and i.settled and i.choice='pass'),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and turn_no=7 and catalog_attack_id=:'attack_id' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and evidence_damage_turn=7 and owner_id=:'guest' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby'
    and winner_id is null and defeated_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  spent=3
  if [[ "$attack_id" == 114 ]]; then spent=5; fi
  test "$state" = "1|1|1|1|$spent"
  echo "PASS: concurrent $attack_id defense, damage and Bomb returned identical receipts and kept the recorded count of fallen allies."
  exit
fi

if [[ "$mode" == hands-* ]]; then
  attack_id=${mode#hands-}
  race "$guest" "select public.chaotic_preview_duardin_attack_lock_protection('$lobby',7,'pass');" '"choice": "pass"'
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_attack_lock('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" -v attack_id="$attack_id" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events e
    join chaotic_internal.duardin_attack_lock_intents i using(lobby_id,turn_no)
    where e.lobby_id=:'lobby' and e.turn_no=7 and e.catalog_attack_id=:'attack_id'
      and e.hp_after=0 and i.settled and i.choice='pass'
      and chaotic_internal.duardin_attack_lock_has_effect(e)),
 (select count(*) from public.chaotic_preview_3x3_training_attack_locks where lobby_id=:'lobby' and inflicted_turn=7
    and catalog_attack_id=:'attack_id' and defender_id=:'guest' and not blocks_draw),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and turn_no=7 and catalog_attack_id=:'attack_id' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and evidence_damage_turn=7 and owner_id=:'guest' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  spent=4
  if [[ "$attack_id" == 111 ]]; then spent=6; fi
  test "$state" = "1|1|1|1|1|$spent"
  echo "PASS: concurrent $attack_id defense, damage and Bomb returned identical receipts with one attack lock, knockout and draw."
  exit
fi

if [[ "$mode" == sonar ]]; then
  race "$guest" "select public.chaotic_preview_duardin_110_protection('$lobby',7,'pass');" '"choice": "pass"'
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_sonar_110('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',5,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"hp_after": 15'
  race "$host" "select public.chaotic_resolve_preview_3x3_sonar_search('$lobby',7,3,false);" '"searched_card_slot": 3'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=:'lobby' and turn_no=7
    and catalog_attack_id='110' and hp_after=0 and effects_fully_resolved),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby' and turn_no=7
    and catalog_attack_id='110' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and evidence_damage_turn=7
    and owner_id=:'guest' and hp_after=15),
 (select count(*) from public.chaotic_preview_3x3_sonar_search_events where lobby_id=:'lobby' and turn_no=7
    and actor_id=:'host' and searched_card_slot=3 and search_succeeded),
 (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=:'lobby' and actor_id=:'host'
    and card_slot=3 and card_state='hand' and not original_card_consumed),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby'),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = '1|1|1|1|1|0|5'
  echo 'PASS: concurrent SONAR defense, strike, Bomb and private search returned identical receipts and moved the card only once.'
  exit
fi

if [[ "$mode" == vine ]]; then
  race "$guest" "select public.chaotic_preview_duardin_107_protection('$lobby',7,'pass');" '"choice": "pass"'
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_vine_107('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events e
    join chaotic_internal.duardin_107_intents i using(lobby_id,turn_no)
    where e.lobby_id=:'lobby' and e.turn_no=7 and e.catalog_attack_id='107' and e.hp_after=0
      and e.elemental_bonus_damage=5 and i.settled and i.choice='pass'),
 (select count(*) from public.chaotic_preview_3x3_training_attack_locks where lobby_id=:'lobby' and inflicted_turn=7
    and catalog_attack_id='107' and defender_id=:'guest' and blocked_turn_count=1 and last_blocked_turn=8 and blocks_draw),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and turn_no=7 and catalog_attack_id='107' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and evidence_damage_turn=7 and owner_id=:'guest' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = '1|1|1|1|1|4'
  echo 'PASS: concurrent Vine 107, defense and Bomb requests returned identical receipts with one lock, knockout, blast and draw.'
  exit
fi

if [[ "$mode" == fire ]]; then
  race "$guest" "select public.chaotic_preview_duardin_104_protection('$lobby',7);" '"fire_die_roll":'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_preview_duardin_104_protection('$lobby',7,'pass');" >/dev/null
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_fire_104('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events e
    join chaotic_internal.duardin_104_intents i using(lobby_id,turn_no)
    where e.lobby_id=:'lobby' and e.turn_no=7 and e.catalog_attack_id='104' and e.hp_after=0
      and i.settled and i.fire_die_roll=e.fire_die_roll and e.base_damage=5*i.fire_die_roll),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and turn_no=7 and catalog_attack_id='104' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and evidence_damage_turn=7 and owner_id=:'guest' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = '1|1|1|1|5'
  echo 'PASS: concurrent Fire 104 roll, strike and Bomb requests returned identical receipts with one die, knockout, blast and draw.'
  exit
fi

if [[ "$mode" == acid ]]; then
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_acid_101('$lobby',7));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',7,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',7,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=:'lobby' and turn_no=7
    and catalog_attack_id='101' and hp_after=0 and base_damage=10),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and turn_no=7 and catalog_attack_id='101' and defender_id=:'guest'),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and evidence_damage_turn=7 and owner_id=:'guest' and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = '1|1|1|1|6'
  echo 'PASS: concurrent Acid 101 and Bomb responses returned identical receipts with one knockout, blast and draw.'
  exit
fi

if [[ "$mode" == borrowed-reflection ]]; then
  race "$host" "select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base('$lobby',3);" '"reflected_damage": 10'
  "${pg[@]}" -c "set request.jwt.claim.sub='$host'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',3,'$guest',4,1);" >/dev/null
  race "$guest" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',3,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=:'lobby' and turn_no=3 and hp_after=20),
 (select count(*) from chaotic_internal.duardin_3x3_reflection_events where lobby_id=:'lobby' and turn_no=3 and hp_after=0),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=:'lobby'
    and turn_no=3 and owner_id=:'host' and borrowed_custody_id is not null),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and reflection_origin and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4);
SQL
)
  test "$state" = '1|1|1|1|1|4|0'
  echo 'PASS: concurrent reflected borrowed hit and Bomb responses returned identical receipts with one reflection, blast and draw.'
  exit
fi

if [[ "$mode" == borrowed ]]; then
  race "$guest" "select public.chaotic_preview_duardin_borrowed_105_protection('$lobby',3,'pass');" '"choice": "pass"'
  race "$host" "select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base('$lobby',3);" '"borrowed_card_returned": true'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',3,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',3,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=:'lobby' and turn_no=3 and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=:'lobby' and defender_id=:'guest' and turn_no=3),
 (select count(*) from public.chaotic_preview_3x3_temporary_card_custody where lobby_id=:'lobby' and source_actor_id=:'guest'
    and custody_state='released' and released_turn=3),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and borrowed_custody_id is not null and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=:'lobby' and turn_no=3),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select count(*) from chaotic_internal.duardin_borrowed_105_reactions where lobby_id=:'lobby' and turn_no=3 and choice='pass' and settled),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4);
SQL
)
  test "$state" = '1|1|1|1|1|0|4|1|2'
  echo 'PASS: concurrent borrowed 105 decline, settlement and Bomb returned identical receipts with one payment, return, knockout, blast and draw.'
  exit
fi

if [[ "$mode" == vento ]]; then
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_base_105('$lobby',3));" '"hp_after":0'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',3,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',3,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=:'lobby' and owner_id=:'guest'),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'
    and defender_id=:'guest' and turn_no=3 and catalog_attack_id='105' and hp_before=5),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby'
    and owner_id=:'guest' and not reflection_origin and revealed_turn=1 and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host');
SQL
)
  test "$state" = '1|1|1|1|4'
  echo 'PASS: concurrent Vento Forte against a revealed Bomb returned one native knockout, one blast and one draw.'
  exit
fi

if [[ "$mode" == reflection ]]; then
  race "$guest" "select row_to_json(public.chaotic_apply_preview_3x3_training_base_105('$lobby',2));" '"hp_after":10'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',2,'$host',4,1);" >/dev/null
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',2,1,'pass');" '"draw": true'
  state=$("${pg[@]}" -v lobby="$lobby" -v guest="$guest" -v host="$host" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=:'lobby'
    and owner_id=:'guest' and turn_no=2 and raw_damage=5),
 (select count(*) from chaotic_internal.duardin_3x3_reflection_events where lobby_id=:'lobby' and turn_no=2 and hp_after=0),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and reflection_origin and hp_after=0),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and winner_id is null),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'host' and position=4);
SQL
)
  test "$state" = '1|1|1|1|0'
  echo 'PASS: concurrent reflected Vento Forte and Bomb responses returned identical receipts with one reflection, blast and draw.'
  exit
fi

if [[ "$mode" == poison ]]; then
  race "$guest" "select row_to_json(public.chaotic_pass_turn_with_duardin_106('$lobby',2,'{\"4\":\"pass\"}'));" '"turn_no":2'
  "${pg[@]}" -c "set request.jwt.claim.sub='$guest'; set role authenticated; select public.chaotic_target_preview_3x3_bomb_205('$lobby',2,'$host',4,1); select public.chaotic_respond_preview_3x3_bomb_205('$lobby',2,1,'pass');" >/dev/null
  race "$guest" "select row_to_json(public.chaotic_continue_preview_3x3_bomb_205_turn('$lobby',2));" '"turn_no":3'
  state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=:'lobby' and turn_no=2 and hp_after=0),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and turn_no=2
   and poison_source_turn=1 and resolution_choice='pass'),
 (select count(*) from public.chaotic_match_events where lobby_id=:'lobby' and turn_no=3 and event_type='pass'),
 (select current_player=:'host' from public.chaotic_match_turns where lobby_id=:'lobby' and turn_no=3);
SQL
)
  test "$state" = '1|1|1|t'
  echo 'PASS: concurrent poison and resumed passes each returned identical receipts, one lethal tick and one turn advance.'
  exit
fi

if [[ "$mode" == blast-* ]]; then
  race "$host" "select public.chaotic_respond_preview_3x3_bomb_205('$lobby',1,1,'$blast_reaction');" '"status": "settled"'
  state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and resolution_choice is not null),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby' and bomb_205_blast_no=1),
 (select winner_id is null from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby'),
 (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=:'lobby' and actor_id=:'host' and position=4),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'host' and position=4);
SQL
)
  if [[ "$mode" == blast-protect ]]; then
    test "$state" = '1|1|f|25|1'
  else
    test "$state" = '1|1|t|0|2'
  fi
  echo "PASS: concurrent Bomb 205 $blast_reaction returned identical receipts and one terminal result."
  exit
fi

if [[ "$mode" == viper ]]; then
  race "$guest" "select public.chaotic_preview_duardin_fallen_allies_protection('$lobby',1,'pass');" '"choice": "pass"'
  race "$host" "select row_to_json(public.chaotic_apply_preview_3x3_training_fallen_allies('$lobby',1));" '"hp_before":10'
  race "$guest" "select public.chaotic_target_preview_3x3_bomb_205('$lobby',1,'$host',5);" '"status": "target_selected"'
  state=$("${pg[@]}" -v lobby="$lobby" -v host="$host" -v guest="$guest" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=:'lobby'),
 (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=:'lobby'),
 (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=:'lobby' and actor_id=:'host'),
 (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=:'lobby' and actor_id=:'guest' and position=4),
 (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=:'lobby' and target_id=:'host' and target_slot=5),
 (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=:'lobby'),
 (select count(*) from chaotic_internal.duardin_fallen_allies_intents where lobby_id=:'lobby' and turn_no=1 and choice='pass' and settled),
 (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=:'lobby' and actor_id=:'guest' and position=4);
SQL
)
  test "$state" = '1|1|1|3|0|1|0|1|2'
  echo 'PASS: concurrent Viper decline, settlement and Bomb targeting returned identical receipts with one bonus, one knockout and one target.'
  exit
fi

race "$guest" "select public.chaotic_reserve_preview_3x3_bomb_205('$lobby',1,'gear-205');" '"status": "reserved"'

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
