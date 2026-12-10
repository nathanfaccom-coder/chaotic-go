-- STAGING ONLY. Install after the 105 pilot and existing 101 training RPC.
begin;
do $guard$
begin
 if md5(pg_get_functiondef('public.chaotic_apply_preview_3x3_training_acid_101(uuid,integer)'::regprocedure))
  is distinct from '74620d95afc8598583863b42d208fd7d'
 then raise exception 'A RPC 101 mudou; revise a integração Duardin';end if;
end $guard$;

-- Only 101's entire unmodified native attack may be prevented here.
-- Keep the previous Vento Forte and ordinary damage cases.
alter table public.chaotic_preview_3x3_training_damage_events
 drop constraint chaotic_preview_3x3_training_elemental_hp_after,
 add constraint chaotic_preview_3x3_training_elemental_hp_after check(
  hp_after=greatest(0,hp_before-base_damage-bonus_damage-elemental_bonus_damage+duardin_prevented_damage)
  and hp_after between 0 and 500
  and (duardin_prevented_damage=0 or (
   bonus_damage=0 and immunity_prevented_damage=0 and hp_before=hp_after and damage_dealt=0
   and not optional_reveal_pending and effects_fully_resolved
   and ((catalog_attack_id='105' and base_damage=5 and elemental_bonus_damage=0 and duardin_prevented_damage=5)
    or (catalog_attack_id='101' and base_damage=10 and duardin_prevented_damage=10+elemental_bonus_damage))
 )));

create table chaotic_internal.duardin_101_intents (
 lobby_id uuid not null,
 turn_no integer not null,
 attacker_id uuid not null,
 defender_id uuid not null,
 attack_instance text not null,
 attacker_slot smallint not null check(attacker_slot between 4 and 6),
 attacker_instance text not null,
 defender_slot smallint not null check(defender_slot between 4 and 6),
 defender_instance text not null,
 protector_slot smallint not null check(protector_slot between 4 and 6),
 protector_instance text not null,
 protector_tokens smallint not null check(protector_tokens between 1 and 20),
 raw_damage smallint not null check(raw_damage in (10,15,20)),
 choice text not null check(choice in ('duardin_proteger','duardin_refletir','pass')),
 reflection_response text check(reflection_response in ('duardin_proteger','pass')),
 reflection_protector_slot smallint check(reflection_protector_slot between 4 and 6),
 reflection_protector_instance text,
 reflection_protector_tokens smallint check(reflection_protector_tokens between 1 and 20),
 settled boolean not null default false,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no)
  references public.chaotic_preview_3x3_defense_windows(lobby_id,turn_no) on delete cascade,
 check(attacker_id<>defender_id),
 check(choice<>'duardin_refletir' or (protector_slot=defender_slot
  and protector_instance=defender_instance and protector_tokens>=2)),
 check(reflection_response is null or choice='duardin_refletir'),
 check((reflection_response is not distinct from 'duardin_proteger'
   and reflection_protector_slot is not null and reflection_protector_instance is not null
   and reflection_protector_tokens is not null)
  or (reflection_response is distinct from 'duardin_proteger'
   and reflection_protector_slot is null and reflection_protector_instance is null
   and reflection_protector_tokens is null))
);
alter table chaotic_internal.duardin_101_intents enable row level security;
revoke all on chaotic_internal.duardin_101_intents from public,anon,authenticated;

