-- STAGING ONLY. Install after the Duardin 101 pilot and original Fire 104 RPC.
begin;

create table chaotic_internal.duardin_104_intents (
 lobby_id uuid not null,
 turn_no integer not null,
 attacker_id uuid not null,
 defender_id uuid not null,
 attacker_slot smallint not null check(attacker_slot between 4 and 6),
 defender_slot smallint not null check(defender_slot between 4 and 6),
 attack_instance text not null,
 attacker_instance text not null,
 defender_instance text not null,
 fire_die_roll smallint not null check(fire_die_roll between 1 and 6),
 raw_damage integer generated always as (5*fire_die_roll) stored,
 choice text check(choice in ('duardin_proteger','duardin_refletir','pass')),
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
 check(not settled or choice is not null),
 check(reflection_response is null or choice is not distinct from 'duardin_refletir'),
 check((reflection_response is not distinct from 'duardin_proteger'
         and reflection_protector_slot is not null and reflection_protector_instance is not null
         and reflection_protector_tokens is not null)
    or (reflection_response is distinct from 'duardin_proteger'
         and reflection_protector_slot is null and reflection_protector_instance is null
         and reflection_protector_tokens is null))
);
create table chaotic_internal.duardin_104_reflections (
 lobby_id uuid not null,
 turn_no integer not null,
 raw_damage integer not null check(raw_damage in(5,10,15,20,25,30)),
 hp_before integer not null check(hp_before between 1 and 500),
 prevented_damage integer not null check(prevented_damage in(0,2*raw_damage)),
 hp_after integer generated always as (greatest(0,hp_before-2*raw_damage+prevented_damage)) stored,
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references chaotic_internal.duardin_104_intents(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_104_intents enable row level security;
alter table chaotic_internal.duardin_104_reflections enable row level security;
revoke all on chaotic_internal.duardin_104_intents,chaotic_internal.duardin_104_reflections
 from public,anon,authenticated;

alter table public.chaotic_preview_3x3_training_damage_events
 drop constraint chaotic_preview_3x3_training_elemental_hp_after,
 add constraint chaotic_preview_3x3_training_elemental_hp_after check(
  hp_after=greatest(0,hp_before-base_damage-bonus_damage-elemental_bonus_damage+duardin_prevented_damage)
  and hp_after between 0 and 500
  and (duardin_prevented_damage=0 or (
   bonus_damage=0 and immunity_prevented_damage=0 and hp_before=hp_after and damage_dealt=0
   and not optional_reveal_pending and effects_fully_resolved
   and ((catalog_attack_id='105' and base_damage=5 and elemental_bonus_damage=0 and duardin_prevented_damage=5)
    or (catalog_attack_id='101' and base_damage=10 and duardin_prevented_damage=10+elemental_bonus_damage)
    or (catalog_attack_id='104' and fire_die_roll is not null and base_damage=5*fire_die_roll
        and elemental_bonus_damage=0 and duardin_prevented_damage=base_damage))
 )));
-- Keep the same event interface consumed by the 3x3 knockout and outcome audits.
do $projection$
declare native text:=pg_get_viewdef('chaotic_internal.duardin_3x3_reflection_events'::regclass);
begin
 execute 'create or replace view chaotic_internal.duardin_3x3_reflection_events as '||
  rtrim(native,E';\n ')||$view$
  union all
   select r.lobby_id,r.turn_no,'104'::text,i.attacker_id,i.defender_id,i.attacker_slot,i.defender_slot,
    i.attacker_instance,i.defender_instance,i.attack_instance,i.raw_damage,
    r.hp_before,r.hp_after,r.damage_events_before,r.prevented_damage,i.settled
   from chaotic_internal.duardin_104_reflections r
   join chaotic_internal.duardin_104_intents i using(lobby_id,turn_no)
   where i.choice='duardin_refletir' and i.raw_damage=r.raw_damage
 $view$;
end;
$projection$;

-- Use the verified native input checks for both the defender quote and settlement.
do $context$
declare
 native text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fire_104(uuid,integer)'::regprocedure);
 before_roll constant text:=' -- One server die per attack, in the same DB transaction as HP.';
begin
 if md5(native) is distinct from 'f05fe2915cf93412c933c4218bf165a9' or strpos(native,before_roll)=0
 then raise exception 'A RPC 104 mudou; revise a integração Duardin';end if;
 native:=left(native,strpos(native,before_roll)-1);
 native:=replace(native,
  'public.chaotic_apply_preview_3x3_training_fire_104(p_lobby_id uuid, p_expected_turn integer)',
  'chaotic_internal.duardin_104_attack_context(p_lobby_id uuid, p_expected_turn integer, p_defender_preview boolean)');
 native:=replace(native,'RETURNS chaotic_preview_3x3_training_damage_events',
  'RETURNS TABLE(source public.chaotic_preview_3x3_hp_wallets, target public.chaotic_preview_3x3_hp_wallets, attack_instance text)');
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
 after_hp integer;
 fire_die_roll integer;
 effective_damage integer;
 event_row public.chaotic_preview_3x3_training_damage_events;$old$,'');
 execute native||E' return query select hp_att,hp_def,w.attack_instance_id;\nend;\n$function$';
end;
$context$;
revoke all on function chaotic_internal.duardin_104_attack_context(uuid,integer,boolean) from public,anon,authenticated;

create function chaotic_internal.assert_duardin_104_intent(
 i chaotic_internal.duardin_104_intents,
 src public.chaotic_preview_3x3_hp_wallets,
 dst public.chaotic_preview_3x3_hp_wallets,
 attack_instance text
) returns void language plpgsql stable security invoker set search_path=''
as $fn$
begin
 if i.settled or i.attacker_id is distinct from src.actor_id or i.defender_id is distinct from dst.actor_id
  or i.attacker_slot is distinct from src.position or i.defender_slot is distinct from dst.position
  or i.attacker_instance is distinct from src.creature_instance_id
  or i.defender_instance is distinct from dst.creature_instance_id
  or i.attack_instance is distinct from attack_instance
  or (i.choice='duardin_refletir' and src.damage_events>=120)
 then raise exception 'Reserva Duardin diverge do Fogo Primordial';end if;
 perform chaotic_internal.assert_duardin_3x3_combatants(i.turn_no,src,dst);
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_104_intent(
 chaotic_internal.duardin_104_intents,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,text)
 from public,anon,authenticated;

-- After a player sees this event's roll, generic defense-pass cannot skip the
-- reserved decision. Passing without requesting a quote remains a normal decline.
create function chaotic_internal.guard_duardin_104_choice()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
 if exists(select 1 from chaotic_internal.duardin_104_intents i
   where i.lobby_id=old.lobby_id and i.turn_no=old.turn_no and i.choice is null)
 then raise exception 'Escolha a reação do Duardin antes de passar a defesa';end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_104_choice() from public,anon,authenticated;
create trigger chaotic_guard_duardin_104_choice
 before update of status on public.chaotic_preview_3x3_defense_windows
 for each row when (old.status='awaiting_defender' and new.status='defender_passed_preview')
 execute function chaotic_internal.guard_duardin_104_choice();

create function public.chaotic_preview_duardin_104_protection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 w public.chaotic_preview_3x3_defense_windows;
 i chaotic_internal.duardin_104_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 can_reflect boolean;
begin
 if p_choice is not null and p_choice not in('duardin_proteger','duardin_refletir','pass')
 then raise exception 'Escolha inválida para Fogo Primordial';end if;
 if actor is null or p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
 then raise exception 'Turno de proteção 104 inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if not found or actor not in(m.host_id,m.guest_id)
 then raise exception 'Somente o defensor pode escolher a proteção 104';end if;
 select * into i from chaotic_internal.duardin_104_intents where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if i.defender_id=actor and i.choice is not null then
  if p_choice is not null and p_choice is distinct from i.choice
  then raise exception 'A reação ao Fogo Primordial já foi escolhida';end if;
  return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',i.choice);
 end if;
 if m.status<>'active' or m.turn_no<>p_expected_turn or actor=m.current_player
 then raise exception 'Somente o defensor no turno ativo pode escolher a proteção 104';end if;
 select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if not found or w.attacker_id is distinct from m.current_player or w.defender_id is distinct from actor
  or w.status<>'awaiting_defender' or w.defender_passed_at is not null
 then raise exception 'Janela de proteção 104 encerrada';end if;
 if exists(select 1 from public.chaotic_preview_3x3_attack_spends p
  where p.lobby_id=p_lobby_id and p.turn_no=p_expected_turn and p.actor_id=w.attacker_id
   and p.attack_instance_id=w.attack_instance_id and p.catalog_attack_id='104')
 then
  select * into dst from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=p_lobby_id and actor_id=actor and position=w.defender_slot;
  if dst.hp_remaining>0 then protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);end if;
 end if;
 if protector.lobby_id is null and i.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra Fogo Primordial indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 select * into attack from chaotic_internal.duardin_104_attack_context(p_lobby_id,p_expected_turn,true);
 src:=attack.source;
 dst:=attack.target;
 if i.lobby_id is null then
  perform chaotic_internal.assert_duardin_3x3_combatants(p_expected_turn,src,dst);
  insert into chaotic_internal.duardin_104_intents(
   lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance,attacker_instance,defender_instance,fire_die_roll,protector_slot,protector_instance,protector_tokens
  ) values(p_lobby_id,p_expected_turn,src.actor_id,dst.actor_id,src.position,dst.position,
   attack.attack_instance,src.creature_instance_id,dst.creature_instance_id,
   floor(random()*6)::integer+1,protector.position,protector.creature_instance_id,protector.remaining_tokens)
  returning * into i;
 else
  perform chaotic_internal.assert_duardin_104_intent(i,src,dst,attack.attack_instance);
 end if;
 can_reflect:=coalesce(protector.position=dst.position and protector.creature_instance_id=dst.creature_instance_id
  and protector.remaining_tokens>=2 and src.damage_events<120,false);
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',i.turn_no,'fire_die_roll',i.fire_die_roll,
   'target_slot',dst.position,'raw_damage',i.raw_damage,'tokens',coalesce(protector.remaining_tokens,0),
   'reflect_available',can_reflect);
 end if;
 if p_choice<>'pass' and (protector.lobby_id is null or protector.position is distinct from i.protector_slot
  or protector.creature_instance_id is distinct from i.protector_instance
  or protector.remaining_tokens is distinct from i.protector_tokens)
 then raise exception 'Reação 104 mudou antes da escolha';end if;
 if p_choice='duardin_refletir' and not can_reflect
 then raise exception 'Contra-ataque 104 indisponível';end if;
 update chaotic_internal.duardin_104_intents set choice=p_choice where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 perform public.chaotic_pass_preview_3x3_defense(p_lobby_id,p_expected_turn);
 return jsonb_build_object('status','chosen','turn_no',i.turn_no,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_104_protection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_104_protection(uuid,integer,text) to authenticated;

create function public.chaotic_preview_duardin_104_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_104_intents;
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
 select * into i from chaotic_internal.duardin_104_intents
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
  select * into attack from chaotic_internal.duardin_104_attack_context(p_lobby_id,p_expected_turn,false);
  src:=attack.source;
  perform chaotic_internal.assert_duardin_104_intent(i,src,attack.target,attack.attack_instance);
  protector:=chaotic_internal.duardin_3x3_protector(src,p_expected_turn);
 end if;
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção contra reflexão indisponível';end if;
  return jsonb_build_object('status','unavailable','turn_no',p_expected_turn);
 end if;
 if p_choice is null then
  return jsonb_build_object('status','awaiting_choice','turn_no',p_expected_turn,
   'target_slot',src.position,'raw_damage',2*i.raw_damage,'fire_die_roll',i.fire_die_roll,
   'tokens',protector.remaining_tokens);
 end if;
 update chaotic_internal.duardin_104_intents
 set reflection_response=p_choice,
  reflection_protector_slot=case when p_choice='duardin_proteger' then protector.position end,
  reflection_protector_instance=case when p_choice='duardin_proteger' then protector.creature_instance_id end,
  reflection_protector_tokens=case when p_choice='duardin_proteger' then protector.remaining_tokens end
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return jsonb_build_object('status','chosen','turn_no',p_expected_turn,'choice',p_choice);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_104_reflection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_104_reflection(uuid,integer,text) to authenticated;

create function chaotic_internal.duardin_104_knockout_matches(
 p_old public.chaotic_preview_3x3_hp_wallets,
 p_new public.chaotic_preview_3x3_hp_wallets,
 p_window public.chaotic_preview_3x3_defense_windows
) returns boolean language sql stable security invoker set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_preview_3x3_training_damage_events e
  join public.chaotic_preview_3x3_contact_intents c using(lobby_id,turn_no)
  where e.lobby_id=p_window.lobby_id and e.turn_no=p_window.turn_no
   and e.attack_instance_id=p_window.attack_instance_id and e.catalog_attack_id='104'
   and e.attacker_id=p_window.attacker_id and e.defender_id=p_window.defender_id
   and e.attacker_slot=p_window.attacker_slot and e.defender_slot=p_window.defender_slot
   and c.attacker_id=e.attacker_id and c.defender_id=e.defender_id
   and c.attacker_slot=e.attacker_slot and c.defender_slot=e.defender_slot
   and c.defender_creature_instance_id=p_old.creature_instance_id
   and c.defender_hp_at_contact=p_old.hp_remaining
   and e.lobby_id=p_new.lobby_id and e.defender_id=p_new.actor_id and e.defender_slot=p_new.position
   and e.hp_before=p_old.hp_remaining and e.hp_after=p_new.hp_remaining and e.hp_after=0
   and e.damage_dealt=p_old.hp_remaining and e.duardin_prevented_damage=0
   and e.fire_die_roll between 1 and 6 and e.base_damage=5*e.fire_die_roll
   and p_old.hp_remaining between 1 and e.base_damage
   and e.training_only and not e.official_hp_changed and not e.official_match_modified
   and e.effects_fully_resolved and not e.optional_reveal_pending
 )
