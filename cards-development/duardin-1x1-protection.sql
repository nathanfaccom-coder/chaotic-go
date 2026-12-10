-- STAGING ONLY. Install after the catalog, 1x1 training HP/Burst and Mugic wallets.
begin;
create schema if not exists chaotic_internal;
revoke all on schema chaotic_internal from public,anon,authenticated;

create table chaotic_internal.duardin_1x1_identity (
 lobby_id uuid not null,
 actor_id uuid not null,
 creature_instance_id text not null,
 dna jsonb not null,
 primary key(lobby_id,actor_id),
 foreign key(lobby_id,actor_id)
  references public.chaotic_preview_loadouts(lobby_id,actor_id) on delete cascade
);
alter table chaotic_internal.duardin_1x1_identity enable row level security;
revoke all on chaotic_internal.duardin_1x1_identity from public,anon,authenticated;

create function chaotic_internal.capture_duardin_1x1_identity()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 album jsonb;
 champion jsonb;
 model public.chaotic_preview_card_reference;
 matches integer;
 field record;
begin
 -- The existing loadout RPC resolves ownership, declaration and saved deck.
 if auth.uid() is distinct from new.actor_id or not exists(
  select 1 from public.chaotic_match_turns m
  join public.chaotic_lobbies l on l.id=m.lobby_id
  where m.lobby_id=new.lobby_id and m.current_player=new.actor_id
   and m.status='active' and l.mode='1x1' and l.status='ready' and l.expires_at>now()
 ) then raise exception 'Duardin deve ser preparado pelo dono na sua vez';end if;
 select data into album from public.chaotic_game_nodes
 where user_id=new.actor_id and node_path='album' for share;
 if jsonb_typeof(album)='object' then
  select jsonb_agg(c.value) into album from jsonb_each(album) c;
 end if;
 if jsonb_typeof(album) is distinct from 'array' then
  raise exception 'Álbum do Duardin indisponível';
 end if;
 select count(*),min(c.value::text)::jsonb into matches,champion
 from jsonb_array_elements(album) c
 where c.value->>'id'=new.card_instance_id and c.value->>'tipoCarta'='Criatura';
 if matches<>1 or champion->>'nome' is distinct from 'Duardin'
  or lower(btrim(new.tribe)) is distinct from 'azul'
  or lower(btrim(champion->>'tribo')) is distinct from 'azul'
  or lower(btrim(coalesce(nullif(champion->>'tipo',''),nullif(champion->>'tipoClasse',''),'Líder')))
     not in ('líder','lider')
 then raise exception 'Duardin deve ser um líder Azul do próprio álbum';end if;

 select * into model from public.chaotic_preview_card_reference
 where kind='creature' and card_id='17' and card_name='Duardin';
 if not found or model.creature_elements is distinct from '["fogo","terra"]'::jsonb
  or model.creature_stats is distinct from '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb
  or not exists(select 1 from public.chaotic_preview_mugic_token_catalog
                where creature_name='Duardin' and starting_tokens=2)
 then raise exception 'Catálogo do Duardin divergente';end if;
 for field in select * from (values
  ('c','coragem',0),('p','poder',0),('s','sabedoria',0),('v','velocidade',0),('e','energia',15)
 ) as fields(short_key,catalog_key,minimum)
 loop
  if (new.stats->>field.short_key)::integer is distinct from (champion->'stats'->>field.short_key)::integer
   or not coalesce((new.stats->>field.short_key)::integer between field.minimum
    and (model.creature_stats->>field.catalog_key)::integer
    and (new.stats->>field.short_key)::integer%5=0,false)
  then raise exception 'DNA do Duardin fora da faixa ou divergente';end if;
 end loop;

 insert into chaotic_internal.duardin_1x1_identity
 values(new.lobby_id,new.actor_id,new.card_instance_id,new.stats);
 insert into public.chaotic_preview_mugic_token_wallets
  (lobby_id,actor_id,creature_instance_id,creature_name,starting_tokens,remaining_tokens)
 values(new.lobby_id,new.actor_id,new.card_instance_id,'Duardin',2,2);
 return new;
end;
$fn$;
revoke all on function chaotic_internal.capture_duardin_1x1_identity() from public,anon,authenticated;
create trigger chaotic_capture_duardin_1x1_identity
 after insert on public.chaotic_preview_loadouts
 for each row when (new.creature_name='Duardin')
 execute function chaotic_internal.capture_duardin_1x1_identity();

