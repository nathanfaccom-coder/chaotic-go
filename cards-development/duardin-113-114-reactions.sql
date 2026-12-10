-- STAGING ONLY. Install after the Duardin 111/112 pilot and the original shared 113/114 RPC.
-- The optional Viper payment migration enables 106 after its original poison provenance is installed.
begin;

create table chaotic_internal.duardin_fallen_allies_intents (
 lobby_id uuid not null,
 turn_no integer not null,
 attacker_id uuid not null,
 defender_id uuid not null,
 attacker_slot smallint not null check(attacker_slot between 4 and 6),
 defender_slot smallint not null check(defender_slot between 4 and 6),
 attack_instance text not null,
 attacker_instance text not null,
 defender_instance text not null,
 catalog_attack_id text not null check(catalog_attack_id in('106','113','114')),
 defeated_allies_count smallint not null check(defeated_allies_count between 0 and 2),
 raw_damage integer generated always as (
   case catalog_attack_id when '106' then 15 when '114' then 10+5*defeated_allies_count
    else 5*defeated_allies_count end
 ) stored check(raw_damage>0),
 check(catalog_attack_id<>'106' or defeated_allies_count=0),
 choice text not null check(choice in ('duardin_proteger','duardin_refletir','pass')),
 protector_slot smallint not null check(protector_slot between 4 and 6),
 protector_instance text not null,
 protector_tokens smallint not null check(protector_tokens between 1 and 20),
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
 check(reflection_response is null or choice is not distinct from 'duardin_refletir'),
 check((reflection_response is not distinct from 'duardin_proteger'
         and reflection_protector_slot is not null and reflection_protector_instance is not null
         and reflection_protector_tokens is not null)
    or (reflection_response is distinct from 'duardin_proteger'
         and reflection_protector_slot is null and reflection_protector_instance is null
         and reflection_protector_tokens is null))
);
create table chaotic_internal.duardin_fallen_allies_reflections (
 lobby_id uuid not null,
 turn_no integer not null,
 raw_damage integer not null check(raw_damage in(5,10,15,20)),
 hp_before integer not null check(hp_before between 1 and 500),
 prevented_damage integer not null check(prevented_damage in(0,2*raw_damage)),
 hp_after integer generated always as (greatest(0,hp_before-2*raw_damage+prevented_damage)) stored,
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references chaotic_internal.duardin_fallen_allies_intents(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_fallen_allies_intents enable row level security;
alter table chaotic_internal.duardin_fallen_allies_reflections enable row level security;
revoke all on chaotic_internal.duardin_fallen_allies_intents,chaotic_internal.duardin_fallen_allies_reflections
 from public,anon,authenticated;

alter table public.chaotic_preview_3x3_training_damage_events
 drop constraint chaotic_preview_3x3_training_elemental_hp_after,
 add constraint chaotic_preview_3x3_training_elemental_hp_after check(
  hp_after=greatest(0,hp_before-base_damage-bonus_damage-elemental_bonus_damage+duardin_prevented_damage)
  and hp_after between 0 and 500
  and (duardin_prevented_damage=0 or (
   (bonus_damage=0 or catalog_attack_id in('113','114'))
   and immunity_prevented_damage=0 and hp_before=hp_after and damage_dealt=0
   and not optional_reveal_pending
   and (catalog_attack_id='110' or effects_fully_resolved=(catalog_attack_id<>'107'))
   and ((catalog_attack_id='105' and base_damage=5 and elemental_bonus_damage=0 and duardin_prevented_damage=5)
    or (catalog_attack_id='101' and base_damage=10 and duardin_prevented_damage=10+elemental_bonus_damage)
    or (catalog_attack_id='104' and fire_die_roll is not null and base_damage=5*fire_die_roll
        and elemental_bonus_damage=0 and duardin_prevented_damage=base_damage)
    or (catalog_attack_id='106' and base_damage=15 and elemental_bonus_damage=0 and duardin_prevented_damage=15)
    or (catalog_attack_id='107' and base_damage=5 and elemental_bonus_damage in(0,5)
        and duardin_prevented_damage=5+elemental_bonus_damage)
    or (catalog_attack_id='110' and base_damage=0 and elemental_bonus_damage in(10,20)
        and duardin_prevented_damage=elemental_bonus_damage)
    or (catalog_attack_id='111' and base_damage=10 and elemental_bonus_damage=0 and duardin_prevented_damage=10)
    or (catalog_attack_id='112' and base_damage=5 and elemental_bonus_damage=0 and duardin_prevented_damage=5)
    or (catalog_attack_id in('113','114') and elemental_bonus_damage=0
        and base_damage=case when catalog_attack_id='114' then 10 else 0 end
        and bonus_damage=5*defeated_allies_count
        and duardin_prevented_damage=base_damage+bonus_damage))
 )));
-- Extend the exact catalog and knockout constraints while retaining the other
-- attacks' restrictions. The existing poison trigger still verifies the source.
do $viper_constraints$
declare
 damage text;
 knockout text;
 spend text;
begin
 select substring(pg_get_constraintdef(oid) from 7) into strict damage from pg_constraint
  where conrelid='public.chaotic_preview_3x3_training_damage_events'::regclass
   and conname='chaotic_preview_3x3_training_elemental_attack_catalog_check';
 select substring(pg_get_constraintdef(oid) from 7) into strict knockout from pg_constraint
  where conrelid='public.chaotic_preview_3x3_training_knockouts'::regclass
   and conname='chaotic_preview_3x3_knockout_elemental_attack';
 select substring(pg_get_constraintdef(oid) from 7) into strict spend from pg_constraint
  where conrelid='public.chaotic_preview_3x3_attack_spends'::regclass
   and conname='chaotic_preview_3x3_training_settlement_consistency';
 execute 'alter table public.chaotic_preview_3x3_training_damage_events '
  ||'drop constraint chaotic_preview_3x3_training_elemental_attack_catalog_check, '
  ||'add constraint chaotic_preview_3x3_training_elemental_attack_catalog_check check (('||damage||$check$)
   or (catalog_attack_id='106' and base_damage=15 and bonus_damage=0 and defeated_allies_count=0
    and elemental_bonus_damage=0 and immunity_prevented_damage=0 and not optional_reveal_pending
    and effects_fully_resolved=(hp_after=0 or damage_dealt=0)))$check$;
 execute 'alter table public.chaotic_preview_3x3_training_knockouts '
  ||'drop constraint chaotic_preview_3x3_knockout_elemental_attack, '
  ||'add constraint chaotic_preview_3x3_knockout_elemental_attack check (('||knockout||$check$)
   or (catalog_attack_id='106' and hp_before between 1 and 15))$check$;
 execute 'alter table public.chaotic_preview_3x3_attack_spends '
  ||'drop constraint chaotic_preview_3x3_training_settlement_consistency, '
  ||$check$add constraint chaotic_preview_3x3_training_settlement_consistency check ((catalog_attack_id<>'106' and ($check$||spend||$check$))
   or (catalog_attack_id='106' and training_attack_cost=3 and (
    (training_damage_applied and resolution_status='training_viper_106_initial_resolved')
    or (not training_damage_applied and resolution_status='paid_training_unresolved'))))$check$;
