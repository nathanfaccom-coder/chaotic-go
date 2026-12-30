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
create table public.chaotic_game_nodes (user_id uuid, node_path text, data jsonb default '{"criaturas":["synthetic_card"],"ataques":["synthetic_attack"]}'::jsonb);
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
\ir ../../supabase/migrations/20261222183400_combat_availability_valid_cards.sql
\ir ../../supabase/migrations/20261229083500_combat_availability_participant_consistency.sql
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

-- Authoritative preview RPC and guards from applied migration history (2026-12-21).
-- This is a disposable test fixture, not a migration or production deployment.

alter table public.chaotic_combat_declarations add column deck_slot integer, add column card_slot integer, add column card_id text;
-- Applied migration 20261030152241
-- Compatibility with the original Chaotic GO Decks slot names.
create or replace function public.chaotic_declare_combat_action(
  p_lobby_id uuid,p_expected_turn integer,p_kind text,p_deck_slot integer,p_card_slot integer
) returns public.chaotic_combat_declarations
language plpgsql security definer set search_path = ''
as $$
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

  select g.data into deck from public.chaotic_game_nodes g
    where g.user_id=actor
      and g.node_path in (
        'decks/'||l.mode||'_slot_'||p_deck_slot::text,
        'decks/'||l.mode||'_'||p_deck_slot::text
      )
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
$$;
revoke all on function public.chaotic_declare_combat_action(uuid,integer,text,integer,integer)
  from public,anon,authenticated;
grant execute on function public.chaotic_declare_combat_action(uuid,integer,text,integer,integer)
  to authenticated;

-- Applied migration 20261114230432
CREATE OR REPLACE FUNCTION public.chaotic_guard_combat_declaration_actor() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$ DECLARE v_host uuid; v_guest uuid; BEGIN SELECT m.host_id,m.guest_id INTO v_host,v_guest FROM public.chaotic_match_turns m WHERE m.lobby_id=NEW.lobby_id; IF NOT FOUND THEN RAISE EXCEPTION 'Declaração sem partida correspondente' USING ERRCODE='23514'; END IF; IF NEW.actor_id IS NULL OR (NEW.actor_id IS DISTINCT FROM v_host AND NEW.actor_id IS DISTINCT FROM v_guest) THEN RAISE EXCEPTION 'Declaração de combate exige participante da partida' USING ERRCODE='23514'; END IF; RETURN NEW; END; $$; DROP TRIGGER IF EXISTS chaotic_combat_declaration_actor_guard ON public.chaotic_combat_declarations; CREATE TRIGGER chaotic_combat_declaration_actor_guard BEFORE INSERT OR UPDATE OF actor_id,lobby_id ON public.chaotic_combat_declarations FOR EACH ROW EXECUTE FUNCTION public.chaotic_guard_combat_declaration_actor();

-- Applied migration 20261115000444
CREATE OR REPLACE FUNCTION public.chaotic_guard_combat_declaration_identity() RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$ BEGIN IF NEW.lobby_id IS DISTINCT FROM OLD.lobby_id OR NEW.turn_no IS DISTINCT FROM OLD.turn_no OR NEW.actor_id IS DISTINCT FROM OLD.actor_id THEN RAISE EXCEPTION 'Identidade da declaração de combate é imutável' USING ERRCODE = '23514'; END IF; RETURN NEW; END; $$; DROP TRIGGER IF EXISTS chaotic_guard_combat_declaration_identity_update ON public.chaotic_combat_declarations; CREATE TRIGGER chaotic_guard_combat_declaration_identity_update BEFORE UPDATE ON public.chaotic_combat_declarations FOR EACH ROW EXECUTE FUNCTION public.chaotic_guard_combat_declaration_identity();

-- Applied migration 20261115010522
CREATE OR REPLACE FUNCTION public.chaotic_guard_combat_declaration_turn()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
DECLARE v_match public.chaotic_match_turns%ROWTYPE;
BEGIN
  SELECT * INTO v_match FROM public.chaotic_match_turns
    WHERE lobby_id = NEW.lobby_id FOR UPDATE;
  IF NOT FOUND OR v_match.status IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION 'Declaração exige partida ativa' USING ERRCODE='23514';
  END IF;
  IF NEW.turn_no IS DISTINCT FROM v_match.turn_no THEN
    RAISE EXCEPTION 'Declaração fora do turno atual' USING ERRCODE='23514';
  END IF;
  IF NEW.actor_id IS DISTINCT FROM v_match.current_player THEN
    RAISE EXCEPTION 'Declaração exige o jogador da vez' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS chaotic_combat_declaration_turn_guard ON public.chaotic_combat_declarations;