create table chaotic_internal.duardin_101_reflections (
 lobby_id uuid not null,
 turn_no integer not null,
 raw_damage smallint not null check(raw_damage in (10,15,20)),
 hp_before integer not null check(hp_before between 1 and 500),
 prevented_damage integer not null default 0 check(prevented_damage in (0,2*raw_damage)),
 hp_after integer generated always as (greatest(0,hp_before-2*raw_damage+prevented_damage)) stored,
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references chaotic_internal.duardin_101_intents(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_101_reflections enable row level security;
revoke all on chaotic_internal.duardin_101_reflections from public,anon,authenticated;

create or replace view chaotic_internal.duardin_3x3_reflection_events as
 select r.lobby_id,r.turn_no,'105'::text as catalog_attack_id,
  i.attacker_id,i.defender_id,i.attacker_slot,i.target_slot as defender_slot,
  i.attacker_instance,i.target_instance as defender_instance,i.attack_instance,i.raw_damage,
  r.hp_before,r.hp_after,r.damage_events_before,r.prevented_damage,(i.state='settled') as settled
 from chaotic_internal.duardin_105_reflections r
 join chaotic_internal.duardin_105_intents i using(lobby_id,turn_no)
 where i.choice='duardin_refletir' and i.state in ('pending','settled')
 union all
 select r.lobby_id,r.turn_no,'101'::text,
  i.attacker_id,i.defender_id,i.attacker_slot,i.defender_slot,
  i.attacker_instance,i.defender_instance,i.attack_instance,i.raw_damage::integer,
  r.hp_before,r.hp_after,r.damage_events_before,r.prevented_damage,i.settled
 from chaotic_internal.duardin_101_reflections r
 join chaotic_internal.duardin_101_intents i using(lobby_id,turn_no)
 where i.choice='duardin_refletir' and i.raw_damage=r.raw_damage;


-- Factored from the existing 101 RPC. Both the defense quote and the
-- settlement validate the same paid attack and natural-element calculation.
create function chaotic_internal.duardin_101_attack_context(
 p_lobby_id uuid,p_expected_turn integer,p_defender_preview boolean
) returns table(
 source public.chaotic_preview_3x3_hp_wallets,
 target public.chaotic_preview_3x3_hp_wallets,
 attack_instance text,
 native_bonus integer
) language plpgsql security invoker set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 requester uuid:=actor;
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 w public.chaotic_preview_3x3_defense_windows;
 contact public.chaotic_preview_3x3_contact_intents;
 proj public.chaotic_preview_3x3_attack_projections;
 paid public.chaotic_preview_3x3_attack_spends;
 meta public.chaotic_preview_3x3_elemental_inspections;
 creature public.chaotic_preview_3x3_creature_element_checks;
 gear public.chaotic_preview_3x3_private_equipment_checks;
 hp_def public.chaotic_preview_3x3_hp_wallets;
 hp_att public.chaotic_preview_3x3_hp_wallets;
 damage_points integer;
 elemental_bonus integer;
 actor_ally public.chaotic_preview_3x3_allies;
 actor_deck jsonb;
 actual_elements jsonb;
 element_count integer;
 fire_granted boolean;
 water_granted boolean;
 expected_name text;
 expected_cost integer;
begin
 if actor is null then raise exception 'Faça login';end if;
 if p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de dano de treino inválido';end if;
 select * into m from public.chaotic_match_turns
  where lobby_id=p_lobby_id for update;
 if not found or m.status<>'active' or m.turn_no<>p_expected_turn
   or requester not in(m.host_id,m.guest_id)
   or (not p_defender_preview and m.current_player is distinct from requester)
   or (p_defender_preview and m.current_player is not distinct from requester)
 then raise exception 'Somente o participante autorizado no turno ativo';end if;
 actor:=m.current_player;
 select * into l from public.chaotic_lobbies where id=p_lobby_id;
 if not found or l.mode<>'3x3' or l.status<>'ready' or l.expires_at<=now()
  or l.host_id is distinct from m.host_id or l.guest_id is distinct from m.guest_id
 then raise exception 'Sala de treino 3x3 inválida';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found or w.attacker_id is distinct from actor
   or w.defender_id is distinct from
    (case when actor=m.host_id then m.guest_id else m.host_id end)
   or w.status is distinct from (case when p_defender_preview then 'awaiting_defender' else 'defender_passed_preview' end)
   or (w.defender_passed_at is null) is distinct from p_defender_preview
 then raise exception 'O defensor precisa passar a reação de treino antes do dano';end if;
 if exists(select 1 from public.chaotic_preview_3x3_training_damage_events
  where lobby_id=p_lobby_id and turn_no=p_expected_turn)
 then raise exception 'Dano já debitado neste turno (antirreplay)';end if;
 select * into contact from public.chaotic_preview_3x3_contact_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 select * into proj from public.chaotic_preview_3x3_attack_projections
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 select * into paid from public.chaotic_preview_3x3_attack_spends
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if contact.lobby_id is null or proj.lobby_id is null or paid.lobby_id is null
  or contact.attacker_id is distinct from actor
  or contact.defender_id is distinct from w.defender_id
  or contact.attacker_slot is distinct from w.attacker_slot
  or contact.defender_slot is distinct from w.defender_slot
  or contact.damage_applied or contact.official_match_modified
  or proj.actor_id is distinct from actor
  or proj.defender_id is distinct from w.defender_id
  or proj.attacker_slot is distinct from w.attacker_slot
  or proj.defender_slot is distinct from w.defender_slot
  or proj.attack_instance_id is distinct from w.attack_instance_id
  or paid.actor_id is distinct from actor
  or paid.attack_instance_id is distinct from w.attack_instance_id
  or paid.attack_instance_id is distinct from proj.attack_instance_id
  or paid.training_attack_cost is distinct from w.training_attack_cost
  or not paid.training_points_paid or not paid.training_card_spent
  or paid.training_damage_applied or paid.official_match_modified
 then raise exception 'Contato, ataque ou pagamento de treino divergente';end if;
 if proj.catalog_attack_id<>'101' then
  raise exception 'Somente Ácido Gástrico 101 é suportado por esta função elemental';end if;
 damage_points:=10;
 expected_name:='Ácido Gástrico';
 expected_cost:=3;
 if proj.attack_name is distinct from expected_name
  or proj.base_damage is distinct from damage_points
  or proj.attack_cost is distinct from expected_cost
  or paid.catalog_attack_id is distinct from proj.catalog_attack_id
  or paid.training_attack_cost is distinct from expected_cost
  or proj.defender_hp_before is distinct from contact.defender_hp_at_contact
 then raise exception 'Dados do Ácido Gástrico divergentes do catálogo original';end if;
 if not exists(select 1 from public.chaotic_preview_card_reference c
  where c.kind='attack' and c.card_id=proj.catalog_attack_id
   and c.card_name=expected_name
   and c.base_damage=damage_points and c.attack_cost=expected_cost)
 then raise exception 'Referência canônica do Ácido Gástrico ausente';end if;
 select * into meta from public.chaotic_preview_3x3_elemental_inspections
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 select * into creature from public.chaotic_preview_3x3_creature_element_checks
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if meta.lobby_id is null or creature.lobby_id is null
  or meta.attack_instance_id is distinct from w.attack_instance_id
  or meta.catalog_attack_id is distinct from proj.catalog_attack_id
  or meta.base_damage is distinct from damage_points
  or meta.special_resolution<>'none'
  or meta.fire_component<>5 or meta.water_component<>5
  or meta.earth_component<>0 or meta.air_component<>0
  or meta.attacker_id is distinct from actor
  or meta.defender_id is distinct from w.defender_id
  or creature.attacker_id is distinct from actor
  or creature.defender_id is distinct from w.defender_id
  or creature.attacker_slot is distinct from w.attacker_slot
  or creature.defender_slot is distinct from w.defender_slot
  or creature.official_match_modified or creature.final_damage_calculated
 then raise exception 'Componentes ou criaturas não validados no catálogo';end if;
 select * into gear from public.chaotic_preview_3x3_private_equipment_checks
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if gear.lobby_id is null or gear.defender_id is distinct from w.defender_id
  or gear.defender_slot is distinct from w.defender_slot
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null
 then raise exception 'Resolva a defesa: somente defensor SEM equipamento é elegível';end if;
 select * into hp_att from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=actor and position=w.attacker_slot for update;
 select * into hp_def from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=w.defender_id and position=w.defender_slot for update;
 if hp_att.lobby_id is null or hp_def.lobby_id is null
  or hp_att.creature_instance_id is distinct from contact.attacker_creature_instance_id
  or hp_def.creature_instance_id is distinct from contact.defender_creature_instance_id
  or hp_att.creature_instance_id is distinct from creature.attacker_creature_instance_id
  or hp_def.creature_instance_id is distinct from creature.defender_creature_instance_id
  or hp_att.hp_remaining is distinct from contact.attacker_hp_at_contact
  or hp_def.hp_remaining is distinct from contact.defender_hp_at_contact
  or hp_att.hp_remaining<1 or hp_def.hp_remaining<1
  or hp_def.damage_events>=120
 then raise exception 'HP alterado ou criatura diferente do contato';end if;
 -- Strict subset: original/native Fire and Water only. Dynamic element sources,
 -- Naty progression and attacker gear are not yet resolved by 3x3 training.
 select * into actor_ally from public.chaotic_preview_3x3_allies
  where lobby_id=p_lobby_id and actor_id=actor and position=w.attacker_slot;
 if actor_ally.lobby_id is null
  or actor_ally.creature_name is distinct from creature.attacker_creature_name
  or actor_ally.creature_instance_id is distinct from creature.attacker_creature_instance_id
  or actor_ally.creature_name='Naty'
 then raise exception 'Atacante elemental não está na formação básica elegível';end if;
 select g.data into actor_deck from public.chaotic_game_nodes g
  where g.user_id=actor
   and g.node_path in('decks/3x3_slot_'||actor_ally.deck_slot::text,
                      'decks/3x3_'||actor_ally.deck_slot::text)
  order by (g.node_path='decks/3x3_slot_'||actor_ally.deck_slot::text) desc
  limit 1 for update;
 if actor_deck is null
  or pg_catalog.jsonb_typeof(actor_deck->'criaturas')<>'array'
  or actor_deck->'criaturas'->>(w.attacker_slot-1)
       is distinct from actor_ally.creature_instance_id
  or (actor_deck ? 'equipamentos'
    and pg_catalog.jsonb_typeof(actor_deck->'equipamentos')<>'array')
  or nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null')
      is not null
 then raise exception 'Ácido Gástrico no treino requer atacante sem equipamento e Deck original íntegro';end if;
 select count(*),min(c.creature_elements::text)::jsonb
  into element_count,actual_elements
 from public.chaotic_preview_card_reference c
 where c.kind='creature' and c.card_name=actor_ally.creature_name;
 if element_count<>1 or actual_elements is distinct from creature.attacker_base_elements
   or pg_catalog.jsonb_typeof(actual_elements)<>'array'
 then raise exception 'Elementos naturais do atacante divergentes do catálogo original';end if;
 fire_granted:=actual_elements ? 'fogo';
 water_granted:=actual_elements ? 'agua';
 if creature.fire_base_match is distinct from fire_granted
  or creature.water_base_match is distinct from water_granted
  or creature.earth_base_match or creature.air_base_match
 then raise exception 'Comparação de componentes elementais inconsistente';end if;
 elemental_bonus:=5*fire_granted::integer+5*water_granted::integer;
 return query select hp_att,hp_def,w.attack_instance_id,elemental_bonus;
end;
$fn$;
revoke all on function chaotic_internal.duardin_101_attack_context(uuid,integer,boolean)
 from public,anon,authenticated;

create function public.chaotic_preview_duardin_101_protection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 w public.chaotic_preview_3x3_defense_windows;
 i chaotic_internal.duardin_101_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 can_reflect boolean;
begin
 if p_choice is not null and p_choice not in('duardin_proteger','duardin_refletir','pass')
 then raise exception 'Escolha inválida para Ácido Gástrico';end if;
 if actor is null or p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de proteção 101 inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Somente o defensor pode escolher a proteção 101';end if;
 select * into i from chaotic_internal.duardin_101_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if found and i.defender_id=actor then
  if p_choice is not null and i.choice is distinct from p_choice
  then raise exception 'A resposta ao Ácido Gástrico já foi reservada';end if;
  return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',i.choice);
 end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is not distinct from actor
 then raise exception 'Somente o defensor no turno ativo pode escolher a proteção 101';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if not found or w.status is distinct from 'awaiting_defender' or w.defender_passed_at is not null
  or w.attacker_id is distinct from m.current_player or w.defender_id is distinct from actor
 then raise exception 'Janela de proteção 101 encerrada';end if;
 if exists(select 1 from public.chaotic_preview_3x3_attack_spends p
  where p.lobby_id=p_lobby_id and p.turn_no=p_expected_turn and p.actor_id=w.attacker_id
   and p.attack_instance_id=w.attack_instance_id and p.catalog_attack_id='101')
 then
  select * into dst from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=p_lobby_id and actor_id=actor and position=w.defender_slot;
  if dst.hp_remaining>0 then
   protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);
  end if;
 end if;
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra Ácido Gástrico indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 select * into attack from chaotic_internal.duardin_101_attack_context(p_lobby_id,p_expected_turn,true);
 src:=attack.source;
 dst:=attack.target;
 perform chaotic_internal.assert_duardin_3x3_combatants(p_expected_turn,src,dst);
 can_reflect:=protector.position=dst.position and protector.creature_instance_id=dst.creature_instance_id
  and protector.remaining_tokens>=2 and src.damage_events<120;
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
   'target_slot',dst.position,'raw_damage',10+attack.native_bonus,'tokens',protector.remaining_tokens,
   'reflect_available',can_reflect);
 end if;
 if p_choice='duardin_refletir' and can_reflect is not true
 then raise exception 'Contra-ataque 101 indisponível';end if;
 insert into chaotic_internal.duardin_101_intents(
  lobby_id,turn_no,attacker_id,defender_id,attack_instance,
  attacker_slot,attacker_instance,defender_slot,defender_instance,
  protector_slot,protector_instance,protector_tokens,raw_damage,choice
 ) values(p_lobby_id,p_expected_turn,src.actor_id,dst.actor_id,attack.attack_instance,
  src.position,src.creature_instance_id,dst.position,dst.creature_instance_id,
  protector.position,protector.creature_instance_id,protector.remaining_tokens,10+attack.native_bonus,p_choice);
 perform public.chaotic_pass_preview_3x3_defense(p_lobby_id,p_expected_turn);
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_101_protection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_101_protection(uuid,integer,text) to authenticated;

