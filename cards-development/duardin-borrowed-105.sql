-- STAGING ONLY. Install after the periodic Viper pilot and borrowed 105 v0.1.88.
begin;

alter table public.chaotic_preview_3x3_borrowed_105_base_events
 add column duardin_prevented_damage integer not null default 0 check(duardin_prevented_damage in(0,5)),
 drop constraint chaotic_preview_3x3_borrowed_105_base_events_nonnegative_hp_check,
 add constraint chaotic_borrowed_105_duardin_hp_check
 check(hp_after=greatest(0,hp_before-5+duardin_prevented_damage) and hp_after between 0 and 500);

create table chaotic_internal.duardin_borrowed_105_reactions (
 lobby_id uuid not null,
 turn_no integer not null,
 custody_id uuid not null references public.chaotic_preview_3x3_temporary_card_custody(id),
 attack_instance text not null,
 borrower_id uuid not null,
 defender_id uuid not null,
 attacker_slot smallint not null check(attacker_slot between 4 and 6),
 defender_slot smallint not null check(defender_slot between 4 and 6),
 attacker_instance text not null,
 defender_instance text not null,
 choice text not null check(choice in('duardin_proteger','duardin_refletir','pass')),
 defender_protector public.chaotic_preview_3x3_allies not null,
 reflection_response text check(reflection_response in('duardin_proteger','pass')),
 reflection_protector public.chaotic_preview_3x3_allies,
 reflected_hp_before integer check(reflected_hp_before between 1 and 500),
 reflected_damage_events_before integer check(reflected_damage_events_before between 0 and 119),
 reflected_prevented integer not null default 0 check(reflected_prevented in(0,10)),
 settled boolean not null default false,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references public.chaotic_preview_3x3_borrowed_105_plans(lobby_id,turn_no) on delete cascade,
 check(borrower_id<>defender_id),
 check(choice='duardin_refletir' or (reflection_response is null and reflected_hp_before is null)),
 check((reflection_response is not distinct from 'duardin_proteger')=((reflection_protector).lobby_id is not null)),
 check((reflected_hp_before is null)=(reflected_damage_events_before is null))
);
create table chaotic_internal.duardin_borrowed_105_receipts (
 lobby_id uuid not null,
 turn_no integer not null,
 custody_id uuid not null unique references public.chaotic_preview_3x3_temporary_card_custody(id),
 borrower_id uuid not null,
 receipt jsonb not null,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references public.chaotic_preview_3x3_borrowed_105_plans(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_borrowed_105_reactions enable row level security;
alter table chaotic_internal.duardin_borrowed_105_receipts enable row level security;
revoke all on chaotic_internal.duardin_borrowed_105_reactions,chaotic_internal.duardin_borrowed_105_receipts
 from public,anon,authenticated;

create function chaotic_internal.assert_duardin_borrowed_105_combatants(
 att public.chaotic_preview_3x3_hp_wallets,def public.chaotic_preview_3x3_hp_wallets
) returns void language plpgsql stable set search_path=''
as $fn$
declare
 hp public.chaotic_preview_3x3_hp_wallets;
begin
 foreach hp in array array[att,def] loop
  if hp.lobby_id is null or hp.hp_remaining<=0 or not exists(
   select 1 from public.chaotic_preview_3x3_allies a
   where (a.lobby_id,a.actor_id,a.position,a.creature_instance_id,a.creature_name)
    =(hp.lobby_id,hp.actor_id,hp.position,hp.creature_instance_id,hp.creature_name)
  ) then raise exception 'Combatentes do empréstimo divergem da formação';end if;
  if hp.creature_name='Duardin' then
   perform chaotic_internal.assert_duardin_3x3_champion(hp);
  end if;
 end loop;
end;
$fn$;
revoke all on function chaotic_internal.assert_duardin_borrowed_105_combatants(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets) from public,anon,authenticated;

create function chaotic_internal.duardin_borrowed_105_choice(
 p_lobby_id uuid,p_expected_turn integer,p_choice text,p_reflection boolean
) returns jsonb language plpgsql set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 plan public.chaotic_preview_3x3_borrowed_105_plans;
 c public.chaotic_preview_3x3_contact_intents;
 loan public.chaotic_preview_3x3_temporary_card_custody;
 att public.chaotic_preview_3x3_hp_wallets;
 def public.chaotic_preview_3x3_hp_wallets;
 r chaotic_internal.duardin_borrowed_105_reactions;
 protector public.chaotic_preview_3x3_allies;
 previous text;
 can_reflect boolean;
begin
 if p_choice is not null and (p_choice not in('duardin_proteger','duardin_refletir','pass')
  or (p_reflection and p_choice='duardin_refletir'))
 then raise exception 'Escolha inválida para dano do Vento Forte emprestado';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
 then raise exception 'Reação emprestada restrita aos jogadores do treino';end if;
 select * into plan from public.chaotic_preview_3x3_borrowed_105_plans
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if plan.lobby_id is null or actor is distinct from
    (case when p_reflection then plan.borrower_id else plan.defender_id end)
 then raise exception 'Somente o jogador atingido pode escolher a reação emprestada';end if;
 select * into r from chaotic_internal.duardin_borrowed_105_reactions
  where lobby_id=p_lobby_id and turn_no=p_expected_turn and custody_id=plan.custody_id for update;
 previous:=case when p_reflection then r.reflection_response else r.choice end;
 if previous is not null and plan.state<>'cancelled' then
  if p_choice is not null and previous is distinct from p_choice
  then raise exception 'Escolha do Vento Forte emprestado já registrada';end if;
  return jsonb_build_object('turn_no',p_expected_turn,'status','chosen','choice',previous);
 end if;
 if m.status<>'active' or m.turn_no is distinct from p_expected_turn
  or m.current_player is distinct from plan.borrower_id
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
   and l.status='ready' and l.expires_at>now() and l.host_id=m.host_id and l.guest_id=m.guest_id)
  or plan.state is distinct from (case when p_reflection then 'defender_passed_preview' else 'awaiting_defender' end)
 then raise exception 'Janela de reação emprestada encerrada';end if;
 if p_reflection and (r.choice is distinct from 'duardin_refletir' or r.settled) then
  if p_choice is not null then raise exception 'Proteção contra reflexão emprestada indisponível';end if;
  return jsonb_build_object('turn_no',p_expected_turn,'status','unavailable');
 end if;
 select * into c from public.chaotic_preview_3x3_contact_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 select * into loan from public.chaotic_preview_3x3_temporary_card_custody
  where lobby_id=p_lobby_id and id=plan.custody_id for update;
 select * into att from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=plan.borrower_id and position=plan.attacker_slot for update;
 select * into def from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=plan.defender_id and position=plan.defender_slot for update;
 if loan.id is null or loan.custody_state<>'held' or not loan.training_only
  or loan.catalog_attack_id<>'105' or loan.granted_turn>=p_expected_turn
  or loan.borrower_id is distinct from plan.borrower_id or loan.source_actor_id is distinct from plan.defender_id
  or c.attacker_id is distinct from plan.borrower_id or c.defender_id is distinct from plan.defender_id
  or c.attacker_slot is distinct from plan.attacker_slot or c.defender_slot is distinct from plan.defender_slot
  or c.attacker_creature_instance_id is distinct from att.creature_instance_id
  or c.defender_creature_instance_id is distinct from def.creature_instance_id
  or c.attacker_hp_at_contact is distinct from att.hp_remaining
  or c.defender_hp_at_contact is distinct from def.hp_remaining or plan.hp_before is distinct from def.hp_remaining
 then raise exception 'Ataque emprestado diverge do contato ou da custódia';end if;
 perform chaotic_internal.assert_duardin_borrowed_105_combatants(att,def);
 protector:=chaotic_internal.duardin_3x3_protector(case when p_reflection then att else def end,p_expected_turn);
 if protector.lobby_id is null then
  if p_choice is not null then raise exception 'Proteção emprestada indisponível';end if;
  return jsonb_build_object('turn_no',p_expected_turn,'status','unavailable');
 end if;
 can_reflect:=not p_reflection and protector.position=def.position
  and protector.creature_instance_id=def.creature_instance_id and protector.remaining_tokens>=2
  and att.damage_events<120;
 if p_choice is null then
  return jsonb_build_object('turn_no',p_expected_turn,'status','awaiting_choice',
   'tokens',protector.remaining_tokens,'target_slot',case when p_reflection then att.position else def.position end,
   'raw_damage',case when p_reflection then 10 else 5 end,'reflect_available',can_reflect);
 end if;
 if p_choice='duardin_refletir' and can_reflect is not true
 then raise exception 'Contra-ataque emprestado indisponível';end if;
 if p_reflection then
  update chaotic_internal.duardin_borrowed_105_reactions
  set reflection_response=p_choice,reflection_protector=case when p_choice='duardin_proteger' then protector end
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 else
  insert into chaotic_internal.duardin_borrowed_105_reactions(
   lobby_id,turn_no,custody_id,attack_instance,borrower_id,defender_id,attacker_slot,defender_slot,
   attacker_instance,defender_instance,choice,defender_protector
  ) values(p_lobby_id,p_expected_turn,loan.id,loan.source_attack_instance_id,att.actor_id,def.actor_id,
   att.position,def.position,att.creature_instance_id,def.creature_instance_id,p_choice,protector);
  perform public.chaotic_pass_preview_3x3_borrowed_105_priority(p_lobby_id,p_expected_turn);
 end if;
 return jsonb_build_object('turn_no',p_expected_turn,'status','chosen','choice',p_choice);
end;
$fn$;
revoke all on function chaotic_internal.duardin_borrowed_105_choice(uuid,integer,text,boolean)
 from public,anon,authenticated;

create function public.chaotic_preview_duardin_borrowed_105_protection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language sql security definer set search_path=''
as $fn$
 select chaotic_internal.duardin_borrowed_105_choice(p_lobby_id,p_expected_turn,p_choice,false)
$fn$;
create function public.chaotic_preview_duardin_borrowed_105_reflection(
 p_lobby_id uuid,p_expected_turn integer,p_choice text default null
) returns jsonb language sql security definer set search_path=''
as $fn$
 select chaotic_internal.duardin_borrowed_105_choice(p_lobby_id,p_expected_turn,p_choice,true)
$fn$;
revoke all on function public.chaotic_preview_duardin_borrowed_105_protection(uuid,integer,text),
 public.chaotic_preview_duardin_borrowed_105_reflection(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_borrowed_105_protection(uuid,integer,text),
 public.chaotic_preview_duardin_borrowed_105_reflection(uuid,integer,text) to authenticated;

create function chaotic_internal.apply_duardin_borrowed_105_reaction(
 plan public.chaotic_preview_3x3_borrowed_105_plans,
 loan public.chaotic_preview_3x3_temporary_card_custody,
 att public.chaotic_preview_3x3_hp_wallets,def public.chaotic_preview_3x3_hp_wallets
) returns table(prevented integer,reflected integer)
language plpgsql set search_path=''
as $fn$
declare
 r chaotic_internal.duardin_borrowed_105_reactions;
 protector public.chaotic_preview_3x3_allies;
 reaction jsonb;
 reflection_prevented integer:=0;
begin
 prevented:=0;
 reflected:=0;
 select * into r from chaotic_internal.duardin_borrowed_105_reactions d
 where d.lobby_id=plan.lobby_id and d.turn_no=plan.turn_no for update;
 if not found then return next;return;end if;
 if r.settled or r.custody_id is distinct from loan.id
  or r.attack_instance is distinct from loan.source_attack_instance_id
  or (r.borrower_id,r.defender_id,r.attacker_slot,r.defender_slot,r.attacker_instance,r.defender_instance)
   is distinct from (att.actor_id,def.actor_id,att.position,def.position,att.creature_instance_id,def.creature_instance_id)
 then raise exception 'Reserva Duardin não corresponde ao empréstimo';end if;
 perform chaotic_internal.assert_duardin_borrowed_105_combatants(att,def);
 if r.choice='pass' then return next;return;end if;

 protector:=chaotic_internal.duardin_3x3_protector(def,plan.turn_no);
 if (protector.position,protector.creature_instance_id,protector.remaining_tokens) is distinct from
  ((r.defender_protector).position,(r.defender_protector).creature_instance_id,(r.defender_protector).remaining_tokens)
 then raise exception 'Proteção do defensor mudou antes da liquidação emprestada';end if;
 reaction:=chaotic_internal.plan_duardin_reaction(5,def.hp_remaining,att.hp_remaining,protector.remaining_tokens,
  'combat',true,true,true,false,protector.position=def.position,false,true,r.choice);
 if reaction->>'valid_input' is distinct from 'true' or reaction->>'choice_accepted' is distinct from 'true'
 then raise exception 'Reação emprestada indisponível';end if;
 update public.chaotic_preview_3x3_allies a
 set remaining_tokens=(reaction->>'tokens_after')::smallint,updated_at=now()
 where a.lobby_id=plan.lobby_id and a.actor_id=def.actor_id and a.position=protector.position;
 prevented:=5-(reaction->>'incoming_damage')::integer;
 reflected:=(reaction->>'reflected_damage')::integer;

 if reflected>0 then
  if att.damage_events>=120 then raise exception 'Limite de eventos de dano do atacante';end if;
  if r.reflection_response is distinct from 'pass' then
   protector:=chaotic_internal.duardin_3x3_protector(att,plan.turn_no);
   if r.reflection_response='duardin_proteger' then
    if (protector.position,protector.creature_instance_id,protector.remaining_tokens) is distinct from
     ((r.reflection_protector).position,(r.reflection_protector).creature_instance_id,(r.reflection_protector).remaining_tokens)
    then raise exception 'Proteção contra o reflexo mudou';end if;
    update public.chaotic_preview_3x3_allies a set remaining_tokens=remaining_tokens-1,updated_at=now()
    where a.lobby_id=plan.lobby_id and a.actor_id=att.actor_id and a.position=protector.position;
    reflection_prevented:=reflected;
   elsif protector.lobby_id is not null then
    raise exception 'Escolha a reação do atacante ao dano refletido';
   end if;
  end if;
  update chaotic_internal.duardin_borrowed_105_reactions d
  set reflected_hp_before=att.hp_remaining,reflected_damage_events_before=att.damage_events,
      reflected_prevented=reflection_prevented
  where d.lobby_id=plan.lobby_id and d.turn_no=plan.turn_no;
  if reflection_prevented=0 then
   update public.chaotic_preview_3x3_hp_wallets h
   set hp_remaining=greatest(0,h.hp_remaining-reflected),damage_events=h.damage_events+1
   where h.lobby_id=att.lobby_id and h.actor_id=att.actor_id and h.position=att.position;
  end if;
 end if;
 return next;
end;
$fn$;
revoke all on function chaotic_internal.apply_duardin_borrowed_105_reaction(
 public.chaotic_preview_3x3_borrowed_105_plans,public.chaotic_preview_3x3_temporary_card_custody,
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets) from public,anon,authenticated;

do $reflection_view$
declare
 definition text:=pg_get_viewdef('chaotic_internal.duardin_3x3_reflection_events'::regclass);
begin
 execute 'create or replace view chaotic_internal.duardin_3x3_reflection_events as '||
 rtrim(definition,E';\n ')||$view$
 union all
 select r.lobby_id,r.turn_no,'105'::text,r.borrower_id,r.defender_id,r.attacker_slot,r.defender_slot,
  r.attacker_instance,r.defender_instance,r.attack_instance,10,r.reflected_hp_before,
  greatest(0,r.reflected_hp_before-10+r.reflected_prevented),r.reflected_damage_events_before,
  r.reflected_prevented,r.settled
 from chaotic_internal.duardin_borrowed_105_reactions r
 where r.choice='duardin_refletir' and r.reflected_hp_before is not null
 $view$;
end;
$reflection_view$;

create function chaotic_internal.validate_duardin_borrowed_105_outcome(
 o public.chaotic_preview_3x3_training_outcomes
) returns boolean language plpgsql stable set search_path=''
as $fn$
declare
 teams uuid[];
 defeated uuid;
 winner uuid;
begin
 if not exists(
  select 1 from chaotic_internal.duardin_borrowed_105_reactions r
  join public.chaotic_match_turns m on m.lobby_id=r.lobby_id and m.turn_no=r.turn_no
  join public.chaotic_preview_3x3_borrowed_105_plans p on p.lobby_id=r.lobby_id and p.turn_no=r.turn_no
  join public.chaotic_preview_3x3_borrowed_105_base_events e on e.lobby_id=r.lobby_id and e.turn_no=r.turn_no
  join public.chaotic_preview_3x3_temporary_card_custody loan on loan.id=r.custody_id and loan.lobby_id=r.lobby_id
  join public.chaotic_preview_3x3_attack_hand original on original.lobby_id=r.lobby_id
   and original.actor_id=loan.source_actor_id and original.card_slot=loan.source_card_slot
  join public.chaotic_preview_3x3_hp_wallets src
   on src.lobby_id=r.lobby_id and src.actor_id=r.borrower_id and src.position=r.attacker_slot
  join public.chaotic_preview_3x3_hp_wallets dst
   on dst.lobby_id=r.lobby_id and dst.actor_id=r.defender_id and dst.position=r.defender_slot
  where r.lobby_id=o.lobby_id and r.turn_no=o.decided_turn
   and m.status='active' and m.current_player=r.borrower_id and auth.uid()=r.borrower_id
   and r.defender_id=case when m.host_id=r.borrower_id then m.guest_id else m.host_id end
   and r.settled and r.choice='duardin_refletir' and r.reflected_hp_before is not null
   and p.custody_id=r.custody_id and p.borrower_id=r.borrower_id and p.defender_id=r.defender_id
   and p.attacker_slot=r.attacker_slot and p.defender_slot=r.defender_slot
   and p.state='base_resolved_no_optional_reveal' and p.payment_applied and p.damage_applied
   and e.custody_id=r.custody_id and e.borrower_id=r.borrower_id and e.defender_id=r.defender_id
   and e.duardin_prevented_damage=0 and e.hp_before=p.hp_before and e.hp_after=p.hp_base_after
   and e.attack_cost=1 and e.base_damage=5 and e.points_after=e.points_before-1
   and loan.custody_state='released' and loan.released_turn=r.turn_no and loan.catalog_attack_id='105'
   and loan.borrower_id=r.borrower_id and loan.source_actor_id=r.defender_id
   and original.attack_instance_id=r.attack_instance and original.card_state='deck' and not original.original_card_consumed
   and src.creature_instance_id=r.attacker_instance and src.hp_remaining=greatest(0,r.reflected_hp_before-10+r.reflected_prevented)
   and src.damage_events=r.reflected_damage_events_before+case when r.reflected_prevented>0 then 0 else 1 end
   and dst.creature_instance_id=r.defender_instance and dst.hp_remaining=e.hp_after
   and (e.hp_after>0 or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts ko
     where ko.lobby_id=r.lobby_id and ko.turn_no=r.turn_no and ko.custody_id=r.custody_id
      and ko.defender_id=r.defender_id and ko.defender_slot=r.defender_slot
      and ko.defender_creature_instance_id=r.defender_instance and ko.hp_before=e.hp_before))
 ) then return false;end if;
 teams:=chaotic_internal.duardin_3x3_defeated_teams(o.lobby_id);
 if cardinality(teams)=0 then return false;end if;
 if cardinality(teams)=1 then
  defeated:=teams[1];
  select case when defeated=host_id then guest_id else host_id end into winner
  from public.chaotic_match_turns where lobby_id=o.lobby_id;
 end if;
 return o.winner_id is not distinct from winner and o.defeated_id is not distinct from defeated;
end;
$fn$;
revoke all on function chaotic_internal.validate_duardin_borrowed_105_outcome(public.chaotic_preview_3x3_training_outcomes)
 from public,anon,authenticated;

do $install$
declare
 native text:=pg_get_functiondef('public.chaotic_settle_preview_3x3_borrowed_105_base(uuid,integer)'::regprocedure);
 settlement text;
 audit text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 turn_guard text:=pg_get_functiondef('public.chaotic_guard_borrowed_105_optional_reveal_turn()'::regprocedure);
 checkpoint text:=pg_get_functiondef('public.chaotic_get_preview_3x3_resume_status(uuid)'::regprocedure);
 pass_turn text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 priority_status text:=pg_get_functiondef('public.chaotic_get_preview_3x3_borrowed_105_priority(uuid)'::regprocedure);
 match_lock constant text:=' select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;';
 original_damage constant text:=$old$ update public.chaotic_preview_3x3_hp_wallets
  set hp_remaining=greatest(0,hp_remaining-5),damage_events=damage_events+1
  where lobby_id=p_lobby_id and actor_id=plan.defender_id
    and position=plan.defender_slot and hp_remaining=plan.hp_before;
 get diagnostics updated=row_count;
 if updated<>1 then raise exception 'Dano de treino não efetuado';end if;$old$;
begin
 if md5(native) is distinct from 'f3f95b16a886bf0c3f02c70ff04a0a43'
  or md5(audit) is distinct from '911c0488c4a873cc7220d09e6c706add'
  or md5(turn_guard) is distinct from '00363c0f3c6dd71e98f48953579c4b2e'
  or md5(checkpoint) is distinct from 'b0c766d591871f3fb2397750ba4b73ad'
  or md5(pass_turn) is distinct from '86566fb296f036e959d34c7034fb41c9'
  or md5(priority_status) is distinct from '54b58141301fbef4d8cc366a5582a3a3'
 then raise exception 'As RPCs de Vento Forte emprestado mudaram; revise a integração Duardin';end if;
 settlement:=replace(native,'public.chaotic_settle_preview_3x3_borrowed_105_base(',
  'public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(');
 settlement:=replace(settlement,$old$
 team_units integer;
 dead_units integer;
 outcome_recorded boolean:=false;$old$,$new$
 answer jsonb;
 prevented integer;
 reflected integer;
 defeated_teams uuid[];
 defeated uuid;
 after_hp integer;
 outcome_recorded boolean:=false;$new$);
 settlement:=replace(settlement,match_lock,match_lock||$new$
 if m.lobby_id is not null and actor in(m.host_id,m.guest_id) then
  select q.receipt into answer from chaotic_internal.duardin_borrowed_105_receipts q
  join public.chaotic_preview_3x3_borrowed_105_plans p using(lobby_id,turn_no,custody_id)
  where q.lobby_id=p_lobby_id and q.turn_no=p_expected_turn and q.borrower_id=actor;
  if found then return answer;end if;
 end if;$new$);
 settlement:=replace(settlement,' update public.chaotic_preview_3x3_attack_wallets',$new$
 select a.prevented,a.reflected into prevented,reflected
  from chaotic_internal.apply_duardin_borrowed_105_reaction(plan,loan,att,def) a;
 after_hp:=greatest(0,def.hp_remaining-5+prevented);
 update public.chaotic_preview_3x3_attack_wallets$new$);
 settlement:=replace(settlement,original_damage,$new$
 if prevented=0 then
  update public.chaotic_preview_3x3_hp_wallets
  set hp_remaining=after_hp,damage_events=damage_events+1
  where lobby_id=p_lobby_id and actor_id=plan.defender_id
    and position=plan.defender_slot and hp_remaining=plan.hp_before;
  get diagnostics updated=row_count;
  if updated<>1 then raise exception 'Dano de treino não efetuado';end if;
 end if;$new$);
 settlement:=replace(settlement,$old$
  points_after,hp_before,hp_after
 ) values(p_lobby_id,p_expected_turn,actor,plan.defender_id,loan.id,
  before_points,before_points-1,plan.hp_before,greatest(0,plan.hp_before-5));$old$,$new$
  points_after,hp_before,hp_after,duardin_prevented_damage
 ) values(p_lobby_id,p_expected_turn,actor,plan.defender_id,loan.id,
  before_points,before_points-1,plan.hp_before,after_hp,prevented);$new$);
 settlement:=left(settlement,strpos(settlement,' -- If the third and final defender is defeated')-1)||$new$
 update chaotic_internal.duardin_borrowed_105_reactions set settled=true
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if after_hp=0 or reflected>0 then
  if (select count(*) from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=p_lobby_id and h.actor_id in(m.host_id,m.guest_id))<>6
  then raise exception 'Equipe 3x3 incompleta no nocaute';end if;
  defeated_teams:=chaotic_internal.duardin_3x3_defeated_teams(p_lobby_id);
  outcome_recorded:=cardinality(defeated_teams)>0;
  if outcome_recorded then
   if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;
   insert into public.chaotic_preview_3x3_training_outcomes(
    lobby_id,decided_turn,winner_id,defeated_id,duardin_reflection
   ) values(p_lobby_id,p_expected_turn,
    case when defeated=m.host_id then m.guest_id when defeated=m.guest_id then m.host_id end,
    defeated,reflected>0);
   if exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody active
    where active.lobby_id=p_lobby_id and active.custody_state='held')
   then raise exception 'O treino não encerrou todas as custódias temporárias';end if;
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;
  end if;
 end if;
 answer:=jsonb_build_object(
  'status','base_resolved_no_optional_reveal',
  'points_before',before_points,'points_after',before_points-1,
  'hp_before',plan.hp_before,'hp_after',after_hp,'base_damage',5,
  'duardin_prevented_damage',prevented,'reflected_damage',reflected,
  'optional_reveal_applied',false,'optional_reveal_pending',prevented=0 and not outcome_recorded,
  'borrowed_card_returned',true,'training_outcome_recorded',outcome_recorded,
  'winner_id',case when defeated=m.host_id then m.guest_id when defeated=m.guest_id then m.host_id end,
  'official_match_modified',false,'experience_awarded',false,'currency_awarded',false);
 insert into chaotic_internal.duardin_borrowed_105_receipts(lobby_id,turn_no,custody_id,borrower_id,receipt)
 values(p_lobby_id,p_expected_turn,loan.id,actor,answer);
 return answer;