CREATE TRIGGER chaotic_combat_declaration_turn_guard
BEFORE INSERT ON public.chaotic_combat_declarations
FOR EACH ROW EXECUTE FUNCTION public.chaotic_guard_combat_declaration_turn();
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


-- Stale client turn must fail even for the current player with a valid deck.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $stale_turn$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',6,'attack',3,1);
    raise exception 'Stale turn accepted';
  exception when raise_exception then
    if sqlerrm <> 'Não é sua vez ou o turno mudou' then raise; end if;
  end;
end $stale_turn$;
reset role;
do $stale_turn$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 2 then
    raise exception 'Stale turn changed persisted row count';
  end if;
end $stale_turn$;

-- Current empty slot shadows a valid legacy alias; invalid IDs cannot unlock attack.
reset role;
delete from public.chaotic_game_nodes where user_id='00000000-0000-4000-8000-000000000001';
insert into public.chaotic_game_nodes(user_id,node_path,data) values
 ('00000000-0000-4000-8000-000000000001','decks/1x1_1','{"ataques":["valid_attack"]}'),
 ('00000000-0000-4000-8000-000000000001','decks/1x1_slot_1','{"ataques":[null,"null","bad id"]}');
set local role authenticated;
do $content$ declare r jsonb; begin
 r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if r->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Invalid current deck unlocked attack: %',r; end if;
 begin
  perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',7,'attack',1,3);
  raise exception 'Invalid card accepted';
 exception when raise_exception then
  if sqlerrm <> 'A posição do deck não contém uma carta válida' then raise; end if;
 end;
end $content$;
reset role;
delete from public.chaotic_game_nodes where node_path='decks/1x1_slot_1' and user_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $content$ declare r jsonb; begin
 r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if r->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Valid legacy attack unavailable: %',r; end if;
end $content$;
reset role;
-- Missing identity must also be rejected by the authoritative write RPC.
set local role authenticated;
select set_config('request.jwt.claim.sub','',true);
do $missing_write$
begin
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',7,'attack',1,1);
    raise exception 'Unauthenticated write accepted';
  exception when raise_exception then
    if sqlerrm <> 'Faça login' then raise; end if;
  end;
end $missing_write$;
reset role;
do $missing_write$
begin
  if (select count(*) from public.chaotic_combat_declarations) <> 2 then
    raise exception 'Unauthenticated write changed persisted row count';
  end if;
  if has_function_privilege('anon','public.chaotic_declare_combat_action(uuid,integer,text,integer,integer)','execute') then
    raise exception 'Anonymous role can execute authoritative write';
  end if;
end $missing_write$;

-- A valid legacy attack must persist exactly once after removing the invalid current alias.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $legacy_write$ declare r public.chaotic_combat_declarations; begin
  r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',7,'attack',1,1);
  if r.card_id is distinct from 'valid_attack' or r.actor_id is distinct from auth.uid() then
    raise exception 'Legacy attack resolved incorrectly';
  end if;
end $legacy_write$;
reset role;
do $legacy_write$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 3 then
    raise exception 'Legacy attack did not persist exactly once';
  end if;
end $legacy_write$;


-- A valid card beyond the authoritative 20-position limit must not unlock an action.
update public.chaotic_match_turns set turn_no=8;
update public.chaotic_game_nodes
 set data=jsonb_build_object('ataques', (select jsonb_agg(case when n=21 then 'valid_attack'::text else null end order by n) from generate_series(1,21) n))
 where user_id='00000000-0000-4000-8000-000000000001' and node_path='decks/1x1_1';
set local role authenticated;
do $position_limit$ declare r jsonb; begin
 r:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if r->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Card beyond position limit unlocked attack: %',r; end if;
 begin
  perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',8,'attack',1,21);
  raise exception 'Out-of-range card accepted';
 exception when raise_exception then
  if sqlerrm <> 'Posição de carta inválida' then raise; end if;
 end;