create table public.chaotic_preview_duardin_1x1_reactions (
 lobby_id uuid not null,
 turn_no integer not null,
 attacker_id uuid not null,
 defender_id uuid not null,
 attack_instance_id text not null,
 defender_instance_id text not null,
 raw_damage integer not null check(raw_damage between 1 and 1500),
 reflect_available boolean not null,
 awaiting_reflection boolean not null default false,
 choice text check(choice in ('duardin_proteger','duardin_refletir','pass','unavailable')),
 reflected_choice text check(reflected_choice in ('duardin_proteger','pass','unavailable')),
 receipt jsonb,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no)
  references public.chaotic_preview_individual_damage(lobby_id,turn_no) on delete cascade,
 check(attacker_id<>defender_id),
 check((choice is null)=(receipt is null)),
 check(not awaiting_reflection or (receipt is null and reflect_available)),
 check((reflected_choice is not null)=(choice is not distinct from 'duardin_refletir'))
);
alter table public.chaotic_preview_duardin_1x1_reactions enable row level security;
revoke all on public.chaotic_preview_duardin_1x1_reactions from public,anon,authenticated;
grant select on public.chaotic_preview_duardin_1x1_reactions to authenticated;
create policy chaotic_duardin_1x1_reaction_members
 on public.chaotic_preview_duardin_1x1_reactions for select to authenticated using(
  exists(select 1 from public.chaotic_match_turns m
   where m.lobby_id=chaotic_preview_duardin_1x1_reactions.lobby_id
   and (select auth.uid()) in (m.host_id,m.guest_id))
 );

create table chaotic_internal.duardin_1x1_reflections (
 lobby_id uuid not null,
 turn_no integer not null,
 target_instance_id text not null,
 raw_damage integer not null check(raw_damage between 2 and 3000),
 hp_before integer not null check(hp_before between 1 and 550),
 hp_after integer not null check(hp_after between 0 and 550),
 prevented boolean not null,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no)
  references public.chaotic_preview_duardin_1x1_reactions(lobby_id,turn_no) on delete cascade,
 check(hp_after=case when prevented then hp_before else greatest(0,hp_before-raw_damage) end)
);

create table chaotic_internal.duardin_1x1_outcomes (
 lobby_id uuid primary key,
 turn_no integer not null,
 attacker_knocked_out boolean not null,
 defender_knocked_out boolean not null,
 winner_id uuid references auth.users(id),
 foreign key(lobby_id,turn_no)
  references public.chaotic_preview_duardin_1x1_reactions(lobby_id,turn_no) on delete cascade,
 check(attacker_knocked_out or defender_knocked_out),
 check((winner_id is null)=(attacker_knocked_out and defender_knocked_out))
);
alter table chaotic_internal.duardin_1x1_reflections enable row level security;
alter table chaotic_internal.duardin_1x1_outcomes enable row level security;
revoke all on chaotic_internal.duardin_1x1_reflections,chaotic_internal.duardin_1x1_outcomes
 from public,anon,authenticated;

create function chaotic_internal.guard_duardin_1x1_pending_turn()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
 if new.turn_no is distinct from old.turn_no and exists(
  select 1 from public.chaotic_preview_duardin_1x1_reactions
   where lobby_id=old.lobby_id and turn_no=old.turn_no and receipt is null
 ) then raise exception 'Aguarde a escolha do Duardin';end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_1x1_pending_turn() from public,anon,authenticated;
create trigger chaotic_guard_duardin_1x1_pending_turn
 before update of turn_no on public.chaotic_match_turns
 for each row execute function chaotic_internal.guard_duardin_1x1_pending_turn();

create function chaotic_internal.duardin_1x1_wallet(p_unit public.chaotic_preview_hp_wallets)
returns public.chaotic_preview_mugic_token_wallets language plpgsql security invoker set search_path=''
as $fn$
declare
 loadout public.chaotic_preview_loadouts;
 tokens public.chaotic_preview_mugic_token_wallets;
begin
 select * into strict loadout from public.chaotic_preview_loadouts
 where lobby_id=p_unit.lobby_id and actor_id=p_unit.actor_id;
 if loadout.creature_name<>'Duardin' then return null;end if;
 if loadout.card_instance_id is distinct from p_unit.creature_instance_id
  or lower(btrim(loadout.tribe)) is distinct from 'azul'
  or not exists(select 1 from chaotic_internal.duardin_1x1_identity i
     where i.lobby_id=p_unit.lobby_id and i.actor_id=p_unit.actor_id
     and i.creature_instance_id=p_unit.creature_instance_id and i.dna=loadout.stats)
 then raise exception 'Identidade e DNA do Duardin 1x1 indisponíveis';end if;
 select * into tokens from public.chaotic_preview_mugic_token_wallets
 where lobby_id=p_unit.lobby_id and actor_id=p_unit.actor_id for update;
 if not found or tokens.creature_instance_id is distinct from p_unit.creature_instance_id
  or tokens.creature_name<>'Duardin' or tokens.starting_tokens<>2
 then raise exception 'Carteira de fichas não corresponde ao Duardin';end if;
 return tokens;