create function chaotic_internal.assert_duardin_101_reservation(
 p_intent chaotic_internal.duardin_101_intents,
 p_source public.chaotic_preview_3x3_hp_wallets,
 p_target public.chaotic_preview_3x3_hp_wallets,
 p_attack_instance text,p_native_bonus integer
) returns void language plpgsql stable security invoker set search_path=''
as $fn$
begin
 if p_intent.settled or p_intent.attacker_id is distinct from p_source.actor_id
  or p_intent.defender_id is distinct from p_target.actor_id
  or p_intent.attacker_slot is distinct from p_source.position
  or p_intent.defender_slot is distinct from p_target.position
  or p_intent.attacker_instance is distinct from p_source.creature_instance_id
  or p_intent.defender_instance is distinct from p_target.creature_instance_id
  or p_intent.attack_instance is distinct from p_attack_instance
  or p_intent.raw_damage is distinct from 10+p_native_bonus
  or (p_intent.choice='duardin_refletir' and p_source.damage_events>=120)
 then raise exception 'Reserva Duardin diverge do ataque 101';end if;
 perform chaotic_internal.assert_duardin_3x3_combatants(p_intent.turn_no,p_source,p_target);
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_101_reservation(
 chaotic_internal.duardin_101_intents,public.chaotic_preview_3x3_hp_wallets,
 public.chaotic_preview_3x3_hp_wallets,text,integer
) from public,anon,authenticated;