end $position_limit$;
reset role;
do $position_limit$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 3 then raise exception 'Out-of-range card changed persisted row count'; end if;
end $position_limit$;


-- Position 20 is inclusive: the same boundary rejected at 21 must succeed at 20.
update public.chaotic_game_nodes
 set data=jsonb_build_object('ataques', (select jsonb_agg(case when n=20 then 'boundary_attack'::text else null end order by n) from generate_series(1,20) n))
 where user_id='00000000-0000-4000-8000-000000000001' and node_path='decks/1x1_1';
set local role authenticated;
do $position_boundary$ declare a jsonb; r public.chaotic_combat_declarations; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Position 20 attack unavailable: %',a; end if;
 r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',8,'attack',1,20);
 if r.card_id is distinct from 'boundary_attack' or r.actor_id is distinct from auth.uid() or r.card_slot is distinct from 20 then raise exception 'Boundary attack resolved incorrectly'; end if;
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Attack still available after boundary declaration: %',a; end if;
end $position_boundary$;
reset role;
do $position_boundary$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 4 then raise exception 'Boundary attack did not persist exactly once'; end if;
end $position_boundary$;


-- A valid attack deck does not authorize an attack before the actor selects a creature.
update public.chaotic_match_turns set turn_no=9, current_player=guest_id;
insert into public.chaotic_game_nodes(user_id,node_path,data) values
 ('00000000-0000-4000-8000-000000000002','decks/1x1_slot_2','{"ataques":["guest_attack"]}');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
do $attack_prerequisite$ declare a jsonb; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Guest attack unlocked without own creature: %',a; end if;
 begin
  perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',9,'attack',2,1);
  raise exception 'Attack without own creature accepted';
 exception when raise_exception then
  if sqlerrm <> 'Primeiro selecione uma criatura em um turno anterior' then raise; end if;
 end;
end $attack_prerequisite$;
reset role;
do $attack_prerequisite$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 4 then raise exception 'Rejected guest attack changed persisted row count'; end if;
end $attack_prerequisite$;


-- Guest can select their own creature and subsequently attack on a fresh turn.
set local role authenticated;
do $guest_positive$ declare a jsonb; r public.chaotic_combat_declarations; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_creature' is distinct from 'true'::jsonb then raise exception 'Guest creature unavailable: %',a; end if;
 r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',9,'creature',3,1);
 if r.card_id is distinct from 'synthetic_card' or r.actor_id is distinct from auth.uid() then raise exception 'Guest creature resolved incorrectly'; end if;
end $guest_positive$;
reset role;
update public.chaotic_match_turns set turn_no=10;
set local role authenticated;
do $guest_positive$ declare a jsonb; r public.chaotic_combat_declarations; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Guest attack unavailable after own creature: %',a; end if;
 r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',10,'attack',2,1);
 if r.card_id is distinct from 'guest_attack' or r.actor_id is distinct from auth.uid() then raise exception 'Guest attack resolved incorrectly'; end if;
end $guest_positive$;
reset role;
do $guest_positive$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 6 then raise exception 'Guest actions did not persist exactly once'; end if;
end $guest_positive$;

-- Both rows remain visible to the guest, but their host identities disagree.
update public.chaotic_match_turns set turn_no=11;
update public.chaotic_lobbies set host_id='00000000-0000-4000-8000-000000000003';
set local role authenticated;
do $participant_consistency$ begin
  begin
    perform public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
    raise exception 'Mismatched host accepted by availability';
  exception when insufficient_privilege then
    if sqlerrm <> 'Participantes da sala e partida divergentes' then raise; end if;
  end;
  begin
    perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',11,'attack',2,1);
    raise exception 'Mismatched host accepted by declaration';
  exception when raise_exception then
    if sqlerrm <> 'Sala indisponível ou jogadores alterados' then raise; end if;
  end;
end $participant_consistency$;
reset role;
do $participant_consistency$ begin
  if (select count(*) from public.chaotic_combat_declarations) <> 6 then raise exception 'Rejected mismatch persisted'; end if;
end $participant_consistency$;
update public.chaotic_lobbies set host_id='00000000-0000-4000-8000-000000000001';
set local role authenticated;
do $participant_consistency$ declare a jsonb; begin
  a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
  if a->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Matching participants did not restore availability: %',a; end if;
end $participant_consistency$;
reset role;


