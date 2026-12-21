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
\ir ../../supabase/migrations/20261221044000_combat_attack_requires_own_slot.sql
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
reset role;
update public.chaotic_game_nodes set node_path='decks/3x3_slot_2' where user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$ declare r jsonb; begin
  r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if r->'can_declare_attack' is distinct from 'false'::jsonb or r->'available_deck_slots' is distinct from '[]'::jsonb then raise exception 'Attack unlocked without own slot: %',r; end if;
end $$;
reset role;
update public.chaotic_game_nodes set node_path='decks/1x1_2' where user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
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

-- Authoritative preview RPC snapshot retrieved from pg_get_functiondef on 2026-12-20.
-- This is a disposable test fixture, not a migration or production deployment.
alter table public.chaotic_game_nodes add column data jsonb;
alter table public.chaotic_combat_declarations add column deck_slot integer, add column card_slot integer, add column card_id text;
CREATE OR REPLACE FUNCTION public.chaotic_declare_combat_action(p_lobby_id uuid, p_expected_turn integer, p_kind text, p_deck_slot integer, p_card_slot integer)
 RETURNS chaotic_combat_declarations
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor uuid:=auth.uid();
  m public.chaotic_match_turns;
  l public.chaotic_lobbies;
  deck jsonb;
  cards jsonb;
  card_text text;
  result public.chaotic_combat_declarations;
begin
  if actor is null then raise exception 'Faça login'; end if;
  if p_kind is null or p_kind not in ('creature','attack') then
    raise exception 'Ação inválida'; end if;
  if p_expected_turn is null or p_expected_turn not between 1 and 120 then
    raise exception 'Turno inválido'; end if;
  if p_deck_slot is null or p_deck_slot not between 1 and 3 then
    raise exception 'Escolha um slot de deck válido'; end if;
  if p_card_slot is null or p_card_slot not between 1 and 20 then
    raise exception 'Posição de carta inválida'; end if;

  select * into m from public.chaotic_match_turns
    where lobby_id=p_lobby_id for update;
  if not found then raise exception 'Partida de teste inexistente'; end if;
  if actor<>m.host_id and actor<>m.guest_id then
    raise exception 'Você não participa deste teste'; end if;
  if m.status<>'active' or m.current_player<>actor or m.turn_no<>p_expected_turn then
    raise exception 'Não é sua vez ou o turno mudou'; end if;

  select * into l from public.chaotic_lobbies where id=p_lobby_id;
  if not found or l.status<>'ready' or l.expires_at<=now()
    or l.host_id<>m.host_id or l.guest_id is distinct from m.guest_id then
    raise exception 'Sala indisponível ou jogadores alterados'; end if;

  if exists (select 1 from public.chaotic_combat_declarations d
    where d.lobby_id=p_lobby_id and d.turn_no=m.turn_no) then
    raise exception 'Já foi registrada uma ação neste turno'; end if;

  if p_kind='attack' and not exists (
    select 1 from public.chaotic_combat_declarations d
    where d.lobby_id=p_lobby_id and d.actor_id=actor and d.kind='creature'
  ) then raise exception 'Primeiro selecione uma criatura em um turno anterior'; end if;

  if p_kind='creature' and exists (
    select 1 from public.chaotic_combat_declarations d
    where d.lobby_id=p_lobby_id and d.actor_id=actor and d.kind='creature'
  ) then raise exception 'A criatura de teste já foi selecionada'; end if;

  -- Deck builder writes: decks/1x1_slot_1. Some migrated saves use
  -- the older decks/1x1_1 convention. Prefer the modern key.
  select g.data into deck from public.chaotic_game_nodes g
    where g.user_id=actor and g.node_path in (
      'decks/'||l.mode||'_slot_'||p_deck_slot::text,
      'decks/'||l.mode||'_'||p_deck_slot::text)
    order by (g.node_path='decks/'||l.mode||'_slot_'||p_deck_slot::text) desc
    limit 1;
  if deck is null then raise exception 'Salve um deck para este modo e slot primeiro'; end if;
  cards := deck->case when p_kind='creature' then 'criaturas' else 'ataques' end;
  if cards is null or jsonb_typeof(cards)<>'array'
    or p_card_slot>jsonb_array_length(cards) then
    raise exception 'Posição não existe no deck'; end if;
  card_text:=cards->>(p_card_slot-1);
  if card_text is null or card_text='' or card_text='null'
    or length(card_text)>48 or card_text !~ '^[a-zA-Z0-9_-]+$' then
    raise exception 'A posição do deck não contém uma carta válida'; end if;
  insert into public.chaotic_combat_declarations(
    lobby_id,turn_no,actor_id,kind,deck_slot,card_slot,card_id
  ) values(p_lobby_id,m.turn_no,actor,p_kind,p_deck_slot,p_card_slot,card_text)
    returning * into result;
  return result;