create function public.chaotic_preview_duardin_101_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_101_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
begin
 if p_choice is not null and p_choice not in('duardin_proteger','pass')
 then raise exception 'Escolha inválida para dano refletido';end if;
 if actor is null or p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Reação à reflexão inválida';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Somente o atacante pode responder à reflexão';end if;
 select * into i from chaotic_internal.duardin_101_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if i.attacker_id=actor and i.reflection_response is not null then
  if p_choice is not null and p_choice is distinct from i.reflection_response
  then raise exception 'A resposta à reflexão já foi reservada';end if;
  return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',i.reflection_response);
 end if;
 if m.current_player is distinct from actor
 then raise exception 'Somente o atacante pode responder à reflexão';end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
 then raise exception 'O turno da reflexão não está ativo';end if;
 if not i.settled and i.choice='duardin_refletir' then
  select * into attack from chaotic_internal.duardin_101_attack_context(p_lobby_id,p_expected_turn,false);
  src:=attack.source;
  perform chaotic_internal.assert_duardin_101_reservation(i,src,attack.target,attack.attack_instance,attack.native_bonus);
  protector:=chaotic_internal.duardin_3x3_protector(src,p_expected_turn);
 end if;
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra reflexão indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
   'target_slot',src.position,'raw_damage',2*i.raw_damage,'tokens',protector.remaining_tokens);
 end if;
 update chaotic_internal.duardin_101_intents
 set reflection_response=p_choice,
  reflection_protector_slot=case when p_choice='duardin_proteger' then protector.position end,
  reflection_protector_instance=case when p_choice='duardin_proteger' then protector.creature_instance_id end,
  reflection_protector_tokens=case when p_choice='duardin_proteger' then protector.remaining_tokens end
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_101_reflection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_101_reflection(uuid,integer,text) to authenticated;