-- Keep the host visible in both rows while the guest identity diverges or is null.
update public.chaotic_match_turns set current_player=host_id, turn_no=12;
update public.chaotic_game_nodes set data='{"ataques":["host_recovery_attack"]}'::jsonb
 where user_id='00000000-0000-4000-8000-000000000001' and node_path='decks/1x1_1';
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $guest_consistency$
declare bad_guest uuid;
begin
 foreach bad_guest in array array['00000000-0000-4000-8000-000000000003'::uuid,null::uuid] loop
  update public.chaotic_lobbies set guest_id=bad_guest;
  set local role authenticated;
  begin
   perform public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
   raise exception 'Divergent or null guest accepted by availability';
  exception when insufficient_privilege then
   if sqlerrm <> 'Participantes da sala e partida divergentes' then raise; end if;
  end;
  begin
   perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',12,'attack',1,1);
   raise exception 'Divergent or null guest accepted by declaration';
  exception when raise_exception then
   if sqlerrm <> 'Sala indisponível ou jogadores alterados' then raise; end if;
  end;
  reset role;
  if (select count(*) from public.chaotic_combat_declarations) <> 6 then
   raise exception 'Rejected guest mismatch persisted';
  end if;
 end loop;
end $guest_consistency$;
update public.chaotic_lobbies set guest_id='00000000-0000-4000-8000-000000000002';
set local role authenticated;
do $guest_recovery$ declare a jsonb; r public.chaotic_combat_declarations; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Restored guest did not unlock host attack: %',a; end if;
 r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',12,'attack',1,1);
 if r.card_id is distinct from 'host_recovery_attack' or r.actor_id is distinct from auth.uid() then raise exception 'Restored host attack resolved incorrectly'; end if;
end $guest_recovery$;
reset role;
do $guest_recovery$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 7 then raise exception 'Restored host attack did not persist exactly once'; end if;
end $guest_recovery$;



-- Alternating actors: guest may attack on the next turn, host may not.
update public.chaotic_match_turns set turn_no=13,current_player=guest_id;
set local role authenticated;
do $alternating$ declare a jsonb; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'false'::jsonb then raise exception 'Host attack available on guest turn: %',a; end if;
 begin
  perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',13,'attack',1,1);
  raise exception 'Host attack accepted on guest turn';
 exception when raise_exception then
  if sqlerrm <> 'Não é sua vez ou o turno mudou' then raise; end if;
 end;
end $alternating$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
do $alternating$ declare a jsonb; r public.chaotic_combat_declarations; begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_attack' is distinct from 'true'::jsonb then raise exception 'Guest attack unavailable on next turn: %',a; end if;
 r:=public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',13,'attack',2,1);
 if r.actor_id is distinct from auth.uid() or r.card_id is distinct from 'guest_attack' or r.turn_no is distinct from 13 then raise exception 'Guest next-turn attack incorrect'; end if;
end $alternating$;
reset role;
do $alternating$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 8 then raise exception 'Alternating turn did not persist exactly one action'; end if;
end $alternating$;


-- A completed turn must not permit a second action of a different kind.
set local role authenticated;
do $cross_kind_duplicate$
declare a jsonb;
begin
 a:=public.chaotic_my_combat_action_availability('00000000-0000-4000-8000-000000000010');
 if a->'can_declare_creature' is distinct from 'false'::jsonb or a->'can_declare_attack' is distinct from 'false'::jsonb then
  raise exception 'Completed guest turn still exposes an action: %',a;
 end if;
 begin
  perform public.chaotic_declare_combat_action('00000000-0000-4000-8000-000000000010',13,'creature',3,1);
  raise exception 'Cross-kind duplicate accepted';
 exception when raise_exception then
  if sqlerrm <> 'Já foi registrada uma ação neste turno' then raise; end if;
 end;
end $cross_kind_duplicate$;
reset role;
do $cross_kind_duplicate$ begin
 if (select count(*) from public.chaotic_combat_declarations) <> 8 then raise exception 'Cross-kind duplicate changed persisted row count'; end if;
end $cross_kind_duplicate$;

rollback;
\echo 'PASS: empty deck, own deck, wrong mode, legacy slot, expired lobby, out-of-range turn, duplicate action, subsequent attack, guest turn, guest own slot and alias deduplication, empty guest deck, outsider, missing identity, anonymous grant'
