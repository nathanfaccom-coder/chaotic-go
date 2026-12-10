-- STAGING ONLY. Depends on duardin-reaction-plan.sql and duardin-105-priority.sql.
-- Pilot supports protection and individual knockouts for owned Vento Forte only.
-- Do not install or enable capture until integration and KO tests are complete.
begin;
do $guard$ begin
 if pg_catalog.md5(pg_catalog.pg_get_functiondef('public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)'::regprocedure))
 is distinct from '6edf1778104ce00d6d9804d38f8f8e5a' then raise exception 'RPC 105 changed; merge current code first';end if;
end $guard$;
alter table public.chaotic_preview_3x3_training_damage_events add column duardin_prevented_damage integer not null default 0;
alter table public.chaotic_preview_3x3_training_damage_events drop constraint chaotic_preview_3x3_training_elemental_hp_after;
alter table public.chaotic_preview_3x3_training_damage_events add constraint chaotic_preview_3x3_training_elemental_hp_after check (hp_after=greatest(0,hp_before-base_damage-bonus_damage-elemental_bonus_damage+duardin_prevented_damage)
 and hp_after between 0 and 500
 and (duardin_prevented_damage=0 or (duardin_prevented_damage=5 and catalog_attack_id='105'
 and base_damage=5 and bonus_damage=0 and elemental_bonus_damage=0 and immunity_prevented_damage=0
 and hp_before=hp_after and damage_dealt=0 and not optional_reveal_pending and effects_fully_resolved)));
-- A reflection has its own damage and KO evidence, linked to one reserved
-- reaction. The original attack stays in the owned-attack damage ledger.
create table chaotic_internal.duardin_105_reflections (
 lobby_id uuid not null,
 turn_no integer not null,
 hp_before integer not null check(hp_before between 1 and 500),
 hp_after integer generated always as (greatest(0,hp_before-10)) stored,
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no)
  references chaotic_internal.duardin_105_intents(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_105_reflections enable row level security;
revoke all on chaotic_internal.duardin_105_reflections from public,anon,authenticated;

-- Keep the owned and borrowed KO branches intact. An active attacker can
-- reach zero HP here only through the pending, server-written reflection
-- for that exact turn, wallet, creature and transition.
do $knockout$
declare
 definition text:=pg_catalog.pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 old_guard constant text:=E' or actor=new.actor_id\n then raise exception ''Nocaute de treino exige atacante autenticado na partida'';end if;';
 new_guard constant text:=$guard$
 then raise exception 'Nocaute de treino exige atacante autenticado na partida';end if;
 if actor=new.actor_id then
  if exists(
   select 1 from chaotic_internal.duardin_105_reflections r
   join chaotic_internal.duardin_105_intents i using(lobby_id,turn_no)
   where r.lobby_id=new.lobby_id and r.turn_no=m.turn_no
    and i.state='pending' and i.choice='duardin_refletir'
    and i.attacker_id=actor and i.attacker_slot=new.position
    and i.attacker_instance=new.creature_instance_id
    and r.hp_before=old.hp_remaining and r.hp_after=new.hp_remaining
    and r.damage_events_before=old.damage_events
  )
   and new.damage_events=old.damage_events+1
   and new.creature_instance_id=old.creature_instance_id
   and new.creature_name=old.creature_name
   and new.hp_max=old.hp_max
   and exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
    where h.lobby_id=new.lobby_id and h.actor_id=actor
     and h.position<>new.position and h.hp_remaining>0)
  then return new;end if;
  raise exception 'Nocaute de treino exige atacante autenticado na partida';
 end if;$guard$;
begin
 if md5(definition) is distinct from 'e299e8de8ee8457183da7b0f0a941bfa'
  or strpos(definition,old_guard)=0 then
  raise exception 'O trigger de nocaute 3x3 mudou; revise a integração Duardin';
 end if;
 execute replace(definition,old_guard,new_guard);
end $knockout$;

create or replace function chaotic_internal.settle_duardin_105(p_lobby_id uuid,p_expected_turn integer,p_damage integer)
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare
 actor uuid:=auth.uid(); m public.chaotic_match_turns; w public.chaotic_preview_3x3_defense_windows;
 i chaotic_internal.duardin_105_intents; a public.chaotic_preview_3x3_allies;
 h public.chaotic_preview_3x3_hp_wallets; dst public.chaotic_preview_3x3_hp_wallets; src public.chaotic_preview_3x3_hp_wallets;
 plan jsonb;