-- The owned 101 resolver writes its verified damage receipt before the HP
-- transition. A knockout must match that receipt and the frozen contact.
create function chaotic_internal.duardin_101_knockout_matches(
 p_old public.chaotic_preview_3x3_hp_wallets,
 p_new public.chaotic_preview_3x3_hp_wallets,
 p_window public.chaotic_preview_3x3_defense_windows
) returns boolean language sql stable security invoker set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_preview_3x3_training_damage_events e
  join public.chaotic_preview_3x3_contact_intents c using(lobby_id,turn_no)
  where e.lobby_id=p_window.lobby_id and e.turn_no=p_window.turn_no
   and e.attack_instance_id=p_window.attack_instance_id and e.catalog_attack_id='101'
   and e.attacker_id=p_window.attacker_id and e.defender_id=p_window.defender_id
   and e.attacker_slot=p_window.attacker_slot and e.defender_slot=p_window.defender_slot
   and c.attacker_id=e.attacker_id and c.defender_id=e.defender_id
   and c.attacker_slot=e.attacker_slot and c.defender_slot=e.defender_slot
   and c.defender_creature_instance_id=p_old.creature_instance_id
   and c.defender_hp_at_contact=p_old.hp_remaining
   and e.lobby_id=p_new.lobby_id and e.defender_id=p_new.actor_id and e.defender_slot=p_new.position
   and e.hp_before=p_old.hp_remaining and e.hp_after=p_new.hp_remaining and e.hp_after=0
   and e.damage_dealt=p_old.hp_remaining and e.duardin_prevented_damage=0
   and e.base_damage=10 and p_old.hp_remaining between 1 and 10+e.elemental_bonus_damage
   and e.training_only and not e.official_hp_changed and not e.official_match_modified
   and e.effects_fully_resolved and not e.optional_reveal_pending
 )
