-- Duardin / 3x3 training pilot for owned Vento Forte (105).
-- STAGING ONLY. Requires duardin-3x3-identity.sql and atomic settlement.
-- Never expose internal context/intent rows. No client-supplied damage or token counts.
begin;
create schema if not exists chaotic_internal;
revoke all on schema chaotic_internal from public,anon,authenticated;
create table if not exists chaotic_internal.duardin_105_intents (
 lobby_id uuid not null references public.chaotic_lobbies(id) on delete cascade,
 turn_no integer not null check(turn_no between 1 and 120),
 defender_id uuid not null,
 attacker_id uuid not null,
 leader_slot smallint not null check(leader_slot between 4 and 6),
 target_slot smallint not null check(target_slot between 4 and 6),
 attacker_slot smallint not null check(attacker_slot between 4 and 6),
 leader_instance text not null,
 target_instance text not null,
 attacker_instance text not null,
 attack_instance text not null,
 choice text not null check(choice in ('duardin_proteger','duardin_refletir')),
 raw_damage integer not null check(raw_damage=5),
 token_cost smallint not null check(token_cost in (1,2)),
 tokens_at_choice smallint not null check(tokens_at_choice between 1 and 20),
 state text not null default 'pending' check(state in ('pending','settled','cancelled')),
 reflection_response text check(reflection_response in ('duardin_proteger','pass')),
 reflection_protector_slot smallint check(reflection_protector_slot between 4 and 6),
 reflection_protector_instance text,
 reflection_protector_tokens smallint check(reflection_protector_tokens between 1 and 20),
 created_at timestamptz not null default now(),
 primary key(lobby_id,turn_no),
 check(attacker_id<>defender_id),
 check(tokens_at_choice>=token_cost),
 check((choice='duardin_proteger' and token_cost=1)
 or (choice='duardin_refletir' and token_cost=2 and leader_slot=target_slot)),
 check(reflection_response is null or choice='duardin_refletir'),
 check((reflection_response is not distinct from 'duardin_proteger'
   and reflection_protector_slot is not null and reflection_protector_instance is not null
   and reflection_protector_tokens is not null)
  or (reflection_response is distinct from 'duardin_proteger'
   and reflection_protector_slot is null and reflection_protector_instance is null
   and reflection_protector_tokens is null))
);
alter table chaotic_internal.duardin_105_intents enable row level security;
revoke all on chaotic_internal.duardin_105_intents from public,anon,authenticated;