begin
 if actor is null or p_damage is distinct from 5 then raise exception 'Reação inválida';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or m.status is distinct from 'active' or m.current_player is distinct from actor
 or m.turn_no is distinct from p_expected_turn then raise exception 'Turno inválido';end if;
 select * into i from chaotic_internal.duardin_105_intents where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found then return null;end if;
 if i.state is distinct from 'pending' or i.attacker_id is distinct from actor or i.raw_damage<>5
 then raise exception 'Reserva inválida ou já liquidada';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found or w.status is distinct from 'defender_passed_preview' or w.defender_passed_at is null
 or w.attacker_id is distinct from actor or w.defender_id is distinct from i.defender_id
 or w.attacker_slot is distinct from i.attacker_slot or w.defender_slot is distinct from i.target_slot
 or w.attack_instance_id is distinct from i.attack_instance
 or (i.defender_id is distinct from m.host_id and i.defender_id is distinct from m.guest_id)
 then raise exception 'Janela divergente';end if;
 if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=p_lobby_id and turn_no=p_expected_turn)
 then raise exception 'Dano já liquidado';end if;
 select * into a from public.chaotic_preview_3x3_allies where lobby_id=p_lobby_id and actor_id=i.defender_id and position=i.leader_slot for update;
 select * into h from public.chaotic_preview_3x3_hp_wallets where lobby_id=p_lobby_id and actor_id=i.defender_id and position=i.leader_slot for update;
 select * into dst from public.chaotic_preview_3x3_hp_wallets where lobby_id=p_lobby_id and actor_id=i.defender_id and position=i.target_slot for update;
 select * into src from public.chaotic_preview_3x3_hp_wallets where lobby_id=p_lobby_id and actor_id=actor and position=i.attacker_slot for update;
 if a.lobby_id is null or h.lobby_id is null or dst.lobby_id is null or src.lobby_id is null
 or a.creature_name is distinct from 'Duardin' or h.creature_name is distinct from 'Duardin'
 or a.creature_instance_id is distinct from i.leader_instance or h.creature_instance_id is distinct from i.leader_instance
 or dst.creature_instance_id is distinct from i.target_instance or src.creature_instance_id is distinct from i.attacker_instance
 or a.remaining_tokens is distinct from i.tokens_at_choice or a.remaining_tokens<i.token_cost
 or h.hp_remaining<1 or dst.hp_remaining<1 or src.hp_remaining<1 or dst.damage_events>=120 or src.damage_events>=120
 or not exists(select 1 from public.chaotic_preview_3x3_face_states f where f.lobby_id=p_lobby_id
 and f.actor_id=i.defender_id and f.position=i.leader_slot and f.face_up=true)
 then raise exception 'Identidade, energia ou fichas mudaram';end if;
 if exists(select 1 from public.chaotic_preview_3x3_training_attack_locks k where k.lobby_id=p_lobby_id and k.defender_id=w.defender_id and k.catalog_attack_id='107' and k.last_blocked_turn>=p_expected_turn) then raise exception 'Reação bloqueada no piloto por Vinha';end if;
 if i.choice='duardin_refletir' and chaotic_internal.duardin_105_reflection_supported(src,dst) is not true
 then raise exception 'Desfecho de equipe ou proteção contra reflexão fora do piloto';end if;
 plan:=chaotic_internal.plan_duardin_reaction(5,dst.hp_remaining,src.hp_remaining,a.remaining_tokens::integer,
 'combat',true,true,true,false,i.leader_slot=i.target_slot,false,true,i.choice);
 if plan->>'valid_input' is distinct from 'true' or plan->>'choice_accepted' is distinct from 'true'
 or (plan->>'token_cost')::integer is distinct from i.token_cost::integer then raise exception 'Escolha inválida';end if;
 update public.chaotic_preview_3x3_allies set remaining_tokens=(plan->>'tokens_after')::smallint,updated_at=now()
 where lobby_id=p_lobby_id and actor_id=i.defender_id and position=i.leader_slot;
 if (plan->>'reflected_damage')::integer>0 then
  insert into chaotic_internal.duardin_105_reflections(lobby_id,turn_no,hp_before,damage_events_before)
  values(p_lobby_id,p_expected_turn,src.hp_remaining,src.damage_events);
  update public.chaotic_preview_3x3_hp_wallets set hp_remaining=(plan->>'source_hp_after')::integer,damage_events=damage_events+1
  where lobby_id=p_lobby_id and actor_id=actor and position=i.attacker_slot;
 end if;
 update chaotic_internal.duardin_105_intents set state='settled' where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return plan;
end;
$fn$;
revoke all on function chaotic_internal.settle_duardin_105(uuid,integer,integer) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION public.chaotic_apply_preview_3x3_training_base_105(p_lobby_id uuid, p_expected_turn integer)
 RETURNS public.chaotic_preview_3x3_training_damage_events
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 actor uuid:=auth.uid();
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
 before_hp integer;
 after_hp integer;
 event_row public.chaotic_preview_3x3_training_damage_events;
 reaction jsonb;