$fn$;
revoke all on function chaotic_internal.duardin_101_knockout_matches(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,
 public.chaotic_preview_3x3_defense_windows
) from public,anon,authenticated;

-- Extend the installed owned-card branch. Both staged functions are
-- fingerprinted after the 105 pilot so borrowed and reflection guards stay intact.
do $acid_knockout$
declare
 ko text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 audit text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 old_ko_catalog constant text:=$patch$or paid.catalog_attack_id<>'105'$patch$;
 old_ko_damage constant text:='or new.hp_remaining is distinct from greatest(0,old.hp_remaining-5)';
 old_ko_insert constant text:=' insert into public.chaotic_preview_3x3_training_knockouts(';
 old_ko_columns constant text:='defender_creature_instance_id,defender_creature_name,attack_instance_id,hp_before';
 old_ko_values constant text:='new.creature_instance_id,new.creature_name,w.attack_instance_id,old.hp_remaining';
 old_ko_terminal constant text:='if n=3 and dead_count=3 and not exists(';
 old_audit_ko constant text:=$patch$and ko.catalog_attack_id='105'$patch$;
 old_audit_paid constant text:=$patch$and paid.actor_id=actor and paid.catalog_attack_id='105'$patch$;
 old_audit_proof constant text:=E'    and paid.training_points_paid and paid.training_card_spent\n ) into owned_ok;';
 audit_proof constant text:=$patch$    and paid.training_points_paid and paid.training_card_spent
    and (ko.catalog_attack_id='105' or (
     paid.training_damage_applied and paid.resolution_status='training_elemental_acid_101_native_only'
     and exists(
      select 1 from public.chaotic_preview_3x3_training_damage_events e
      where e.lobby_id=ko.lobby_id and e.turn_no=ko.turn_no
       and e.catalog_attack_id=ko.catalog_attack_id and e.attack_instance_id=ko.attack_instance_id
       and e.attack_instance_id=w.attack_instance_id and e.attacker_id=ko.attacker_id and e.defender_id=ko.defender_id
       and e.attacker_slot=w.attacker_slot and e.defender_slot=ko.defender_slot
       and e.hp_before=ko.hp_before and e.hp_after=0 and e.damage_dealt=ko.hp_before
       and e.duardin_prevented_damage=0 and e.training_only
       and not e.official_hp_changed and not e.official_match_modified
       and e.effects_fully_resolved and not e.optional_reveal_pending
     )
    ))
 ) into owned_ok;$patch$;
