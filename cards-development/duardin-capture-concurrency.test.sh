#!/usr/bin/env bash
# Run after the Duardin capture migration in an empty, network-disabled test database.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || "${3:-album}" != album || "$(docker inspect --format '{{.HostConfig.NetworkMode}}' "$1")" != none ]]; then
  echo "Usage: bash $0 POSTGRES_CONTAINER_WITHOUT_NETWORK TEST_DATABASE [album]" >&2
  exit 2
fi
pg=(docker exec -i "$1" psql -X -qAt -U postgres -d "$2" -v ON_ERROR_STOP=1)
if [[ "$("${pg[@]}" -c 'select not exists(select 1 from auth.users)')" != t ]]; then
  echo "Use a disposable database with an empty user table." >&2
  exit 2
fi
ids=$("${pg[@]}" -c "select gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),now()+interval '1 hour'")
IFS='|' read -r owner first_capture second_capture third_capture expiry <<< "$ids"
fixture_dir=$(cd -- "$(dirname -- "$0")" && pwd)
receipts=$(mktemp -d)
first_pid=
second_pid=
cleanup(){
  local status=$?
  if [[ -n "$first_pid" ]]; then wait "$first_pid" || true; fi
  if [[ -n "$second_pid" ]]; then wait "$second_pid" || true; fi
  if ! "${pg[@]}" -v owner="$owner" <<'SQL'
delete from auth.users where id=:'owner';
SQL
  then status=1; fi
  rm -rf -- "$receipts"
  exit "$status"
}
trap cleanup EXIT
"${pg[@]}" -v duardin_capture_race=1 -v owner="$owner" <"$fixture_dir/duardin-capture.test.sql"

wait_for_session(){
  local name=$1 predicate=$2
  for _ in {1..30}; do
    if [[ "$("${pg[@]}" -c "select count(*) from pg_stat_activity where application_name='$name' and $predicate")" == 1 ]]; then
      return
    fi
    sleep 0.1
  done
  echo "Expected concurrent state in $name." >&2
  return 1
}

race(){
  local role=$1 first=$2 second=$3
  local first_name="duardin-capture-first-$$" second_name="duardin-capture-second-$$"
  local session="set request.jwt.claim.sub='$owner'; set role $role;"
  "${pg[@]}" -c "set application_name='$first_name'; $session begin; $first select pg_sleep(5); commit;" >"$receipts/first" &
  first_pid=$!
  wait_for_session "$first_name" "wait_event='PgSleep'"
  "${pg[@]}" -c "set application_name='$second_name'; $session $second" >"$receipts/second" &
  second_pid=$!
  wait_for_session "$second_name" "wait_event_type='Lock'"
  wait "$first_pid"
  wait "$second_pid"
  first_pid=
  second_pid=
}

issue="select public.chaotic_authorize_duardin_capture('$first_capture','$owner','$expiry');"
race service_role "$issue" "$issue"
test "$(head -n 1 "$receipts/first")" = "$first_capture"
test "$(cat "$receipts/second")" = "$first_capture"

store="select public.chaotic_claim_duardin_capture('$first_capture');"
race authenticated "$store" "$store"
test "$(head -n 1 "$receipts/first")" = "$(cat "$receipts/second")"

"${pg[@]}" -c "set role service_role;
 select public.chaotic_authorize_duardin_capture('$second_capture','$owner','$expiry');
 select public.chaotic_authorize_duardin_capture('$third_capture','$owner','$expiry');" >/dev/null
race authenticated "select public.chaotic_claim_duardin_capture('$second_capture');" \
  "select public.chaotic_claim_duardin_capture('$third_capture');"
rg -Fq "$second_capture" "$receipts/first"
rg -Fq "$third_capture" "$receipts/second"

state=$("${pg[@]}" -v owner="$owner" <<'SQL'
select
 (select count(*) from chaotic_internal.duardin_capture_receipts where owner_id=:'owner' and claimed_at is not null),
 (select count(*) from public.chaotic_game_nodes n cross join lateral jsonb_each(n.data) entry
  join chaotic_internal.duardin_capture_receipts r
   on r.owner_id=n.user_id and entry.key='duardin-'||r.instance_id::text and entry.value->'stats'=r.dna
  where n.user_id=:'owner' and n.node_path='album'),
 (select data->'legacy'='{"id":"legacy","nome":"Johnes"}'::jsonb
  from public.chaotic_game_nodes where user_id=:'owner' and node_path='album');
SQL
)
test "$state" = '3|3|t'
echo 'PASS: concurrent authorization and claim replays agreed, and two different captures preserved the same album.'

if [[ "${3:-}" == album ]]; then
  ids=$("${pg[@]}" -c 'select gen_random_uuid(),gen_random_uuid()')
  IFS='|' read -r claim_first legacy_first <<< "$ids"
  "${pg[@]}" -c "set role service_role;
   select public.chaotic_authorize_duardin_capture('$claim_first','$owner','$expiry');
   select public.chaotic_authorize_duardin_capture('$legacy_first','$owner','$expiry');" >/dev/null
  where_album="where user_id='$owner' and node_path='album'"
  legacy="update public.chaotic_game_nodes set data='[{\"id\":105,\"favorito\":true}]' $where_album;"
  race authenticated "select public.chaotic_claim_duardin_capture('$claim_first');" "$legacy"
  race authenticated "$legacy" "select public.chaotic_claim_duardin_capture('$legacy_first');"
  state=$("${pg[@]}" -c "select data @> '[{\"id\":105,\"favorito\":true}]', jsonb_array_length(data)
   from public.chaotic_game_nodes $where_album;")
  test "$state" = 't|6'
  echo 'PASS: a stale album save and a capture preserved both changes with either transaction first.'

  instance=$("${pg[@]}" -c "select 'duardin-'||instance_id from chaotic_internal.duardin_capture_receipts where capture_id='$claim_first';")
  stale=$("${pg[@]}" -c "select quote_literal(data::text) from public.chaotic_game_nodes $where_album;")
  race authenticated "select public.chaotic_discard_duardin('$instance');" \
    "update public.chaotic_game_nodes set data=$stale $where_album;"
  state=$("${pg[@]}" -c "select jsonb_array_length(data), data @> jsonb_build_array(jsonb_build_object('id','$instance'))
   from public.chaotic_game_nodes $where_album;")
  test "$state" = '5|f'
  echo 'PASS: a concurrent stale album did not restore an explicitly discarded capture.'
fi