end;
$function$

;
revoke all on function public.chaotic_declare_combat_action(uuid,integer,text,integer,integer) from public;
grant execute on function public.chaotic_declare_combat_action(uuid,integer,text,integer,integer) to authenticated;
-- Fresh synthetic turn: opponent owns the requested slot, caller does not.
delete from public.chaotic_combat_declarations;
update public.chaotic_match_turns set turn_no=4, current_player=host_id;
update public.chaotic_lobbies set mode='1x1';
insert into public.chaotic_game_nodes(user_id,node_path,data) values
 ('00000000-0000-4000-8000-000000000002','decks/1x1_slot_3','{"criaturas":["synthetic_card"]}');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $authoritative$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',4,'creature',3,1);
    raise exception 'Missing own slot accepted';
  exception when raise_exception then
    if sqlerrm <> 'Salve um deck para este modo e slot primeiro' then raise; end if;
  end;
end $authoritative$;
reset role;

do $authoritative$ begin
  if exists(select 1 from public.chaotic_combat_declarations) then raise exception 'Rejected declaration persisted'; end if;
end $authoritative$;
insert into public.chaotic_game_nodes(user_id,node_path,data) values
 ('00000000-0000-4000-8000-000000000001','decks/1x1_slot_3','{"criaturas":["own_card"]}');
set local role authenticated;
do $authoritative$ declare r public.chaotic_combat_declarations; begin
  r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',4,'creature',3,1);
  if r.card_id is distinct from 'own_card' or r.actor_id is distinct from auth.uid() then raise exception 'Own declaration incorrect'; end if;
end $authoritative$;
reset role;
-- A second declaration in the same turn must not persist, even with a valid own deck.
set local role authenticated;
do $duplicate$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',4,'creature',3,1);
    raise exception 'Duplicate declaration accepted';
  exception when raise_exception then
    if sqlerrm <> 'Já foi registrada uma ação neste turno' then raise; end if;
  end;
end $duplicate$;
reset role;
do $duplicate$
begin
  if (select count(*) from public.chaotic_combat_declarations) <> 1 then
    raise exception 'Duplicate declaration changed persisted row count';
  end if;
end $duplicate$;

-- An attack on a later turn must still require a deck owned by the actor.
update public.chaotic_match_turns set turn_no=6;
update public.chaotic_game_nodes set node_path='decks/3x3_slot_3'
 where user_id='00000000-0000-4000-8000-000000000001' and node_path='decks/1x1_slot_3';
set local role authenticated;
do $attack_own$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',6,'attack',3,1);
    raise exception 'Opponent-only attack slot accepted';
  exception when raise_exception then
    if sqlerrm <> 'Salve um deck para este modo e slot primeiro' then raise; end if;
  end;
end $attack_own$;
reset role;
do $attack_own$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 1 then
    raise exception 'Rejected attack changed persisted row count';
  end if;
end $attack_own$;
insert into public.chaotic_game_nodes(user_id,node_path,data) values
 ('00000000-0000-4000-8000-000000000001','decks/1x1_slot_3','{"ataques":["own_attack"]}');
set local role authenticated;
do $attack_own$ declare r public.chaotic_combat_declarations; begin
  r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',6,'attack',3,1);
  if r.card_id is distinct from 'own_attack' or r.actor_id is distinct from auth.uid() then
    raise exception 'Own attack incorrect';
  end if;
end $attack_own$;
reset role;
do $attack_own$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 2 then
    raise exception 'Valid attack did not persist exactly once';
  end if;
end $attack_own$;

-- An authenticated outsider cannot invoke the authoritative write RPC.
update public.chaotic_match_turns set turn_no=7;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000003',true);
do $outsider_write$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',7,'creature',3,1);
    raise exception 'Outsider write accepted';
  exception when raise_exception then
    if sqlerrm <> 'Você não participa deste teste' then raise; end if;
  end;
end $outsider_write$;
reset role;
do $outsider_write$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 2 then
    raise exception 'Outsider write changed persisted row count';
  end if;
end $outsider_write$;

-- A participant with a valid deck must not write on the other player's turn.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
do $wrong_turn_write$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',7,'creature',3,1);
    raise exception 'Wrong-turn participant write accepted';
  exception when raise_exception then
    if sqlerrm <> 'Não é sua vez ou o turno mudou' then raise; end if;
  end;
end $wrong_turn_write$;
reset role;
do $wrong_turn_write$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 2 then
    raise exception 'Wrong-turn write changed persisted row count';
  end if;
end $wrong_turn_write$;

rollback;
\echo 'PASS: empty deck, own deck, wrong mode, legacy slot, expired lobby, out-of-range turn, duplicate action, subsequent attack, guest turn, guest own slot and alias deduplication, empty guest deck, outsider, missing identity, anonymous grant'