begin
 if md5(ko) is distinct from '0d134718e89d354b4ac88ab5a444a8c8'
  or md5(audit) is distinct from '00e200353ccc5a1e07b81d860ac29c6d'
  or strpos(ko,old_ko_catalog)=0 or strpos(ko,old_ko_damage)=0
  or strpos(ko,old_ko_insert)=0 or strpos(ko,old_ko_columns)=0 or strpos(ko,old_ko_values)=0 or strpos(ko,old_ko_terminal)=0
  or strpos(audit,old_audit_ko)=0 or strpos(audit,old_audit_paid)=0 or strpos(audit,old_audit_proof)=0
 then raise exception 'Os triggers 3x3 mudaram; revise os nocautes do ataque 101';end if;
 ko:=replace(ko,old_ko_catalog,$patch$or paid.catalog_attack_id not in('101','105')$patch$);
 ko:=replace(ko,old_ko_damage,$patch$or (paid.catalog_attack_id='105'
  and new.hp_remaining is distinct from greatest(0,old.hp_remaining-5))$patch$);
 ko:=replace(ko,old_ko_insert,$patch$ if paid.catalog_attack_id='101'
  and not chaotic_internal.duardin_101_knockout_matches(old,new,w)
 then raise exception 'Nocaute de Ácido Gástrico sem recibo de dano validado';end if;
 insert into public.chaotic_preview_3x3_training_knockouts($patch$);
 ko:=replace(ko,old_ko_columns,'defender_creature_instance_id,defender_creature_name,attack_instance_id,catalog_attack_id,hp_before');
 ko:=replace(ko,old_ko_values,'new.creature_instance_id,new.creature_name,w.attack_instance_id,paid.catalog_attack_id,old.hp_remaining');
 ko:=replace(ko,old_ko_terminal,$patch$if paid.catalog_attack_id='105' and n=3 and dead_count=3 and not exists($patch$);
 execute ko;
 audit:=replace(audit,old_audit_ko,$patch$and ko.catalog_attack_id in('101','105')$patch$);
 audit:=replace(audit,old_audit_paid,'and paid.actor_id=actor and paid.catalog_attack_id=ko.catalog_attack_id');
 execute replace(audit,old_audit_proof,audit_proof);
end $acid_knockout$;

create or replace function public.chaotic_apply_preview_3x3_training_acid_101(
 p_lobby_id uuid,p_expected_turn integer
) returns public.chaotic_preview_3x3_training_damage_events
language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_101_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 event_row public.chaotic_preview_3x3_training_damage_events;
 prevented integer:=0;
 reflected integer:=0;
 reflection_prevented integer:=0;
 after_hp integer;
 source_after_hp integer;
 plan jsonb;
 defeated_teams uuid[];
 defeated uuid;
begin
 if actor is null then raise exception 'Faça login';end if;
 if p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de dano de treino inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into i from chaotic_internal.duardin_101_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if i.settled and i.attacker_id=actor then
  select * into event_row from public.chaotic_preview_3x3_training_damage_events e
   where e.lobby_id=i.lobby_id and e.turn_no=i.turn_no and e.catalog_attack_id='101'
    and e.attack_instance_id=i.attack_instance and e.attacker_id=i.attacker_id
    and e.defender_id=i.defender_id and e.attacker_slot=i.attacker_slot
    and e.defender_slot=i.defender_slot;
  if found then return event_row;end if;
  raise exception 'Recibo da proteção 101 indisponível';
 end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is distinct from actor
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into attack from chaotic_internal.duardin_101_attack_context(p_lobby_id,p_expected_turn,false);
 src:=attack.source;
 dst:=attack.target;
 if i.lobby_id is not null then
  perform chaotic_internal.assert_duardin_101_reservation(i,src,dst,attack.attack_instance,attack.native_bonus);
  if i.choice<>'pass' then
   protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);
   if protector.lobby_id is null or protector.position is distinct from i.protector_slot
    or protector.creature_instance_id is distinct from i.protector_instance
    or protector.remaining_tokens is distinct from i.protector_tokens
   then raise exception 'Reação 101 mudou antes da liquidação';end if;
   plan:=chaotic_internal.plan_duardin_reaction(i.raw_damage,dst.hp_remaining,src.hp_remaining,
    protector.remaining_tokens,'combat',true,true,true,false,protector.position=dst.position,false,true,i.choice);
   if plan->>'valid_input' is distinct from 'true' or plan->>'choice_accepted' is distinct from 'true'
   then raise exception 'Escolha 101 indisponível';end if;
   update public.chaotic_preview_3x3_allies set remaining_tokens=(plan->>'tokens_after')::smallint,updated_at=now()
    where lobby_id=p_lobby_id and actor_id=dst.actor_id and position=protector.position;
   prevented:=i.raw_damage-(plan->>'incoming_damage')::integer;
   reflected:=(plan->>'reflected_damage')::integer;
  end if;
 end if;

 if reflected>0 and i.reflection_response is distinct from 'pass' then
  protector:=chaotic_internal.duardin_3x3_protector(src,p_expected_turn);
  if i.reflection_response='duardin_proteger' then
   if protector.lobby_id is null or protector.position is distinct from i.reflection_protector_slot
    or protector.creature_instance_id is distinct from i.reflection_protector_instance
    or protector.remaining_tokens is distinct from i.reflection_protector_tokens
   then raise exception 'Proteção contra reflexão mudou';end if;
   update public.chaotic_preview_3x3_allies set remaining_tokens=remaining_tokens-1,updated_at=now()
    where lobby_id=p_lobby_id and actor_id=actor and position=protector.position;
   reflection_prevented:=reflected;
  elsif protector.lobby_id is not null then
   raise exception 'Escolha a reação ao dano refletido antes de liquidar o ataque';
  end if;
 end if;
 after_hp:=greatest(0,dst.hp_remaining-10-attack.native_bonus+prevented);
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,catalog_attack_id,base_damage,elemental_bonus_damage,
  hp_before,hp_after,damage_dealt,duardin_prevented_damage,optional_reveal_pending,effects_fully_resolved
 ) values(p_lobby_id,p_expected_turn,actor,dst.actor_id,src.position,dst.position,
  attack.attack_instance,'101',10,attack.native_bonus,dst.hp_remaining,after_hp,dst.hp_remaining-after_hp,prevented,false,true)
 returning * into event_row;
 if reflected>0 then
  insert into chaotic_internal.duardin_101_reflections(lobby_id,turn_no,raw_damage,hp_before,damage_events_before,prevented_damage)
   values(p_lobby_id,p_expected_turn,i.raw_damage,src.hp_remaining,src.damage_events,reflection_prevented)
   returning hp_after into source_after_hp;
  if reflection_prevented=0 then
   update public.chaotic_preview_3x3_hp_wallets
    set hp_remaining=source_after_hp,damage_events=damage_events+1
    where lobby_id=p_lobby_id and actor_id=actor and position=src.position;
  end if;
 end if;
 if prevented=0 then
  update public.chaotic_preview_3x3_hp_wallets
   set hp_remaining=after_hp,damage_events=damage_events+1
   where lobby_id=p_lobby_id and actor_id=dst.actor_id and position=dst.position;
 end if;
 update public.chaotic_preview_3x3_attack_spends
  set training_damage_applied=true,resolution_status='training_elemental_acid_101_native_only'
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if i.lobby_id is not null then
  update chaotic_internal.duardin_101_intents set settled=true
   where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 end if;
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=chaotic_internal.duardin_3x3_defeated_teams(p_lobby_id);
  if cardinality(defeated_teams)>0 then
   if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;
   insert into public.chaotic_preview_3x3_training_outcomes(lobby_id,decided_turn,winner_id,defeated_id,duardin_reflection)
    values(p_lobby_id,p_expected_turn,
     case when defeated=m.host_id then m.guest_id when defeated=m.guest_id then m.host_id end,
     defeated,reflected>0);
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;
  end if;
 end if;
 return event_row;
end;
$fn$;
revoke all on function public.chaotic_apply_preview_3x3_training_acid_101(uuid,integer)
 from public,anon,authenticated;
grant execute on function public.chaotic_apply_preview_3x3_training_acid_101(uuid,integer) to authenticated;
commit;