end;
$function$;
$new$;
 execute settlement;

 -- The existing endpoint still works for ordinary borrowed attacks, but
 -- a reserved Duardin reaction must be settled by the staged resolver.
 execute replace(native,' select * into loan from public.chaotic_preview_3x3_temporary_card_custody',$new$
 if exists(select 1 from chaotic_internal.duardin_borrowed_105_reactions r
    where r.lobby_id=p_lobby_id and r.turn_no=p_expected_turn)
 then raise exception 'Reação Duardin reservada; use a liquidação emprestada com reação';end if;
 select * into loan from public.chaotic_preview_3x3_temporary_card_custody$new$);
 execute replace(audit,' if new.duardin_reflection then',$new$
 if new.duardin_reflection and chaotic_internal.validate_duardin_borrowed_105_outcome(new)
 then return new;end if;
 if new.duardin_reflection then$new$);
 execute replace(checkpoint,'  phase:=case',$new$
  if attack_owner is null and damage_card is null then
   select paid.borrower_id,'105',paid.duardin_prevented_damage=0 and not exists(
    select 1 from public.chaotic_preview_3x3_borrowed_105_reveal_events e
    where e.lobby_id=paid.lobby_id and e.turn_no=paid.turn_no
   ) into attack_owner,damage_card,pending_reveal
   from public.chaotic_preview_3x3_borrowed_105_base_events paid
   join public.chaotic_preview_3x3_borrowed_105_plans p using(lobby_id,turn_no,custody_id)
   where paid.lobby_id=p_lobby_id and paid.turn_no=match_state.turn_no
    and paid.borrower_id=match_state.current_player
    and p.state='base_resolved_no_optional_reveal' and p.payment_applied and p.damage_applied;
   paid_damage_applied:=found;
  end if;
  phase:=case$new$);
 execute replace(pass_turn,'and ev.hp_after=ev.hp_before-5',
  'and ev.hp_after=greatest(0,ev.hp_before-5+ev.duardin_prevented_damage)');
 execute replace(turn_guard,'   where paid.lobby_id=old.lobby_id and paid.turn_no=old.turn_no',$new$
   where paid.lobby_id=old.lobby_id and paid.turn_no=old.turn_no and paid.duardin_prevented_damage=0$new$);
 execute replace(priority_status,$old$  'original_owner_changed',false);$old$,$new$
  'optional_reveal_pending',exists(select 1 from public.chaotic_preview_3x3_borrowed_105_base_events paid
   where paid.lobby_id=p_lobby_id and paid.turn_no=m.turn_no and paid.duardin_prevented_damage=0
    and not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_reveal_events e
      where e.lobby_id=paid.lobby_id and e.turn_no=paid.turn_no)),
  'original_owner_changed',false);$new$);
end;
$install$;
revoke all on function public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(uuid,integer) to authenticated;
commit;