end;
$fn$;
revoke all on function chaotic_internal.duardin_1x1_wallet(public.chaotic_preview_hp_wallets)
 from public,anon,authenticated;

-- Reserve affordability without consuming the tokens while the other player chooses.
create function chaotic_internal.guard_duardin_1x1_reflection_tokens()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions
     where lobby_id=old.lobby_id and defender_id=old.actor_id and awaiting_reflection)
 then raise exception 'Duas fichas estão reservadas para a reflexão de Duardin';end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_1x1_reflection_tokens() from public,anon,authenticated;
create trigger chaotic_guard_duardin_1x1_reflection_tokens
 before update of remaining_tokens on public.chaotic_preview_mugic_token_wallets
 for each row when (old.creature_name='Duardin' and new.remaining_tokens<2)
 execute function chaotic_internal.guard_duardin_1x1_reflection_tokens();

-- All RPCs run the exact same payment, target and Burst checks in the original function.
-- Refuse to install if those checks have changed since this pilot was reviewed.
do $install$
declare
 native_sql text:=pg_get_functiondef('public.chaotic_apply_preview_hp_projection(uuid,integer)'::regprocedure);
begin
 if md5(native_sql)<>'094bf0b071af764eeee4c54b5770056d' then
  raise exception 'Definição de projeção 1x1 alterada. Revise a integração Duardin.';
 end if;
 native_sql:=replace(native_sql,
  'public.chaotic_apply_preview_hp_projection(p_lobby_id uuid, p_expected_turn integer)',
  'chaotic_internal.settle_duardin_1x1(p_lobby_id uuid, p_expected_turn integer, p_choice text, p_reflected boolean)');
 native_sql:=replace(native_sql,' actor uuid:=auth.uid();',$code$
 caller uuid:=auth.uid();
 actor uuid;
 reply jsonb;
 effective_damage integer;
 token_wallet public.chaotic_preview_mugic_token_wallets;
 reflected_wallet public.chaotic_preview_mugic_token_wallets;
 reflected_damage integer;
 attacker_after integer;
 reflected_prevented boolean;
 outcome text;
 winner uuid;
 reaction public.chaotic_preview_duardin_1x1_reactions;$code$);
 native_sql:=replace(native_sql,' if actor is null then',$code$ if caller is null then$code$);
 native_sql:=replace(native_sql,$old$
 if not found or m.status<>'active' or m.current_player<>actor
  or m.turn_no<>p_expected_turn or actor not in (m.host_id,m.guest_id)
 then raise exception 'Turno ou participante não autorizado';end if;$old$,$new$
 if not found or caller not in (m.host_id,m.guest_id)
 then raise exception 'Turno ou participante não autorizado';end if;
 select * into reaction from public.chaotic_preview_duardin_1x1_reactions
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if found then
  if caller is distinct from (case when p_choice is null or p_reflected then reaction.attacker_id else reaction.defender_id end)
  then raise exception 'Jogador sem prioridade para esta reação Duardin';end if;
  if reaction.receipt is not null then
   if p_choice is not null and p_choice is distinct from
    (case when p_reflected then reaction.reflected_choice else reaction.choice end)
   then raise exception 'Escolha do Duardin já liquidada';end if;
   return reaction.receipt;
  end if;
 elsif p_choice is not null then
  raise exception 'Nenhuma reação Duardin pendente';
 end if;
 if p_reflected and not coalesce(reaction.awaiting_reflection,false) then
  raise exception 'Nenhuma proteção contra reflexão pendente';
 end if;
 if reaction.awaiting_reflection and not p_reflected then
  if p_choice is not null and p_choice<>'duardin_refletir'
  then raise exception 'A reflexão do Duardin já foi escolhida';end if;
  -- Validate the active match, payment, identities and HP again before replying.
 end if;
 actor:=m.current_player;
 if m.status<>'active' or m.turn_no<>p_expected_turn
  or (p_choice is null and caller<>actor)
  or (p_choice is not null and reaction.attacker_id is distinct from actor)
 then raise exception 'Turno ou participante não autorizado';end if;$new$);
 native_sql:=replace(native_sql,
  ' remaining:=public.chaotic_preview_hp_remainder(unit_d.hp_remaining,dmg.preview_subtotal);',$new$
 effective_damage:=dmg.preview_subtotal;
 if reaction.lobby_id is not null and (
    reaction.attacker_id is distinct from actor or reaction.defender_id is distinct from dmg.defender_id
    or reaction.attack_instance_id is distinct from dmg.attack_instance_id
    or reaction.defender_instance_id is distinct from dmg.defender_instance_id
    or reaction.raw_damage is distinct from dmg.preview_subtotal)
 then raise exception 'Dano de treino diverge da reação Duardin';end if;
 if effective_damage>0 then
  token_wallet:=chaotic_internal.duardin_1x1_wallet(unit_d);
 end if;
 if reaction.lobby_id is not null and token_wallet.lobby_id is null then
  raise exception 'Defensor não corresponde ao Duardin da reação';
 end if;
 if token_wallet.lobby_id is not null then
  if reaction.lobby_id is null then
   insert into public.chaotic_preview_duardin_1x1_reactions
    (lobby_id,turn_no,attacker_id,defender_id,attack_instance_id,defender_instance_id,raw_damage,reflect_available)
   values(p_lobby_id,p_expected_turn,actor,dmg.defender_id,dmg.attack_instance_id,
     dmg.defender_instance_id,dmg.preview_subtotal,token_wallet.remaining_tokens>=2)
   returning * into reaction;
  elsif reaction.awaiting_reflection and not p_reflected then
   return pg_catalog.jsonb_build_object('status','awaiting_reflection','turn_no',p_expected_turn,
    'attacker_id',actor,'raw_damage',dmg.preview_subtotal*2);
  elsif p_choice is null then
   -- A retransmission cannot decline a previously opened choice.
   return pg_catalog.jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
    'defender_id',dmg.defender_id,'raw_damage',dmg.preview_subtotal,
    'reflect_available',reaction.reflect_available);
  end if;

  if p_choice is null and token_wallet.remaining_tokens>0 then
   return pg_catalog.jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
    'defender_id',dmg.defender_id,'raw_damage',dmg.preview_subtotal,
    'reflect_available',reaction.reflect_available);
  end if;

  if p_reflected or p_choice='duardin_refletir' then
   if token_wallet.remaining_tokens<2 then raise exception 'Duardin sem fichas para reflexão';end if;
   reflected_damage:=dmg.preview_subtotal*2;
   reflected_wallet:=chaotic_internal.duardin_1x1_wallet(unit_a);
   if not p_reflected and reflected_wallet.remaining_tokens>0 then
    update public.chaotic_preview_duardin_1x1_reactions
     set awaiting_reflection=true,reflect_available=true
     where lobby_id=p_lobby_id and turn_no=p_expected_turn;
    return pg_catalog.jsonb_build_object('status','awaiting_reflection','turn_no',p_expected_turn,
     'attacker_id',actor,'raw_damage',reflected_damage);
   end if;

   reflected_prevented:=p_reflected and p_choice='duardin_proteger';
   if reflected_prevented and coalesce(reflected_wallet.remaining_tokens,0)<1
   then raise exception 'Duardin sem fichas para proteção contra reflexão';end if;
   if reflected_prevented then
    update public.chaotic_preview_mugic_token_wallets
     set remaining_tokens=remaining_tokens-1,updated_at=now()
     where lobby_id=p_lobby_id and actor_id=actor;
   end if;
   -- Allow the reserved debit inside this transaction. A failed write restores the reservation.
   if p_reflected then
    update public.chaotic_preview_duardin_1x1_reactions set awaiting_reflection=false
     where lobby_id=p_lobby_id and turn_no=p_expected_turn;
   end if;
   update public.chaotic_preview_mugic_token_wallets
    set remaining_tokens=remaining_tokens-2,updated_at=now()
    where lobby_id=p_lobby_id and actor_id=dmg.defender_id;
   attacker_after:=case when reflected_prevented then unit_a.hp_remaining
                       else greatest(0,unit_a.hp_remaining-reflected_damage) end;
   update public.chaotic_preview_hp_wallets
    set hp_remaining=attacker_after,projected_hits=projected_hits+(attacker_after<hp_remaining)::integer
    where lobby_id=p_lobby_id and actor_id=actor;
   insert into chaotic_internal.duardin_1x1_reflections
    (lobby_id,turn_no,target_instance_id,raw_damage,hp_before,hp_after,prevented)
   values(p_lobby_id,p_expected_turn,unit_a.creature_instance_id,reflected_damage,
    unit_a.hp_remaining,attacker_after,reflected_prevented);
  elsif p_choice='duardin_proteger' then
   if token_wallet.remaining_tokens<1 then raise exception 'Duardin sem fichas para proteção';end if;
   update public.chaotic_preview_mugic_token_wallets
    set remaining_tokens=remaining_tokens-1,updated_at=now()
    where lobby_id=p_lobby_id and actor_id=dmg.defender_id;
   effective_damage:=0;
  end if;
 end if;
 remaining:=public.chaotic_preview_hp_remainder(unit_d.hp_remaining,effective_damage);$new$);
 native_sql:=replace(native_sql,'remaining,dmg.preview_subtotal,','remaining,effective_damage,');
 native_sql:=replace(native_sql,
  $$ return pg_catalog.jsonb_build_object('projection','hypothetical_partial_damage',$$,
  $$ reply:=pg_catalog.jsonb_build_object('projection','hypothetical_partial_damage',$$);
 native_sql:=replace(native_sql,
  $$ 'indicative_damage',dmg.preview_subtotal,$$,$$ 'indicative_damage',effective_damage,$$);
 native_sql:=replace(native_sql,$old$
end;
$old$,$new$
 if reaction.lobby_id is not null then
  if remaining=0 or attacker_after=0 then
   outcome:=case when remaining=0 and attacker_after=0 then 'draw'
     when remaining=0 then 'attacker_won' else 'defender_won' end;
   winner:=case outcome when 'attacker_won' then actor when 'defender_won' then dmg.defender_id end;
   insert into chaotic_internal.duardin_1x1_outcomes
    (lobby_id,turn_no,attacker_knocked_out,defender_knocked_out,winner_id)
   values(p_lobby_id,p_expected_turn,coalesce(attacker_after=0,false),remaining=0,winner);
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;
  end if;
  reply:=reply||pg_catalog.jsonb_build_object('status','settled',
   'duardin_prevented_damage',dmg.preview_subtotal-effective_damage,
   'reflected_raw_damage',coalesce(reflected_damage,0),
   'reflected_prevented_damage',case when reflected_prevented then reflected_damage else 0 end,
   'attacker_hp_before',unit_a.hp_remaining,'attacker_hp_after',coalesce(attacker_after,unit_a.hp_remaining),
   'attacker_knocked_out',coalesce(attacker_after=0,false),'defender_knocked_out',remaining=0,
   'training_outcome',outcome,'training_winner_id',winner);
  update public.chaotic_preview_duardin_1x1_reactions
   set choice=case when reflected_damage is not null then 'duardin_refletir' else coalesce(p_choice,'unavailable') end,
       reflected_choice=case when reflected_damage is not null then case when p_reflected then p_choice else 'unavailable' end end,
       receipt=reply
   where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 end if;
 return reply;
end;
$new$);
 execute native_sql;
end;
$install$;
revoke all on function chaotic_internal.settle_duardin_1x1(uuid,integer,text,boolean) from public,anon,authenticated;

create or replace function public.chaotic_apply_preview_hp_projection(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language sql security definer set search_path=''
as $fn$
 select chaotic_internal.settle_duardin_1x1(p_lobby_id,p_expected_turn,null,false)
$fn$;
revoke all on function public.chaotic_apply_preview_hp_projection(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_apply_preview_hp_projection(uuid,integer) to authenticated;

create function public.chaotic_respond_preview_duardin_1x1(p_lobby_id uuid,p_expected_turn integer,p_choice text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
begin
 if p_choice is null or p_choice not in ('duardin_proteger','duardin_refletir','pass') then
  raise exception 'Escolha do Duardin inválida';
 end if;
 return chaotic_internal.settle_duardin_1x1(p_lobby_id,p_expected_turn,p_choice,false);
end;
$fn$;
revoke all on function public.chaotic_respond_preview_duardin_1x1(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_respond_preview_duardin_1x1(uuid,integer,text) to authenticated;

create function public.chaotic_respond_preview_duardin_1x1_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
begin
 if p_choice is null or p_choice not in ('duardin_proteger','pass') then
  raise exception 'Escolha contra reflexão do Duardin inválida';
 end if;
 return chaotic_internal.settle_duardin_1x1(p_lobby_id,p_expected_turn,p_choice,true);
end;
$fn$;
revoke all on function public.chaotic_respond_preview_duardin_1x1_reflection(uuid,integer,text)
 from public,anon,authenticated;
grant execute on function public.chaotic_respond_preview_duardin_1x1_reflection(uuid,integer,text) to authenticated;

alter publication supabase_realtime add table public.chaotic_preview_duardin_1x1_reactions;
commit;