$fn$;
revoke all on function chaotic_internal.duardin_104_knockout_matches(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,
 public.chaotic_preview_3x3_defense_windows
) from public,anon,authenticated;

-- Extend only the two verified owned-card checks. Borrowed cards and the
-- evidence paths already installed for the 101 and 105 stay active.
do $fire_knockout$
declare
 ko text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 audit text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 insert_ko constant text:=' insert into public.chaotic_preview_3x3_training_knockouts(';
 acid_proof constant text:=$patch$paid.resolution_status='training_elemental_acid_101_native_only'$patch$;
begin
 if md5(ko) is distinct from '35a5f86e30ceb666918a70673e57d40a'
  or md5(audit) is distinct from 'b28a1e9d6231d8432941c257a78172b1'
  or strpos(ko,insert_ko)=0 or strpos(audit,acid_proof)=0
 then raise exception 'Os triggers 3x3 mudaram; revise os nocautes do ataque 104';end if;
 ko:=replace(ko,$patch$paid.catalog_attack_id not in('101','105')$patch$,
                $patch$paid.catalog_attack_id not in('101','104','105')$patch$);
 ko:=replace(ko,insert_ko,$patch$ if paid.catalog_attack_id='104'
  and not chaotic_internal.duardin_104_knockout_matches(old,new,w)
 then raise exception 'Nocaute de Fogo Primordial sem recibo de dano validado';end if;
 insert into public.chaotic_preview_3x3_training_knockouts($patch$);
 execute ko;
 audit:=replace(audit,$patch$ko.catalog_attack_id in('101','105')$patch$,
                      $patch$ko.catalog_attack_id in('101','104','105')$patch$);
 execute replace(audit,acid_proof,$patch$paid.resolution_status=case ko.catalog_attack_id
      when '101' then 'training_elemental_acid_101_native_only'
      when '104' then 'training_fire_104_die_resolved' end$patch$);
end;
$fire_knockout$;
create or replace function public.chaotic_apply_preview_3x3_training_fire_104(
 p_lobby_id uuid,p_expected_turn integer
) returns public.chaotic_preview_3x3_training_damage_events
language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 i chaotic_internal.duardin_104_intents;
 attack record;
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 event_row public.chaotic_preview_3x3_training_damage_events;
 prevented integer:=0;
 reflected integer:=0;
 reflection_prevented integer:=0;
 die integer;
 raw_damage integer;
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
 select * into i from chaotic_internal.duardin_104_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 select * into event_row from public.chaotic_preview_3x3_training_damage_events e
  where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn and e.catalog_attack_id='104'
   and e.attacker_id=actor;
 if found then return event_row;end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is distinct from actor
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into attack from chaotic_internal.duardin_104_attack_context(p_lobby_id,p_expected_turn,false);
 src:=attack.source;
 dst:=attack.target;
 if i.lobby_id is not null then
  perform chaotic_internal.assert_duardin_104_intent(i,src,dst,attack.attack_instance);
  if i.choice is null then raise exception 'Escolha a reação 104 antes da liquidação';end if;
  die:=i.fire_die_roll;
  if i.choice<>'pass' then
   protector:=chaotic_internal.duardin_3x3_protector(dst,p_expected_turn);
   if protector.lobby_id is null or protector.position is distinct from i.protector_slot
    or protector.creature_instance_id is distinct from i.protector_instance
    or protector.remaining_tokens is distinct from i.protector_tokens
   then raise exception 'Reação 104 mudou antes da liquidação';end if;
   plan:=chaotic_internal.plan_duardin_reaction(i.raw_damage,dst.hp_remaining,src.hp_remaining,
    protector.remaining_tokens,'combat',true,true,true,false,protector.position=dst.position,false,true,i.choice);
   if plan->>'valid_input' is distinct from 'true' or plan->>'choice_accepted' is distinct from 'true'
   then raise exception 'Escolha 104 indisponível';end if;
   update public.chaotic_preview_3x3_allies set remaining_tokens=(plan->>'tokens_after')::smallint,updated_at=now()
    where lobby_id=p_lobby_id and actor_id=dst.actor_id and position=protector.position;
   prevented:=i.raw_damage-(plan->>'incoming_damage')::integer;
   reflected:=(plan->>'reflected_damage')::integer;
  end if;
 end if;
 if die is null then die:=floor(random()*6)::integer+1;end if;
 raw_damage:=5*die;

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
 after_hp:=greatest(0,dst.hp_remaining-raw_damage+prevented);
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,catalog_attack_id,base_damage,fire_die_roll,
  hp_before,hp_after,damage_dealt,duardin_prevented_damage,optional_reveal_pending,effects_fully_resolved
 ) values(p_lobby_id,p_expected_turn,actor,dst.actor_id,src.position,dst.position,
  attack.attack_instance,'104',raw_damage,die,dst.hp_remaining,after_hp,dst.hp_remaining-after_hp,prevented,false,true)
 returning * into event_row;
 if reflected>0 then
  insert into chaotic_internal.duardin_104_reflections(lobby_id,turn_no,raw_damage,hp_before,damage_events_before,prevented_damage)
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
  set training_damage_applied=true,resolution_status='training_fire_104_die_resolved'
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if i.lobby_id is not null then
  update chaotic_internal.duardin_104_intents set settled=true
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
revoke all on function public.chaotic_apply_preview_3x3_training_fire_104(uuid,integer)
 from public,anon,authenticated;
grant execute on function public.chaotic_apply_preview_3x3_training_fire_104(uuid,integer) to authenticated;
commit;
