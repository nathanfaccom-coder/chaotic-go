-- STAGING ONLY. Install after duardin-catalog.sql and before the 105 pilot.
begin;
create schema if not exists chaotic_internal;
revoke all on schema chaotic_internal from public,anon,authenticated;

create table chaotic_internal.duardin_3x3_identity (
 lobby_id uuid not null,
 actor_id uuid not null,
 position smallint not null check(position between 4 and 6),
 creature_instance_id text not null,
 dna jsonb not null,
 formation jsonb not null,
 primary key(lobby_id,actor_id,position),
 foreign key(lobby_id,actor_id,position)
  references public.chaotic_preview_3x3_hp_wallets(lobby_id,actor_id,position) on delete cascade
);
alter table chaotic_internal.duardin_3x3_identity enable row level security;
revoke all on chaotic_internal.duardin_3x3_identity from public,anon,authenticated;

create function chaotic_internal.duardin_3x3_formation(p_lobby_id uuid,p_actor_id uuid)
returns jsonb language sql stable security invoker set search_path=''
as $fn$
 select jsonb_agg(jsonb_build_array(a.position,a.deck_slot,a.creature_instance_id,a.creature_name)
                  order by a.position)
 from public.chaotic_preview_3x3_allies a
 where a.lobby_id=p_lobby_id and a.actor_id=p_actor_id
$fn$;
revoke all on function chaotic_internal.duardin_3x3_formation(uuid,uuid) from public,anon,authenticated;

-- Snapshot the owned album and selected deck at the existing server HP
-- preparation entry point. Later edits to the saved deck do not rewrite it.
create function chaotic_internal.capture_duardin_3x3_identity()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 ally public.chaotic_preview_3x3_allies;
 model public.chaotic_preview_card_reference;
 slot_row public.chaotic_preview_3x3_allies;
 card jsonb;
 album jsonb;
 deck jsonb;
 stats jsonb;
 dna jsonb:='{}'::jsonb;
 field record;
 trait text;
 count_cards integer;
