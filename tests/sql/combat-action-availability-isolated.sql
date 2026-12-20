\set ON_ERROR_STOP on
-- Run ONLY against the disposable CI PostgreSQL database, never production.
begin;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create table public.chaotic_match_turns (lobby_id uuid primary key, host_id uuid, guest_id uuid, current_player uuid, turn_no integer, status text);
create table public.chaotic_lobbies (id uuid primary key, host_id uuid, guest_id uuid, mode text, status text, expires_at timestamptz);
create table public.chaotic_combat_declarations (lobby_id uuid, actor_id uuid, kind text, turn_no integer);
create table public.chaotic_game_nodes (user_id uuid, node_path text);
grant usage on schema auth, public to authenticated;
grant execute on function auth.uid() to authenticated;
grant select on public.chaotic_match_turns, public.chaotic_lobbies, public.chaotic_combat_declarations, public.chaotic_game_nodes to authenticated;
alter table public.chaotic_match_turns enable row level security;
alter table public.chaotic_lobbies enable row level security;
alter table public.chaotic_game_nodes enable row level security;
alter table public.chaotic_combat_declarations enable row level security;
create policy match_participant on public.chaotic_match_turns for select to authenticated using (auth.uid() in (host_id, guest_id));
create policy lobby_participant on public.chaotic_lobbies for select to authenticated using (auth.uid() in (host_id, guest_id));
create policy own_decks on public.chaotic_game_nodes for select to authenticated using (user_id=auth.uid());
create policy match_declarations on public.chaotic_combat_declarations for select to authenticated using (exists(select 1 from public.chaotic_match_turns m where m.lobby_id=chaotic_combat_declarations.lobby_id));
\ir ../../supabase/migrations/20261120140500_combat_action_availability.sql
insert into public.chaotic_match_turns values ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001',1,'active');
insert into public.chaotic_lobbies values ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','1x1','ready',now()+interval '1 hour');
insert into public.chaotic_game_nodes values ('00000000-0000-4000-8000-000000000002','decks/1x1_slot_3');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[]'::jsonb then raise exception 'Empty host deck or guest slot leaked: %',r; end if;
end $$;
reset role;
insert into public.chaotic_game_nodes values ('00000000-0000-4000-8000-000000000001','decks/1x1_slot_2');
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'true'::jsonb or r->'available_deck_slots' is distinct from '[2]'::jsonb then raise exception 'Host slot unavailable: %',r; end if;
end $$;
reset role;
-- A deck for a different combat mode must not unlock this lobby.
update public.chaotic_game_nodes set node_path='decks/3x3_slot_2' where user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[]'::jsonb then raise exception 'Wrong-mode deck unlocked creature: %',r; end if;
end $$;
reset role;
update public.chaotic_game_nodes set node_path='decks/1x1_2' where user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'true'::jsonb or r->'available_deck_slots' is distinct from '[2]'::jsonb then raise exception 'Legacy own slot unavailable: %',r; end if;
end $$;
reset role;
-- A ready lobby must still be unexpired, and the turn must be within the supported range.
update public.chaotic_lobbies set expires_at=now()-interval '1 second';
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Expired lobby unlocked action: %',r; end if;
end $$;
reset role;
update public.chaotic_lobbies set expires_at=now()+interval '1 hour';
update public.chaotic_match_turns set turn_no=121;
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Out-of-range turn unlocked action: %',r; end if;
end $$;
reset role;
update public.chaotic_match_turns set turn_no=1;
insert into public.chaotic_combat_declarations values ('00000000-0000-4000-8000-000000000010','00000000-0000-4000-8000-000000000001','creature',1);
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Second action in same turn allowed: %',r; end if;
end $$;
reset role;
update public.chaotic_match_turns set turn_no=3;
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Attack unavailable on subsequent turn: %',r; end if;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[3]'::jsonb then raise exception 'Guest wrong turn or slot: %',r; end if;
end $$;
-- Switch the turn to the guest: only their own slots may unlock a declaration.
reset role;
update public.chaotic_match_turns set current_player='00000000-0000-4000-8000-000000000002';
insert into public.chaotic_game_nodes values ('00000000-0000-4000-8000-000000000002','decks/1x1_3');
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'true'::jsonb or r->'available_deck_slots' is distinct from '[3]'::jsonb then raise exception 'Guest own slot unavailable or duplicate alias leaked: %',r; end if;
end $$;
reset role;
delete from public.chaotic_game_nodes where user_id='00000000-0000-4000-8000-000000000002';
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[]'::jsonb then raise exception 'Guest without slots unlocked by host deck: %',r; end if;
end $$;
-- Exercise both larger modes with the guest on turn and only a host deck initially.
reset role;
do $modes$
declare m text; r jsonb;
begin
  foreach m in array array['3x3','6x6'] loop
    update public.chaotic_lobbies set mode=m;
    insert into public.chaotic_game_nodes values ('00000000-0000-4000-8000-000000000001','decks/'||m||'_slot_1');
    set local role authenticated;
    r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
    if r->'can_declare_creature' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[]'::jsonb then raise exception 'Opponent deck unlocked %: %',m,r; end if;
    reset role;
    insert into public.chaotic_game_nodes values ('00000000-0000-4000-8000-000000000002','decks/'||m||'_slot_3');
    set local role authenticated;
    r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
    if r->'can_declare_creature' is distinct from 'true'::jsonb or r->'available_deck_slots' is distinct from '[3]'::jsonb then raise exception 'Own deck unavailable in %: %',m,r; end if;
    reset role;
  end loop;
end $modes$;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000003',true);
do $$ begin
  begin
    perform public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
    raise exception 'Outsider must be denied';
  exception when insufficient_privilege then null;
  end;
end $$;
select set_config('request.jwt.claim.sub','',true);
do $$ begin
  begin
    perform public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
    raise exception 'Missing identity must be denied';
  exception when invalid_authorization_specification then null;
  end;
end $$;
reset role;
do $$ begin
  if has_function_privilege('anon','public.chaotic_my_combat_action_availability(uuid)','execute') then raise exception 'anon has execute'; end if;
end $$;
rollback;
\echo 'PASS: empty deck, own deck, wrong mode, legacy slot, expired lobby, out-of-range turn, duplicate action, subsequent attack, guest turn, guest own slot and alias deduplication, empty guest deck, outsider, missing identity, anonymous grant'