end;
$viper_constraints$;

-- Keep the same event interface consumed by the 3x3 knockout and outcome audits.
do $projection$
declare native text:=pg_get_viewdef('chaotic_internal.duardin_3x3_reflection_events'::regclass);
begin
 execute 'create or replace view chaotic_internal.duardin_3x3_reflection_events as '||
  rtrim(native,E';\n ')||$view$
  union all
   select r.lobby_id,r.turn_no,i.catalog_attack_id,i.attacker_id,i.defender_id,i.attacker_slot,i.defender_slot,
    i.attacker_instance,i.defender_instance,i.attack_instance,i.raw_damage::integer,
    r.hp_before,r.hp_after,r.damage_events_before,r.prevented_damage,i.settled
   from chaotic_internal.duardin_fallen_allies_reflections r
   join chaotic_internal.duardin_fallen_allies_intents i using(lobby_id,turn_no)
   where i.choice='duardin_refletir' and i.raw_damage=r.raw_damage
 $view$;
end;
$projection$;

-- Use the verified native input checks for both the defender quote and settlement.
do $context$
declare
 native text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)'::regprocedure);
 before_effect constant text:=' before_hp:=hp_def.hp_remaining;';
begin
 if md5(native) is distinct from 'a92d54d7b22326d18096813414b03cb7' or strpos(native,before_effect)=0
 then raise exception 'A RPC 113/114 mudou; revise a integração Duardin';end if;
 native:=left(native,strpos(native,before_effect)-1);
 native:=replace(native,
  'public.chaotic_apply_preview_3x3_training_fallen_allies(p_lobby_id uuid, p_expected_turn integer)',
  'chaotic_internal.duardin_fallen_allies_context(p_lobby_id uuid, p_expected_turn integer, p_defender_preview boolean)');
 native:=replace(native,'RETURNS chaotic_preview_3x3_training_damage_events',
  'RETURNS TABLE(source public.chaotic_preview_3x3_hp_wallets, target public.chaotic_preview_3x3_hp_wallets, attack_instance text, catalog_attack_id text, base_damage integer, native_bonus integer, fallen_count integer)');
 native:=replace(native,'SECURITY DEFINER','SECURITY INVOKER');
 native:=replace(native,' actor uuid:=auth.uid();',' requester uuid:=auth.uid(); actor uuid;');
 native:=replace(native,' if actor is null then',' if requester is null then');
 native:=replace(native,$old$
   or m.current_player is distinct from actor
   or actor not in(m.host_id,m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;$old$,$new$
   or requester not in(m.host_id,m.guest_id)
   or (not p_defender_preview and m.current_player is distinct from requester)
   or (p_defender_preview and m.current_player is not distinct from requester)
 then raise exception 'Somente o participante autorizado no turno ativo';end if;
 actor:=m.current_player;$new$);
 native:=replace(native,$old$or w.status<>'defender_passed_preview' or w.defender_passed_at is null$old$,$new$or w.status is distinct from
     (case when p_defender_preview then 'awaiting_defender' else 'defender_passed_preview' end)
   or (w.defender_passed_at is null) is distinct from p_defender_preview$new$);
 native:=replace(native,$old$
 before_hp integer;
 after_hp integer;$old$,'');
 native:=replace(native,' event_row public.chaotic_preview_3x3_training_damage_events;','');
 native:=replace(native,$old$if proj.catalog_attack_id not in ('113','114')$old$,
  $new$if proj.catalog_attack_id not in ('106','113','114')$new$);
 native:=replace(native,$old$damage_points:=case when proj.catalog_attack_id='113' then 0 else 10 end;$old$,
  $new$damage_points:=case proj.catalog_attack_id when '106' then 15 when '113' then 0 else 10 end;$new$);
 native:=replace(native,$old$expected_name:=case when proj.catalog_attack_id='113' then 'PURGATÓRIO' else 'ESQUELETO' end;$old$,
  $new$expected_name:=case proj.catalog_attack_id when '106' then 'Armadilha de Víbora' when '113' then 'PURGATÓRIO' else 'ESQUELETO' end;$new$);
 native:=replace(native,$old$expected_cost:=case when proj.catalog_attack_id='113' then 0 else 2 end;$old$,
  $new$expected_cost:=case proj.catalog_attack_id when '106' then 3 when '113' then 0 else 2 end;$new$);
 native:=replace(native,' bonus_damage:=5*defeated_count;',$new$
 if proj.catalog_attack_id='106' then defeated_count:=0;end if;
 bonus_damage:=5*defeated_count;$new$);
 execute native||E' return query select hp_att,hp_def,w.attack_instance_id,proj.catalog_attack_id,damage_points,bonus_damage,defeated_count;\nend;\n$function$';
end;
$context$;
revoke all on function chaotic_internal.duardin_fallen_allies_context(uuid,integer,boolean) from public,anon,authenticated;

create function public.chaotic_preview_duardin_fallen_allies_protection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 w public.chaotic_preview_3x3_defense_windows;
 i chaotic_internal.duardin_fallen_allies_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 can_reflect boolean;
begin
 if p_choice is not null and p_choice not in('duardin_proteger','duardin_refletir','pass')
 then raise exception 'Escolha inválida para PURGATÓRIO ou ESQUELETO';end if;
 if actor is null or p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de proteção 113/114 inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Somente o defensor pode escolher a reação ao ataque condicional';end if;
 select * into i from chaotic_internal.duardin_fallen_allies_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if found and i.defender_id=actor then
  if p_choice is not null and i.choice is distinct from p_choice
  then raise exception 'A resposta ao PURGATÓRIO ou ESQUELETO já foi reservada';end if;
  return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',i.choice);
 end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is not distinct from actor
 then raise exception 'Somente o defensor no turno ativo pode escolher a reação ao ataque condicional';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if not found or w.status is distinct from 'awaiting_defender' or w.defender_passed_at is not null
  or w.attacker_id is distinct from m.current_player or w.defender_id is distinct from actor
 then raise exception 'Janela de proteção 113/114 encerrada';end if;
 if exists(select 1 from public.chaotic_preview_3x3_attack_spends p
  where p.lobby_id=p_lobby_id and p.turn_no=p_expected_turn and p.actor_id=w.attacker_id
   and p.attack_instance_id=w.attack_instance_id and p.catalog_attack_id in('106','113','114'))
 then
  select * into dst from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=p_lobby_id and actor_id=actor and position=w.defender_slot;
  if dst.hp_remaining>0 then
   protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);
  end if;
 end if;
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra PURGATÓRIO ou ESQUELETO indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 select * into attack from chaotic_internal.duardin_fallen_allies_context(p_lobby_id,p_expected_turn,true);
 if attack.base_damage+attack.native_bonus=0 then
  if p_choice is not null then raise exception 'Ataque condicional sem dano para Duardin';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 src:=attack.source;
 dst:=attack.target;
 perform chaotic_internal.assert_duardin_3x3_combatants(p_expected_turn,src,dst);
 can_reflect:=protector.position=dst.position and protector.creature_instance_id=dst.creature_instance_id
  and protector.remaining_tokens>=2 and src.damage_events<120;
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
   'target_slot',dst.position,'raw_damage',attack.base_damage+attack.native_bonus,'tokens',protector.remaining_tokens,
   'reflect_available',can_reflect);
 end if;
 if p_choice='duardin_refletir' and can_reflect is not true
 then raise exception 'Contra-ataque 113/114 indisponível';end if;
 insert into chaotic_internal.duardin_fallen_allies_intents(
  lobby_id,turn_no,attacker_id,defender_id,attack_instance,
  attacker_slot,attacker_instance,defender_slot,defender_instance,
  protector_slot,protector_instance,protector_tokens,catalog_attack_id,defeated_allies_count,choice
 ) values(p_lobby_id,p_expected_turn,src.actor_id,dst.actor_id,attack.attack_instance,
  src.position,src.creature_instance_id,dst.position,dst.creature_instance_id,
  protector.position,protector.creature_instance_id,protector.remaining_tokens,attack.catalog_attack_id,attack.fallen_count,p_choice);
 perform public.chaotic_pass_preview_3x3_defense(p_lobby_id,p_expected_turn);
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_fallen_allies_protection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_fallen_allies_protection(uuid,integer,text) to authenticated;