begin
 if auth.uid() is distinct from new.actor_id or not exists(
  select 1 from public.chaotic_match_turns m
  join public.chaotic_lobbies l on l.id=m.lobby_id
  where m.lobby_id=new.lobby_id and m.current_player=new.actor_id
   and new.actor_id in(m.host_id,m.guest_id) and m.status='active' and m.turn_no=new.initialized_turn
   and l.mode='3x3' and l.status='ready' and l.expires_at>statement_timestamp()
 ) then raise exception 'Formação Duardin requer preparação do próprio jogador';end if;
 select * into ally from public.chaotic_preview_3x3_allies
  where lobby_id=new.lobby_id and actor_id=new.actor_id and position=new.position;
 if not found or ally.creature_name is distinct from 'Duardin'
  or ally.creature_instance_id is distinct from new.creature_instance_id
  or ally.starting_tokens is distinct from 2
 then raise exception 'Identidade do Duardin diverge da formação congelada';end if;

 select * into model from public.chaotic_preview_card_reference
  where kind='creature' and card_id='17' and card_name='Duardin';
 if not found or model.creature_elements is distinct from '["fogo","terra"]'::jsonb
  or model.creature_stats is distinct from '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb
  or model.energy_base is distinct from 70
 then raise exception 'Catálogo do Duardin divergente';end if;

 select data into deck from public.chaotic_game_nodes
 where user_id=new.actor_id and node_path in (
  'decks/3x3_slot_'||ally.deck_slot::text,'decks/3x3_'||ally.deck_slot::text)
 order by (node_path='decks/3x3_slot_'||ally.deck_slot::text) desc limit 1 for share;
 if jsonb_typeof(deck->'criaturas') is distinct from 'array'
 then raise exception 'Deck do Duardin indisponível';end if;
 select data into album from public.chaotic_game_nodes
  where user_id=new.actor_id and node_path='album' for share;
 if jsonb_typeof(album)='object' then
  select jsonb_agg(v.value) into album from jsonb_each(album) v;
 end if;
 if jsonb_typeof(album) is distinct from 'array'
 then raise exception 'Álbum do Duardin indisponível';end if;

 if (select count(*) from public.chaotic_preview_3x3_allies a
      where a.lobby_id=new.lobby_id and a.actor_id=new.actor_id)<>3
 then raise exception 'Formação Duardin incompleta';end if;
 for slot_row in
  select * from public.chaotic_preview_3x3_allies
  where lobby_id=new.lobby_id and actor_id=new.actor_id order by position
 loop
  if slot_row.deck_slot is distinct from ally.deck_slot
   or deck->'criaturas'->>(slot_row.position-1) is distinct from slot_row.creature_instance_id
  then raise exception 'Deck do Duardin diverge da formação congelada';end if;
  select count(*),min(v.value::text)::jsonb into count_cards,card
  from jsonb_array_elements(album) v
  where v.value->>'id'=slot_row.creature_instance_id and v.value->>'tipoCarta'='Criatura';
  if count_cards<>1 or card->>'nome' is distinct from slot_row.creature_name
  then raise exception 'Criatura da formação Duardin não confere com o álbum';end if;
  if lower(btrim(coalesce(card->>'tribo','Azul'))) is distinct from 'azul'
  then raise exception 'Formação Duardin deve ser da tribo Azul';end if;
  if slot_row.position<>new.position then
   -- The current 16 catalog creatures are all Blue non-leaders.
   if not exists(select 1 from public.chaotic_preview_card_reference c
    where c.kind='creature' and c.card_id~'^(1[0-6]|[1-9])$' and c.card_name=slot_row.creature_name)
   then raise exception 'Formação Duardin exige um único líder Azul';end if;
   continue;
  end if;
  if lower(btrim(coalesce(nullif(card->>'tipo',''),nullif(card->>'tipoClasse',''),'Líder'))) not in('líder','lider')
  then raise exception 'Duardin deve ocupar a formação como líder Azul';end if;
  stats:=card->'stats';
  if jsonb_typeof(stats) is distinct from 'object'
  then raise exception 'DNA do Duardin indisponível';end if;
  for field in select * from (values
   ('c','coragem',0),('p','poder',0),('s','sabedoria',0),('v','velocidade',0),('e','energia',15)
  ) as fields(short_key,catalog_key,min_value)
  loop
   trait:=stats->>field.short_key;
   if trait is null or trait !~ '^[0-9]{1,3}$' then raise exception 'DNA do Duardin inválido';end if;
   if trait::integer not between field.min_value and (model.creature_stats->>field.catalog_key)::integer
    or trait::integer%5<>0 then raise exception 'DNA do Duardin fora da faixa';end if;
   dna:=dna||jsonb_build_object(field.short_key,trait::integer);
  end loop;
 end loop;
 if (dna->>'e')::integer is distinct from new.hp_initial or new.hp_initial is distinct from new.hp_max
 then raise exception 'Energia do Duardin diverge do DNA';end if;
 insert into chaotic_internal.duardin_3x3_identity(lobby_id,actor_id,position,creature_instance_id,dna,formation)
 values(new.lobby_id,new.actor_id,new.position,new.creature_instance_id,dna,
  chaotic_internal.duardin_3x3_formation(new.lobby_id,new.actor_id));
 return new;
end;
$fn$;
revoke all on function chaotic_internal.capture_duardin_3x3_identity() from public,anon,authenticated;
create trigger chaotic_capture_duardin_3x3_identity
 after insert on public.chaotic_preview_3x3_hp_wallets
 for each row when (new.creature_name='Duardin')
 execute function chaotic_internal.capture_duardin_3x3_identity();

create function chaotic_internal.assert_duardin_3x3_champion(p_hp public.chaotic_preview_3x3_hp_wallets)
returns void language plpgsql stable security invoker set search_path=''
as $fn$
begin
 if p_hp.creature_name is distinct from 'Duardin'
  or not exists(select 1 from chaotic_internal.duardin_3x3_identity s
   where s.lobby_id=p_hp.lobby_id and s.actor_id=p_hp.actor_id and s.position=p_hp.position
    and s.creature_instance_id=p_hp.creature_instance_id
    and (s.dna->>'e')::integer=p_hp.hp_initial and p_hp.hp_max=p_hp.hp_initial
    and s.formation=chaotic_internal.duardin_3x3_formation(p_hp.lobby_id,p_hp.actor_id))
 then raise exception 'Snapshot validado de formação e DNA do Duardin indisponível';end if;
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_3x3_champion(public.chaotic_preview_3x3_hp_wallets)
 from public,anon,authenticated;