-- Resolving callers hold the match lock before looking up this own-side
-- protector. A reflected hit cannot offer any counterattack.
create or replace function chaotic_internal.duardin_105_reflection_protector(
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
revoke all on function chaotic_internal.duardin_105_reflection_protector(public.chaotic_preview_3x3_hp_wallets,integer)
 from public,anon,authenticated;

-- Called only by the defender-scoped wrappers. The match lock serializes
-- changes with the existing pass/attack/transfer RPCs.
create or replace function chaotic_internal.duardin_105_context(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 w public.chaotic_preview_3x3_defense_windows;
 paid public.chaotic_preview_3x3_attack_spends;
 proj public.chaotic_preview_3x3_attack_projections;
 contact public.chaotic_preview_3x3_contact_intents;
 leader record;
 leader_hp public.chaotic_preview_3x3_hp_wallets;
 hp_def public.chaotic_preview_3x3_hp_wallets;
 hp_att public.chaotic_preview_3x3_hp_wallets;
 plan jsonb;
begin
 if actor is null or p_lobby_id is null or p_expected_turn is null
 or p_expected_turn not between 1 and 120 then raise exception 'Reação inválida';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or m.status is distinct from 'active'
 or m.turn_no is distinct from p_expected_turn
 or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 or m.current_player is null or m.current_player=actor
 then raise exception 'Somente o defensor no turno ativo';end if;
 select * into l from public.chaotic_lobbies where id=p_lobby_id;
 if not found or l.mode is distinct from '3x3' or l.status is distinct from 'ready'
 or l.expires_at is null or l.expires_at<=now()
 or l.host_id is distinct from m.host_id or l.guest_id is distinct from m.guest_id
 then raise exception 'Sala indisponível';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
 where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found or w.defender_id is distinct from actor
 or w.attacker_id is distinct from m.current_player
 or w.attacker_id is distinct from (case when actor=m.host_id then m.guest_id else m.host_id end)
 or w.status is distinct from 'awaiting_defender' or w.defender_passed_at is not null
 then raise exception 'Janela de defesa encerrada';end if;
 if exists(select 1 from public.chaotic_preview_3x3_training_damage_events
 where lobby_id=p_lobby_id and turn_no=p_expected_turn)
 or exists(select 1 from chaotic_internal.duardin_105_intents
 where lobby_id=p_lobby_id and turn_no=p_expected_turn)
 then raise exception 'Reação ou dano já registrado';end if;
 select * into paid from public.chaotic_preview_3x3_attack_spends
 where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if not found or paid.actor_id is distinct from w.attacker_id
 or paid.attack_instance_id is distinct from w.attack_instance_id
 or paid.training_points_paid is distinct from true or paid.training_card_spent is distinct from true
 or paid.training_damage_applied is distinct from false or paid.official_match_modified is distinct from false
 then raise exception 'Pagamento de ataque inválido';end if;
 if paid.catalog_attack_id is distinct from '105' then return null;end if;
 -- Deck rules allow only one Duardin. Refuse ambiguity rather than choose a duplicate.
 if (select count(*) from public.chaotic_preview_3x3_allies a
     where a.lobby_id=p_lobby_id and a.actor_id=actor and a.creature_name='Duardin')>1
 then raise exception 'Formação contém mais de um Duardin';end if;
 select a.position,a.creature_instance_id,a.remaining_tokens,h.hp_remaining into leader
 from public.chaotic_preview_3x3_allies a
 join public.chaotic_preview_3x3_hp_wallets h
 on h.lobby_id=a.lobby_id and h.actor_id=a.actor_id and h.position=a.position
 and h.creature_instance_id=a.creature_instance_id and h.creature_name=a.creature_name
 join public.chaotic_preview_3x3_face_states f
 on f.lobby_id=a.lobby_id and f.actor_id=a.actor_id and f.position=a.position
 where a.lobby_id=p_lobby_id and a.actor_id=actor and a.creature_name='Duardin'
 and h.hp_remaining>0 and a.remaining_tokens>0 and f.face_up=true
 for update of a,h,f;
 if not found then return null;end if;
 -- Require original 105 and its verified, neutral, equipment-free projection.
 select * into proj from public.chaotic_preview_3x3_attack_projections
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 select * into contact from public.chaotic_preview_3x3_contact_intents
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if proj.lobby_id is null or contact.lobby_id is null
 or proj.catalog_attack_id is distinct from '105' or proj.attack_name is distinct from 'Vento Forte'
 or proj.base_damage is distinct from 5 or proj.attack_cost is distinct from 1
 or paid.training_attack_cost is distinct from 1
 or proj.actor_id is distinct from w.attacker_id or proj.defender_id is distinct from actor
 or proj.attack_instance_id is distinct from w.attack_instance_id
 or proj.attacker_slot is distinct from w.attacker_slot or proj.defender_slot is distinct from w.defender_slot
 or contact.attacker_id is distinct from w.attacker_id or contact.defender_id is distinct from actor
 or contact.attacker_slot is distinct from w.attacker_slot or contact.defender_slot is distinct from w.defender_slot
 or contact.damage_applied is distinct from false or contact.official_match_modified is distinct from false
 or proj.defender_hp_before is distinct from contact.defender_hp_at_contact
 then raise exception 'Projeção 105 divergente';end if;
 if not exists(select 1 from public.chaotic_preview_card_reference c
 where c.kind='attack' and c.card_id='105' and c.card_name='Vento Forte' and c.base_damage=5 and c.attack_cost=1)
 or not exists(select 1 from public.chaotic_preview_3x3_elemental_inspections e
 where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn
 and e.attack_instance_id=w.attack_instance_id and e.catalog_attack_id='105'
 and e.attacker_id=w.attacker_id and e.defender_id=actor and e.base_damage=5
 and e.fire_component=0 and e.water_component=0 and e.earth_component=0 and e.air_component=0
 and e.special_resolution='none')
 or not exists(select 1 from public.chaotic_preview_3x3_creature_element_checks c
 where c.lobby_id=p_lobby_id and c.turn_no=p_expected_turn
 and c.attacker_id=w.attacker_id and c.defender_id=actor
 and c.attacker_slot=w.attacker_slot and c.defender_slot=w.defender_slot
 and c.attacker_creature_instance_id=contact.attacker_creature_instance_id
 and c.defender_creature_instance_id=contact.defender_creature_instance_id
 and not c.official_match_modified and not c.final_damage_calculated)
 or not exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks g
 where g.lobby_id=p_lobby_id and g.turn_no=p_expected_turn
 and g.defender_id=actor and g.defender_slot=w.defender_slot
 and g.defender_creature_instance_id=contact.defender_creature_instance_id
 and g.equipment_status='no_equipment_in_slot' and g.equipment_instance_id is null)
 then raise exception 'Conclua as inspeções de elementos, criaturas e equipamento do Vento Forte';end if;
 select * into hp_def from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=p_lobby_id and actor_id=actor and position=w.defender_slot for update;
 select * into hp_att from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=p_lobby_id and actor_id=w.attacker_id and position=w.attacker_slot for update;
 if hp_def.lobby_id is null or hp_att.lobby_id is null
 or hp_def.creature_instance_id is distinct from contact.defender_creature_instance_id
 or hp_att.creature_instance_id is distinct from contact.attacker_creature_instance_id
 or hp_def.hp_remaining is distinct from contact.defender_hp_at_contact
 or hp_att.hp_remaining is distinct from contact.attacker_hp_at_contact
 or hp_def.hp_remaining<1 or hp_att.hp_remaining<1
 or hp_def.damage_events>=120 or hp_att.damage_events>=120
 then raise exception 'Energia ou identidade do contato divergente';end if;
 select * into leader_hp from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=actor and position=leader.position;
 perform chaotic_internal.assert_duardin_3x3_champion(leader_hp);
 perform chaotic_internal.assert_duardin_105_combatants(p_expected_turn,hp_att,hp_def);
 -- No broadening to other attack IDs, borrowed attacks, or indirect damage here.
 -- A future shared resolver must check the authoritative ability suppression state.
 plan:=chaotic_internal.plan_duardin_reaction(5,hp_def.hp_remaining,hp_att.hp_remaining,
 leader.remaining_tokens::integer,'combat',true,true,true,false,
 leader.position=w.defender_slot,false,true,null);
 if (plan->>'valid_input') is distinct from 'true' then raise exception 'Estado inválido';end if;
 if exists(select 1 from public.chaotic_preview_3x3_training_attack_locks k where k.lobby_id=p_lobby_id and k.defender_id=w.defender_id and k.catalog_attack_id='107' and k.last_blocked_turn>=p_expected_turn) then return null;end if;
 return jsonb_build_object('defender_id',actor,'attacker_id',w.attacker_id,
 'leader_slot',leader.position,'target_slot',w.defender_slot,'attacker_slot',w.attacker_slot,
 'leader_instance',leader.creature_instance_id,'target_instance',hp_def.creature_instance_id,
 'attacker_instance',hp_att.creature_instance_id,'attack_instance',w.attack_instance_id,
 'tokens',leader.remaining_tokens,'protect_available',plan->'protect_available',
 'reflect_available',plan->'reflect_available','raw_damage',5);
end;
$fn$;
revoke all on function chaotic_internal.duardin_105_context(uuid,integer) from public,anon,authenticated;

-- No ability activation unless an atomic settlement implementation is installed.
-- Explicit capability check keeps a partial installation fail-closed.
create or replace function public.chaotic_preview_duardin_105_options(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare ctx jsonb; options jsonb:='[]'::jsonb;
begin
 ctx:=chaotic_internal.duardin_105_context(p_lobby_id,p_expected_turn);
 if ctx is null then return jsonb_build_object('supported',false,'options',options);end if;
 if pg_catalog.to_regprocedure('chaotic_internal.settle_duardin_105(uuid,integer,integer)') is null
 then raise exception 'Resolução Duardin ainda não habilitada';end if;
 if ctx->>'protect_available'='true' then
 options:=options||jsonb_build_array(jsonb_build_object('id','duardin_proteger','cost',1));end if;
 if ctx->>'reflect_available'='true' then
 options:=options||jsonb_build_array(jsonb_build_object('id','duardin_refletir','cost',2));end if;
 -- Do not return source HP, hidden creature names or internal instance IDs.
 return jsonb_build_object('supported',true,'options',options,
 'tokens',ctx->'tokens','raw_damage',ctx->'raw_damage','target_slot',ctx->'target_slot');
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_105_options(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_105_options(uuid,integer) to authenticated;

create or replace function public.chaotic_preview_duardin_105_choose(p_lobby_id uuid,p_expected_turn integer,p_choice text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare ctx jsonb; cost smallint; receipt public.chaotic_preview_3x3_defense_windows;
begin
 if p_choice is null or p_choice not in ('duardin_proteger','duardin_refletir') then
 raise exception 'Escolha inválida';end if;
 ctx:=chaotic_internal.duardin_105_context(p_lobby_id,p_expected_turn);
 if ctx is null then raise exception 'Duardin indisponível';end if;
 if pg_catalog.to_regprocedure('chaotic_internal.settle_duardin_105(uuid,integer,integer)') is null
 then raise exception 'Resolução Duardin ainda não habilitada';end if;
 if p_choice='duardin_proteger' and ctx->>'protect_available'='true' then cost:=1;
 elsif p_choice='duardin_refletir' and ctx->>'reflect_available'='true' then cost:=2;
 else raise exception 'Habilidade indisponível';end if;
 insert into chaotic_internal.duardin_105_intents(
 lobby_id,turn_no,defender_id,attacker_id,leader_slot,target_slot,attacker_slot,
 leader_instance,target_instance,attacker_instance,attack_instance,choice,raw_damage,token_cost,tokens_at_choice)
 values(p_lobby_id,p_expected_turn,(ctx->>'defender_id')::uuid,(ctx->>'attacker_id')::uuid,
 (ctx->>'leader_slot')::smallint,(ctx->>'target_slot')::smallint,(ctx->>'attacker_slot')::smallint,
 ctx->>'leader_instance',ctx->>'target_instance',ctx->>'attacker_instance',ctx->>'attack_instance',
 p_choice,5,cost,(ctx->>'tokens')::smallint);
 -- Atomic reservation + priority pass. Do not debit tokens before settlement.
 select * into receipt from public.chaotic_pass_preview_3x3_defense(p_lobby_id,p_expected_turn);
 return jsonb_build_object('turn_no',receipt.turn_no,'choice',p_choice,'reserved_cost',cost,'settled',false);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_105_choose(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_105_choose(uuid,integer,text) to authenticated;

-- Null reads the attacker's current window. A selected response is a
-- reservation and can be retrieved again even after the damage RPC commits.
create or replace function public.chaotic_preview_duardin_105_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 i chaotic_internal.duardin_105_intents;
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
 select * into i from chaotic_internal.duardin_105_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if i.attacker_id=actor and i.state in('pending','settled') and i.reflection_response is not null then
  if p_choice is not null and p_choice is distinct from i.reflection_response
  then raise exception 'A resposta à reflexão já foi reservada';end if;
  return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',i.reflection_response);
 end if;
 if m.current_player is distinct from actor
 then raise exception 'Somente o atacante pode responder à reflexão';end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
 then raise exception 'O turno da reflexão não está ativo';end if;
 select * into l from public.chaotic_lobbies where id=p_lobby_id;
 if not found or l.mode is distinct from '3x3' or l.status is distinct from 'ready'
  or l.expires_at<=statement_timestamp() or l.host_id is distinct from m.host_id
  or l.guest_id is distinct from m.guest_id then raise exception 'Sala indisponível';end if;
 if i.state='pending' and i.choice='duardin_refletir' then
  if i.attacker_id is distinct from actor or i.defender_id is distinct from
   (case when actor=m.host_id then m.guest_id else m.host_id end)
   or not exists(
    select 1 from public.chaotic_preview_3x3_defense_windows w
    join public.chaotic_preview_3x3_attack_spends p using(lobby_id,turn_no)
    where w.lobby_id=p_lobby_id and w.turn_no=p_expected_turn
     and w.status='defender_passed_preview' and w.defender_passed_at is not null
     and w.attacker_id=actor and w.defender_id=i.defender_id
     and w.attacker_slot=i.attacker_slot and w.defender_slot=i.target_slot
     and w.attack_instance_id=i.attack_instance and p.actor_id=actor
     and p.attack_instance_id=i.attack_instance and p.catalog_attack_id='105'
     and p.training_points_paid and p.training_card_spent and not p.training_damage_applied
   ) then raise exception 'Janela de reflexão divergente';end if;
  if pg_catalog.to_regprocedure('chaotic_internal.settle_duardin_105(uuid,integer,integer)') is null
  then raise exception 'Resolução Duardin ainda não habilitada';end if;
  select * into src from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=p_lobby_id and actor_id=actor and position=i.attacker_slot for update;
  if not found or src.creature_instance_id is distinct from i.attacker_instance or src.hp_remaining<1
  then raise exception 'Alvo do dano refletido mudou';end if;
  protector:=chaotic_internal.duardin_105_reflection_protector(src,p_expected_turn);
 end if;
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra reflexão indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
   'target_slot',src.position,'raw_damage',10,'tokens',protector.remaining_tokens);
 end if;
 update chaotic_internal.duardin_105_intents
 set reflection_response=p_choice,
  reflection_protector_slot=case when p_choice='duardin_proteger' then protector.position end,
  reflection_protector_instance=case when p_choice='duardin_proteger' then protector.creature_instance_id end,
  reflection_protector_tokens=case when p_choice='duardin_proteger' then protector.remaining_tokens end
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_105_reflection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_105_reflection(uuid,integer,text) to authenticated;
commit;