create function chaotic_internal.assert_duardin_fallen_allies_reservation(
 p_intent chaotic_internal.duardin_fallen_allies_intents,
 p_source public.chaotic_preview_3x3_hp_wallets,
 p_target public.chaotic_preview_3x3_hp_wallets,
 p_attack_instance text,p_catalog_attack_id text,p_fallen integer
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
  or p_intent.catalog_attack_id is distinct from p_catalog_attack_id
  or p_intent.defeated_allies_count is distinct from p_fallen
  or (p_intent.choice='duardin_refletir' and p_source.damage_events>=120)
 then raise exception 'Reserva Duardin diverge do ataque condicional';end if;
 perform chaotic_internal.assert_duardin_3x3_combatants(p_intent.turn_no,p_source,p_target);
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_fallen_allies_reservation(
 chaotic_internal.duardin_fallen_allies_intents,public.chaotic_preview_3x3_hp_wallets,
 public.chaotic_preview_3x3_hp_wallets,text,text,integer
) from public,anon,authenticated;

create function public.chaotic_preview_duardin_fallen_allies_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_fallen_allies_intents;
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
 select * into i from chaotic_internal.duardin_fallen_allies_intents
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
  select * into attack from chaotic_internal.duardin_fallen_allies_context(p_lobby_id,p_expected_turn,false);
  src:=attack.source;
  perform chaotic_internal.assert_duardin_fallen_allies_reservation(i,src,attack.target,attack.attack_instance,attack.catalog_attack_id,attack.fallen_count);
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
 update chaotic_internal.duardin_fallen_allies_intents
 set reflection_response=p_choice,
  reflection_protector_slot=case when p_choice='duardin_proteger' then protector.position end,
  reflection_protector_instance=case when p_choice='duardin_proteger' then protector.creature_instance_id end,
  reflection_protector_tokens=case when p_choice='duardin_proteger' then protector.remaining_tokens end
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_fallen_allies_reflection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_fallen_allies_reflection(uuid,integer,text) to authenticated;

create function chaotic_internal.duardin_fallen_allies_count_matches(
 e public.chaotic_preview_3x3_training_damage_events, p_attacker_knocked_out boolean
) returns boolean language sql stable security invoker set search_path=''
as $fn$
 select count(*)=3
  and count(*) filter(where hp_remaining=0)=e.defeated_allies_count+p_attacker_knocked_out::integer
  and e.bonus_damage=5*e.defeated_allies_count
 from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=e.lobby_id and actor_id=e.attacker_id
$fn$;
revoke all on function chaotic_internal.duardin_fallen_allies_count_matches(
 public.chaotic_preview_3x3_training_damage_events,boolean) from public,anon,authenticated;

create function chaotic_internal.duardin_fallen_allies_knockout_matches(
 p_old public.chaotic_preview_3x3_hp_wallets,
 p_new public.chaotic_preview_3x3_hp_wallets,
 p_window public.chaotic_preview_3x3_defense_windows
) returns boolean language sql stable security invoker set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_preview_3x3_training_damage_events e
  join public.chaotic_preview_3x3_contact_intents c using(lobby_id,turn_no)
  where e.lobby_id=p_window.lobby_id and e.turn_no=p_window.turn_no
   and e.attack_instance_id=p_window.attack_instance_id and e.catalog_attack_id in('106','113','114')
   and e.attacker_id=p_window.attacker_id and e.defender_id=p_window.defender_id
   and e.attacker_slot=p_window.attacker_slot and e.defender_slot=p_window.defender_slot
   and c.attacker_id=e.attacker_id and c.defender_id=e.defender_id
   and c.attacker_slot=e.attacker_slot and c.defender_slot=e.defender_slot
   and c.defender_creature_instance_id=p_old.creature_instance_id
   and c.defender_hp_at_contact=p_old.hp_remaining
   and e.lobby_id=p_new.lobby_id and e.defender_id=p_new.actor_id and e.defender_slot=p_new.position
   and e.hp_before=p_old.hp_remaining and e.hp_after=p_new.hp_remaining and e.hp_after=0
   and e.damage_dealt=p_old.hp_remaining and e.duardin_prevented_damage=0
   and e.base_damage=case e.catalog_attack_id when '106' then 15 when '114' then 10 else 0 end
   and e.elemental_bonus_damage=0 and e.immunity_prevented_damage=0
   and p_old.hp_remaining between 1 and e.base_damage+e.bonus_damage
   and e.training_only and not e.official_hp_changed and not e.official_match_modified
   and e.effects_fully_resolved and not e.optional_reveal_pending
   and (e.catalog_attack_id='106' or chaotic_internal.duardin_fallen_allies_count_matches(e,false))
 )