begin
 if actor is null then raise exception 'Faça login';end if;
 if p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de dano de treino inválido';end if;
 select * into m from public.chaotic_match_turns
  where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 -- The match lock serializes settlement and retries. A paid Duardin reaction
 -- can return its stored event to the original attacker after the turn moves on.
 select e.* into event_row
 from public.chaotic_preview_3x3_training_damage_events e
 join chaotic_internal.duardin_105_intents i
   on i.lobby_id=e.lobby_id and i.turn_no=e.turn_no
   and i.attack_instance=e.attack_instance_id
   and i.attacker_id=e.attacker_id and i.defender_id=e.defender_id
   and i.attacker_slot=e.attacker_slot and i.target_slot=e.defender_slot
 where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn
   and e.catalog_attack_id='105' and e.attacker_id=actor and i.state='settled';
 if found then return event_row;end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
   or m.current_player is distinct from actor
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into l from public.chaotic_lobbies where id=p_lobby_id;
 if not found or l.mode<>'3x3' or l.status<>'ready' or l.expires_at<=now()
  or l.host_id is distinct from m.host_id or l.guest_id is distinct from m.guest_id
 then raise exception 'Sala de treino 3x3 inválida';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found or w.attacker_id is distinct from actor
   or w.defender_id is distinct from
    (case when actor=m.host_id then m.guest_id else m.host_id end)
   or w.status<>'defender_passed_preview' or w.defender_passed_at is null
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
 if proj.catalog_attack_id<>'105' or proj.attack_name<>'Vento Forte'
  or proj.base_damage<>5 or proj.attack_cost<>1
  or paid.catalog_attack_id<>'105' or paid.training_attack_cost<>1
  or proj.defender_hp_before is distinct from contact.defender_hp_at_contact
 then raise exception 'Apenas Vento Forte original (105, 5 dano neutro) está habilitado';end if;
 if not exists(select 1 from public.chaotic_preview_card_reference c
  where c.kind='attack' and c.card_id='105' and c.card_name='Vento Forte'
   and c.base_damage=5 and c.attack_cost=1)
 then raise exception 'Referência original do Vento Forte alterada';end if;
 select * into meta from public.chaotic_preview_3x3_elemental_inspections
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 select * into creature from public.chaotic_preview_3x3_creature_element_checks
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if meta.lobby_id is null or creature.lobby_id is null
  or meta.attack_instance_id is distinct from w.attack_instance_id
  or meta.catalog_attack_id<>'105' or meta.base_damage<>5
  or meta.special_resolution<>'none'
  or meta.fire_component<>0 or meta.water_component<>0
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
 before_hp:=hp_def.hp_remaining;
 reaction:=chaotic_internal.settle_duardin_105(p_lobby_id,p_expected_turn,5);
 if reaction is not null then
  after_hp:=(reaction->>'target_hp_after')::integer;
  if after_hp<before_hp then
   update public.chaotic_preview_3x3_hp_wallets set hp_remaining=after_hp,damage_events=damage_events+1
    where lobby_id=p_lobby_id and actor_id=w.defender_id and position=w.defender_slot;
  end if;
  update public.chaotic_preview_3x3_attack_spends
   set training_damage_applied=true,resolution_status=case when after_hp=before_hp
    then 'training_base_damage_105_reveal_resolved' else 'training_base_damage_105_optional_reveal_pending' end
   where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  insert into public.chaotic_preview_3x3_training_damage_events(
   lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,base_damage,hp_before,hp_after,damage_dealt,
   duardin_prevented_damage,optional_reveal_pending,effects_fully_resolved)
  values(p_lobby_id,p_expected_turn,actor,w.defender_id,w.attacker_slot,w.defender_slot,
   w.attack_instance_id,'105',5,before_hp,after_hp,before_hp-after_hp,
   case when after_hp=before_hp then 5 else 0 end,after_hp<before_hp,after_hp=before_hp)
  returning * into event_row;
  return event_row;
 end if;
 after_hp:=greatest(0,before_hp-5);
 update public.chaotic_preview_3x3_hp_wallets
  set hp_remaining=after_hp,damage_events=damage_events+1
  where lobby_id=p_lobby_id and actor_id=w.defender_id and position=w.defender_slot;
 update public.chaotic_preview_3x3_attack_spends
  set training_damage_applied=true,
      resolution_status='training_base_damage_105_optional_reveal_pending'
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,hp_before,hp_after,damage_dealt
 ) values(
  p_lobby_id,p_expected_turn,actor,w.defender_id,w.attacker_slot,w.defender_slot,
  w.attack_instance_id,before_hp,after_hp,before_hp-after_hp
 ) returning * into event_row;
 return event_row;
end;
$function$;
revoke all on function public.chaotic_apply_preview_3x3_training_base_105(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_apply_preview_3x3_training_base_105(uuid,integer) to authenticated;
commit;