create function chaotic_internal.assert_duardin_3x3_combatants(
 p_turn integer,
 p_attacker public.chaotic_preview_3x3_hp_wallets,
 p_defender public.chaotic_preview_3x3_hp_wallets
) returns void language plpgsql stable security invoker set search_path=''
as $fn$
begin
 if not exists(
  select 1 from public.chaotic_preview_3x3_creature_element_checks c
  join public.chaotic_preview_3x3_allies a
   on a.lobby_id=c.lobby_id and a.actor_id=c.attacker_id and a.position=c.attacker_slot
   and a.creature_instance_id=c.attacker_creature_instance_id and a.creature_name=c.attacker_creature_name
  join public.chaotic_preview_3x3_allies d
   on d.lobby_id=c.lobby_id and d.actor_id=c.defender_id and d.position=c.defender_slot
   and d.creature_instance_id=c.defender_creature_instance_id and d.creature_name=c.defender_creature_name
  where c.lobby_id=p_attacker.lobby_id and c.lobby_id=p_defender.lobby_id and c.turn_no=p_turn
   and c.attacker_id=p_attacker.actor_id and c.defender_id=p_defender.actor_id
   and c.attacker_slot=p_attacker.position and c.defender_slot=p_defender.position
   and c.attacker_creature_instance_id=p_attacker.creature_instance_id
   and c.defender_creature_instance_id=p_defender.creature_instance_id
   and c.attacker_creature_name=p_attacker.creature_name and c.defender_creature_name=p_defender.creature_name
   and (p_attacker.creature_name<>'Duardin' or c.attacker_base_elements='["fogo","terra"]'::jsonb)
   and (p_defender.creature_name<>'Duardin' or c.defender_base_elements='["fogo","terra"]'::jsonb)
 ) then raise exception 'Combatentes do evento Duardin divergem da formação';end if;
 if p_attacker.creature_name='Duardin' then
  perform chaotic_internal.assert_duardin_3x3_champion(p_attacker);
 end if;
 if p_defender.creature_name='Duardin' then
  perform chaotic_internal.assert_duardin_3x3_champion(p_defender);
 end if;
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_3x3_combatants(
 integer,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets
) from public,anon,authenticated;
-- Resolving callers hold the match lock before looking up this own-side
-- protector. The damage source decides which reactions it supports.
create or replace function chaotic_internal.duardin_3x3_protector(
 p_attacker public.chaotic_preview_3x3_hp_wallets,p_turn integer
) returns public.chaotic_preview_3x3_allies
language plpgsql security invoker set search_path=''
as $fn$
declare
 protector public.chaotic_preview_3x3_allies;
 protector_hp public.chaotic_preview_3x3_hp_wallets;
begin
 if exists(select 1 from public.chaotic_preview_3x3_training_attack_locks k
  where k.lobby_id=p_attacker.lobby_id and k.defender_id=p_attacker.actor_id
   and k.catalog_attack_id='107' and k.last_blocked_turn>=p_turn)
 then return null;end if;
 if (select count(*) from public.chaotic_preview_3x3_allies a
  where a.lobby_id=p_attacker.lobby_id and a.actor_id=p_attacker.actor_id and a.creature_name='Duardin')>1
 then raise exception 'Formação contém mais de um Duardin';end if;
 select a.* into protector from public.chaotic_preview_3x3_allies a
 join public.chaotic_preview_3x3_hp_wallets h
  on h.lobby_id=a.lobby_id and h.actor_id=a.actor_id and h.position=a.position
  and h.creature_instance_id=a.creature_instance_id and h.creature_name=a.creature_name
 join public.chaotic_preview_3x3_face_states f
  on f.lobby_id=a.lobby_id and f.actor_id=a.actor_id and f.position=a.position
 where a.lobby_id=p_attacker.lobby_id and a.actor_id=p_attacker.actor_id
  and a.creature_name='Duardin' and a.remaining_tokens>0 and h.hp_remaining>0 and f.face_up
 for update of a,h,f;
 if found then
  select * into protector_hp from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=protector.lobby_id and actor_id=protector.actor_id and position=protector.position;
  perform chaotic_internal.assert_duardin_3x3_champion(protector_hp);
 end if;
 return protector;
end;
$fn$;
revoke all on function chaotic_internal.duardin_3x3_protector(public.chaotic_preview_3x3_hp_wallets,integer)
 from public,anon,authenticated;

commit;