$fn$;
revoke all on function chaotic_internal.duardin_fallen_allies_knockout_matches(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,
 public.chaotic_preview_3x3_defense_windows
) from public,anon,authenticated;

-- Validate the count against the original attacker's HP ledger. A lethal
-- reflection increases the current count by one after the original damage.
do $fallen_allies_knockout$
declare
 ko text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 audit text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 reflection_audit text:=pg_get_functiondef('chaotic_internal.validate_duardin_105_outcome(public.chaotic_preview_3x3_training_outcomes)'::regprocedure);
 insert_ko constant text:=' insert into public.chaotic_preview_3x3_training_knockouts(';
 lock_status constant text:=$patch$when '112' then 'training_base_damage_attack_lock_applied' end$patch$;
 reflection_damage constant text:=$patch$and e.base_damage+e.elemental_bonus_damage=r.raw_damage and e.bonus_damage=0$patch$;
begin
 if md5(ko) is distinct from '8e975e53c077565854dfdf861c093b8e'
  or md5(audit) is distinct from '25e8e8cfc8de2fac3e535228f6fe6ef5'
  or md5(reflection_audit) is distinct from 'f813df982cb257499804193447fe8a52'
  or strpos(ko,insert_ko)=0 or strpos(audit,lock_status)=0 or strpos(reflection_audit,reflection_damage)=0
 then raise exception 'Os triggers 3x3 mudaram; revise os nocautes dos ataques 106, 113 e 114';end if;
 ko:=replace(ko,$patch$paid.catalog_attack_id not in('101','104','105','107','110','111','112')$patch$,
                $patch$paid.catalog_attack_id not in('101','104','105','106','107','110','111','112','113','114')$patch$);
 ko:=replace(ko,insert_ko,$patch$ if paid.catalog_attack_id in('106','113','114')
  and not chaotic_internal.duardin_fallen_allies_knockout_matches(old,new,w)
 then raise exception 'Nocaute sem recibo de dano validado da Víbora, do PURGATÓRIO ou do ESQUELETO';end if;
 insert into public.chaotic_preview_3x3_training_knockouts($patch$);
 execute ko;
 audit:=replace(audit,$patch$ko.catalog_attack_id in('101','104','105','107','110','111','112')$patch$,
                      $patch$ko.catalog_attack_id in('101','104','105','106','107','110','111','112','113','114')$patch$);
 audit:=replace(audit,lock_status,$patch$when '112' then 'training_base_damage_attack_lock_applied'
      when '106' then 'training_viper_106_initial_resolved'
      when '113' then 'training_conditional_damage_resolved'
      when '114' then 'training_conditional_damage_resolved' end$patch$);
 execute replace(audit,$patch$and e.effects_fully_resolved=(e.catalog_attack_id<>'107')$patch$,
  $patch$and e.effects_fully_resolved=(e.catalog_attack_id<>'107')
       and (e.catalog_attack_id not in('113','114') or chaotic_internal.duardin_fallen_allies_count_matches(e,false))$patch$);
 execute replace(reflection_audit,reflection_damage,$patch$and e.base_damage+e.elemental_bonus_damage+e.bonus_damage=r.raw_damage
   and case when r.catalog_attack_id in('113','114') then
    p.resolution_status='training_conditional_damage_resolved'
    and chaotic_internal.duardin_fallen_allies_count_matches(e,r.hp_after=0)
   when r.catalog_attack_id='106' then
    p.resolution_status='training_viper_106_initial_resolved'
    and e.base_damage=15 and e.bonus_damage=0 and e.elemental_bonus_damage=0
   else e.bonus_damage=0 end$patch$);
 reflection_audit:=pg_get_functiondef('chaotic_internal.validate_duardin_105_outcome(public.chaotic_preview_3x3_training_outcomes)'::regprocedure);
 execute replace(reflection_audit,$patch$and e.effects_fully_resolved=(r.catalog_attack_id<>'107')$patch$,
  $patch$and e.effects_fully_resolved=(r.catalog_attack_id<>'107' and (r.catalog_attack_id<>'106' or e.hp_after=0))$patch$);
end;
$fallen_allies_knockout$;

create or replace function public.chaotic_apply_preview_3x3_training_fallen_allies(
 p_lobby_id uuid,p_expected_turn integer
) returns public.chaotic_preview_3x3_training_damage_events
language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_fallen_allies_intents;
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
 defeated_teams uuid[]:=array[]::uuid[];
 defeated uuid;
begin
 if actor is null then raise exception 'Faça login';end if;
 if p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de dano de treino inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or (actor is distinct from m.host_id and actor is distinct from m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into i from chaotic_internal.duardin_fallen_allies_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 select * into event_row from public.chaotic_preview_3x3_training_damage_events e
  where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn and e.catalog_attack_id in('106','113','114')
   and e.attacker_id=actor;
 if found then return event_row;end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is distinct from actor
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into attack from chaotic_internal.duardin_fallen_allies_context(p_lobby_id,p_expected_turn,false);
 src:=attack.source;
 dst:=attack.target;
 if i.lobby_id is not null then
  perform chaotic_internal.assert_duardin_fallen_allies_reservation(i,src,dst,attack.attack_instance,attack.catalog_attack_id,attack.fallen_count);
  if i.choice<>'pass' then
   protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);
   if protector.lobby_id is null or protector.position is distinct from i.protector_slot
    or protector.creature_instance_id is distinct from i.protector_instance
    or protector.remaining_tokens is distinct from i.protector_tokens
   then raise exception 'Reação 113/114 mudou antes da liquidação';end if;
   plan:=chaotic_internal.plan_duardin_reaction(i.raw_damage,dst.hp_remaining,src.hp_remaining,
    protector.remaining_tokens,'combat',true,true,true,false,protector.position=dst.position,false,true,i.choice);
   if plan->>'valid_input' is distinct from 'true' or plan->>'choice_accepted' is distinct from 'true'
   then raise exception 'Escolha 113/114 indisponível';end if;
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
 after_hp:=greatest(0,dst.hp_remaining-attack.base_damage-attack.native_bonus+prevented);
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,catalog_attack_id,base_damage,bonus_damage,defeated_allies_count,
  hp_before,hp_after,damage_dealt,duardin_prevented_damage,optional_reveal_pending,effects_fully_resolved
 ) values(p_lobby_id,p_expected_turn,actor,dst.actor_id,src.position,dst.position,
  attack.attack_instance,attack.catalog_attack_id,attack.base_damage,attack.native_bonus,attack.fallen_count,
  dst.hp_remaining,after_hp,dst.hp_remaining-after_hp,prevented,false,
  attack.catalog_attack_id<>'106' or after_hp=0 or prevented=15)
 returning * into event_row;
 -- Verify the defender's knockout against the original graveyard before
 -- reflection can add the original attacker to it. Resolve both HP changes before the outcome.
 if after_hp<dst.hp_remaining then
  update public.chaotic_preview_3x3_hp_wallets
   set hp_remaining=after_hp,damage_events=damage_events+1
   where lobby_id=p_lobby_id and actor_id=dst.actor_id and position=dst.position;
 end if;
 if reflected>0 then
  insert into chaotic_internal.duardin_fallen_allies_reflections(lobby_id,turn_no,raw_damage,hp_before,damage_events_before,prevented_damage)
   values(p_lobby_id,p_expected_turn,i.raw_damage,src.hp_remaining,src.damage_events,reflection_prevented)
   returning hp_after into source_after_hp;
  if reflection_prevented=0 then
   update public.chaotic_preview_3x3_hp_wallets
    set hp_remaining=source_after_hp,damage_events=damage_events+1
    where lobby_id=p_lobby_id and actor_id=actor and position=src.position;
  end if;
 end if;
 update public.chaotic_preview_3x3_attack_spends
  set training_damage_applied=true,resolution_status=case when attack.catalog_attack_id='106'
   then 'training_viper_106_initial_resolved' else 'training_conditional_damage_resolved' end
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if i.lobby_id is not null then
  update chaotic_internal.duardin_fallen_allies_intents set settled=true
   where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 end if;
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=chaotic_internal.duardin_3x3_defeated_teams(p_lobby_id);
 end if;
 if cardinality(defeated_teams)>0 then
  if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;
  insert into public.chaotic_preview_3x3_training_outcomes(lobby_id,decided_turn,winner_id,defeated_id,duardin_reflection)
   values(p_lobby_id,p_expected_turn,
    case when defeated=m.host_id then m.guest_id when defeated=m.guest_id then m.host_id end,
    defeated,reflected>0);
  update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;
 elsif attack.catalog_attack_id='106' and after_hp between 1 and dst.hp_remaining-1 then
  -- The trigger verifies the original landed blow and the still-living defender.
  -- Keep the first immutable origin when a later hit reaches the same champion.
  insert into public.chaotic_preview_3x3_poison_statuses(
   lobby_id,actor_id,position,creature_instance_id,source_turn,source_attacker_id
  ) values(p_lobby_id,dst.actor_id,dst.position,dst.creature_instance_id,p_expected_turn,actor)
  on conflict(lobby_id,actor_id,position) do nothing;
 end if;
 return event_row;
end;
$fn$;
revoke all on function public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)
 from public,anon,authenticated;
grant execute on function public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer) to authenticated;
commit;
