-- STAGING ONLY. Install after duardin-106-payment.sql and the original 206 inspection.
begin;

create table chaotic_internal.duardin_106_poison_turns (
 lobby_id uuid not null references public.chaotic_match_turns(lobby_id) on delete cascade,
 turn_no integer not null check(turn_no between 1 and 120),
 victim_id uuid not null,
 choices jsonb not null check(jsonb_typeof(choices)='object'),
 receipt public.chaotic_match_turns,
 primary key(lobby_id,turn_no)
);
create table chaotic_internal.duardin_106_poison_ticks (
 lobby_id uuid not null,
 turn_no integer not null,
 position smallint not null check(position between 4 and 6),
 creature_instance_id text not null,
 source_turn integer not null check(source_turn between 1 and turn_no-1),
 source_attacker_id uuid not null,
 hp_before integer not null check(hp_before between 1 and 500),
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 protected boolean not null,
 hp_after integer generated always as (greatest(0,hp_before-case when protected then 0 else 5 end)) stored,
 primary key(lobby_id,turn_no,position),
 foreign key(lobby_id,turn_no) references chaotic_internal.duardin_106_poison_turns(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_106_poison_turns enable row level security;
alter table chaotic_internal.duardin_106_poison_ticks enable row level security;
revoke all on chaotic_internal.duardin_106_poison_turns,chaotic_internal.duardin_106_poison_ticks
 from public,anon,authenticated;

-- Ordinary outcomes still reference the contact of the decided turn. Poison
-- keeps that foreign key tied to the authenticated hit that caused the status.
do $contact_fk$
begin
 if not exists(select 1 from pg_constraint
  where conrelid='public.chaotic_preview_3x3_training_outcomes'::regclass
   and conname='chaotic_3x3_result_contact_v0184_fk'
   and pg_get_constraintdef(oid)='FOREIGN KEY (lobby_id, decided_turn) REFERENCES chaotic_preview_3x3_contact_intents(lobby_id, turn_no) ON DELETE CASCADE')
 then raise exception 'A origem do resultado 3x3 mudou; revise a integração do veneno';end if;
end;
$contact_fk$;
alter table public.chaotic_preview_3x3_training_outcomes
 add column viper_source_turn integer,
 add constraint chaotic_training_outcome_viper_source check(
  viper_source_turn is null or (viper_source_turn between 1 and decided_turn-1 and not duardin_reflection)),
 add column evidence_contact_turn integer generated always as (coalesce(viper_source_turn,decided_turn)) stored,
 drop constraint chaotic_3x3_result_contact_v0184_fk,
 add constraint chaotic_3x3_result_contact_v0184_fk foreign key(lobby_id,evidence_contact_turn)
  references public.chaotic_preview_3x3_contact_intents(lobby_id,turn_no) on delete cascade;

create function chaotic_internal.duardin_106_tick_targets(p_lobby_id uuid,p_victim uuid,p_turn integer)
returns table(target_slot smallint,creature_instance_id text,source_turn integer,source_attacker_id uuid,
 hp_before integer,damage_events_before integer)
language sql stable set search_path=''
as $fn$
 select s.position,s.creature_instance_id,s.source_turn,s.source_attacker_id,h.hp_remaining,h.damage_events
 from public.chaotic_preview_3x3_poison_statuses s
 join public.chaotic_preview_3x3_hp_wallets h
  using(lobby_id,actor_id,position,creature_instance_id)
 where s.lobby_id=p_lobby_id and s.actor_id=p_victim and s.source_turn<p_turn and h.hp_remaining>0
 order by s.position
$fn$;
revoke all on function chaotic_internal.duardin_106_tick_targets(uuid,uuid,integer) from public,anon,authenticated;

create function chaotic_internal.duardin_106_tick_protector(p_lobby_id uuid,p_victim uuid,p_turn integer)
returns public.chaotic_preview_3x3_allies
language plpgsql set search_path=''
as $fn$
declare
 victim public.chaotic_preview_3x3_hp_wallets;
begin
 select h.* into victim from chaotic_internal.duardin_106_tick_targets(p_lobby_id,p_victim,p_turn) t
 join public.chaotic_preview_3x3_hp_wallets h on h.lobby_id=p_lobby_id and h.actor_id=p_victim
  and h.position=t.target_slot and h.creature_instance_id=t.creature_instance_id
 order by h.position limit 1;
 if not found then return null;end if;
 return chaotic_internal.duardin_3x3_protector(victim,p_turn);
end;
$fn$;
revoke all on function chaotic_internal.duardin_106_tick_protector(uuid,uuid,integer) from public,anon,authenticated;

create function public.chaotic_preview_duardin_106_poison(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 protector public.chaotic_preview_3x3_allies;
 slots jsonb;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if actor is null or m.lobby_id is null or m.status<>'active'
  or m.current_player is distinct from actor or m.turn_no is distinct from p_expected_turn
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
   and l.status='ready' and l.expires_at>now() and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Somente o jogador no turno ativo pode consultar o veneno 3x3';end if;
 select coalesce(jsonb_agg(target_slot order by target_slot),'[]'::jsonb) into slots
  from chaotic_internal.duardin_106_tick_targets(p_lobby_id,actor,p_expected_turn);
 protector:=chaotic_internal.duardin_106_tick_protector(p_lobby_id,actor,p_expected_turn);
 return jsonb_build_object('turn_no',p_expected_turn,'damage',5,'target_slots',slots,
  'tokens',coalesce(protector.remaining_tokens,0));
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_106_poison(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_106_poison(uuid,integer) to authenticated;

create function chaotic_internal.duardin_106_tick_knockout(
 p_old public.chaotic_preview_3x3_hp_wallets,p_new public.chaotic_preview_3x3_hp_wallets
) returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_match_turns m
  join chaotic_internal.duardin_106_poison_turns b on b.lobby_id=m.lobby_id and b.turn_no=m.turn_no
  join chaotic_internal.duardin_106_poison_ticks t on t.lobby_id=b.lobby_id and t.turn_no=b.turn_no
  join public.chaotic_preview_3x3_poison_statuses s
   on s.lobby_id=t.lobby_id and s.actor_id=b.victim_id and s.position=t.position
   and s.creature_instance_id=t.creature_instance_id and s.source_turn=t.source_turn
   and s.source_attacker_id=t.source_attacker_id
  where m.lobby_id=p_old.lobby_id and m.status='active' and b.victim_id=m.current_player
   and b.victim_id=auth.uid() and b.victim_id=p_old.actor_id and (b.receipt).lobby_id is null
   and t.position=p_old.position and t.creature_instance_id=p_old.creature_instance_id
   and t.hp_before=p_old.hp_remaining and t.hp_after=p_new.hp_remaining and t.hp_after=0
   and p_old.damage_events=t.damage_events_before and p_new.damage_events=t.damage_events_before+1
   and p_new.creature_instance_id=p_old.creature_instance_id and p_new.creature_name=p_old.creature_name
   and p_new.hp_max=p_old.hp_max
 )
$fn$;
revoke all on function chaotic_internal.duardin_106_tick_knockout(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets) from public,anon,authenticated;

create function chaotic_internal.duardin_106_tick_outcome(o public.chaotic_preview_3x3_training_outcomes)
returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_match_turns m
  join chaotic_internal.duardin_106_poison_turns b on b.lobby_id=m.lobby_id and b.turn_no=m.turn_no
  join chaotic_internal.duardin_106_poison_ticks t on t.lobby_id=b.lobby_id and t.turn_no=b.turn_no
  join public.chaotic_preview_3x3_hp_wallets h
   on h.lobby_id=t.lobby_id and h.actor_id=b.victim_id and h.position=t.position
   and h.creature_instance_id=t.creature_instance_id and h.hp_remaining=t.hp_after
   and h.damage_events=t.damage_events_before+1
  where m.lobby_id=o.lobby_id and m.status='active' and m.turn_no=o.decided_turn
   and auth.uid()=m.current_player and b.victim_id=m.current_player and (b.receipt).lobby_id is null
   and o.defeated_id=b.victim_id and t.hp_after=0 and o.winner_id=t.source_attacker_id
   and o.viper_source_turn=t.source_turn
   and o.winner_id=case when b.victim_id=m.host_id then m.guest_id else m.host_id end
   and chaotic_internal.duardin_3x3_defeated_teams(o.lobby_id)=array[b.victim_id]
 )
$fn$;
revoke all on function chaotic_internal.duardin_106_tick_outcome(public.chaotic_preview_3x3_training_outcomes)
 from public,anon,authenticated;

create function chaotic_internal.settle_duardin_106_tick(
 m public.chaotic_match_turns,p_choices jsonb
) returns boolean language plpgsql set search_path=''
as $fn$
declare
 victim uuid:=m.current_player;
 protector public.chaotic_preview_3x3_allies;
 expected_keys text[];
 supplied_keys text[];
 used_tokens integer;
begin
 select array_agg(target_slot::text order by target_slot) into expected_keys
 from chaotic_internal.duardin_106_tick_targets(m.lobby_id,victim,m.turn_no);
 if expected_keys is null then
  if p_choices<>'{}'::jsonb then raise exception 'Nenhum dano de veneno no turno';end if;
  return false;
 end if;

 -- All ticks share the end-of-turn protection window. Freeze the live
 -- protector and available tokens before applying any damage in this batch.
 protector:=chaotic_internal.duardin_106_tick_protector(m.lobby_id,victim,m.turn_no);
 select array_agg(key order by key),count(*) filter (where value='"duardin_proteger"'::jsonb)
 into supplied_keys,used_tokens from jsonb_each(p_choices);
 if protector.lobby_id is not null and supplied_keys is distinct from expected_keys then
  raise exception 'Escolha proteger ou recusar cada dano do veneno antes de passar o turno';
 end if;
 if protector.lobby_id is null and supplied_keys is not null then
  raise exception 'Proteção contra veneno indisponível';
 end if;
 if used_tokens>coalesce(protector.remaining_tokens,0) then
  raise exception 'Fichas insuficientes para proteger contra o veneno';
 end if;

 insert into chaotic_internal.duardin_106_poison_turns(lobby_id,turn_no,victim_id,choices)
 values(m.lobby_id,m.turn_no,victim,p_choices);
 insert into chaotic_internal.duardin_106_poison_ticks(
  lobby_id,turn_no,position,creature_instance_id,source_turn,source_attacker_id,hp_before,damage_events_before,protected
 )
 select m.lobby_id,m.turn_no,target_slot,creature_instance_id,source_turn,source_attacker_id,
  hp_before,damage_events_before,coalesce(p_choices->>target_slot::text='duardin_proteger',false)
 from chaotic_internal.duardin_106_tick_targets(m.lobby_id,victim,m.turn_no);
 if used_tokens>0 then
  update public.chaotic_preview_3x3_allies set remaining_tokens=remaining_tokens-used_tokens,updated_at=now()
  where lobby_id=m.lobby_id and actor_id=victim and position=protector.position;
 end if;
 update public.chaotic_preview_3x3_hp_wallets h
 set hp_remaining=t.hp_after,damage_events=h.damage_events+1
 from chaotic_internal.duardin_106_poison_ticks t
 where t.lobby_id=m.lobby_id and t.turn_no=m.turn_no
  and h.lobby_id=t.lobby_id and h.actor_id=victim and h.position=t.position
  and h.creature_instance_id=t.creature_instance_id and not t.protected;

 if chaotic_internal.duardin_3x3_defeated_teams(m.lobby_id)=array[victim] then
  insert into public.chaotic_preview_3x3_training_outcomes(lobby_id,decided_turn,winner_id,defeated_id,viper_source_turn)
  select m.lobby_id,m.turn_no,source_attacker_id,victim,source_turn
  from chaotic_internal.duardin_106_poison_ticks
  where lobby_id=m.lobby_id and turn_no=m.turn_no and hp_after=0
  order by position limit 1;
  update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=m.lobby_id;
  return true;
 end if;
 return false;
end;
$fn$;
revoke all on function chaotic_internal.settle_duardin_106_tick(public.chaotic_match_turns,jsonb)
 from public,anon,authenticated;

do $install$
declare
 pass_turn text:=pg_get_functiondef('public.chaotic_pass_turn(uuid,integer)'::regprocedure);
 knockout text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 outcome text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 source_guard text:=pg_get_functiondef('public.chaotic_guard_preview_3x3_poison_source()'::regprocedure);
 crystal text:=pg_get_functiondef('public.chaotic_inspect_preview_3x3_poison_crystal_206(uuid,integer)'::regprocedure);
 projections text:=pg_get_functiondef('public.chaotic_preview_duardin_105_knockouts(uuid)'::regprocedure);
begin
 if md5(pass_turn) is distinct from '5df29c8b79cbea55ebeb761cb411e0fb'
  or md5(knockout) is distinct from '2629153a4cb2adfaa93dd74ec591cd54'
  or md5(outcome) is distinct from '907a72e304915857d05cccdbd67faa9c'
  or md5(source_guard) is distinct from '47d6dcbb5aeece6f9f5fc46ed6357453'
  or md5(crystal) is distinct from 'e0bfc76dc4772c6cda3a3f252e81169d'
  or md5(projections) is distinct from 'c577b251afeb982e5b6555d70e43f273'
 then raise exception 'As RPCs 3x3 mudaram; revise a integração do veneno periódico';end if;

 -- Run the original authenticated turn and contact checks before any tick.
 -- A lethal tick ends that turn in place, like any other training knockout.
 pass_turn:=replace(pass_turn,'public.chaotic_pass_turn(p_lobby_id uuid, p_expected_turn integer)',
  'chaotic_internal.duardin_106_pass_turn(p_lobby_id uuid, p_expected_turn integer, p_poison_choices jsonb)');
 execute replace(pass_turn,' update public.chaotic_match_turns',$new$
 if lobby.mode='3x3' then
  if chaotic_internal.settle_duardin_106_tick(match,p_poison_choices) then
   select * into match from public.chaotic_match_turns where lobby_id=p_lobby_id;
   return match;
  end if;
 elsif p_poison_choices<>'{}'::jsonb then
  raise exception 'Reação ao veneno requer treino 3x3';
 end if;
 update public.chaotic_match_turns$new$);
 execute replace(knockout,' if actor=new.actor_id then',$new$
 if chaotic_internal.duardin_106_tick_knockout(old,new) then return new;end if;
 if actor=new.actor_id then$new$);
 execute replace(outcome,' if new.duardin_reflection then',$new$
 if new.viper_source_turn is not null then
  if not chaotic_internal.duardin_106_tick_outcome(new)
  then raise exception 'Resultado do veneno exige nocaute verificado no turno da vítima';end if;
  return new;
 end if;
 if new.duardin_reflection then$new$);

 -- Keep provenance immutable while either parent FK can remove its own
 -- dependents during administrative cleanup of expired training data.
 execute replace(source_guard,$old$ if tg_op='UPDATE' or tg_op='DELETE'$old$,$new$
 if tg_op='DELETE' and (
  not exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
   where (h.lobby_id,h.actor_id,h.position)=(old.lobby_id,old.actor_id,old.position))
  or not exists(select 1 from public.chaotic_preview_3x3_training_damage_events d
   where (d.lobby_id,d.turn_no)=(old.lobby_id,old.source_turn))
 ) then return old;end if;
 if tg_op='UPDATE' or tg_op='DELETE'$new$);
 execute replace(crystal,$old$  'poison_tick_enabled',false,$old$,$new$
  'poison_tick_enabled',poison.lobby_id is not null and hp.hp_remaining>0 and match_row.status='active',
  'ticks_applied',(select count(*) from chaotic_internal.duardin_106_poison_ticks t
   join chaotic_internal.duardin_106_poison_turns b using(lobby_id,turn_no)
   where t.lobby_id=p_lobby_id and b.victim_id=actor and t.position=p_position
    and t.creature_instance_id=poison.creature_instance_id and t.source_turn=poison.source_turn),$new$);
 execute replace(projections,' order by r.turn_no desc',$new$
 union all
 select t.turn_no,t.source_attacker_id,b.victim_id,t.position,h.creature_name,'106',
  t.hp_before,t.hp_after,true,false,false,false
 from chaotic_internal.duardin_106_poison_ticks t
 join chaotic_internal.duardin_106_poison_turns b using(lobby_id,turn_no)
 join public.chaotic_match_turns m using(lobby_id)
 join public.chaotic_preview_3x3_hp_wallets h
  on h.lobby_id=t.lobby_id and h.actor_id=b.victim_id and h.position=t.position
  and h.creature_instance_id=t.creature_instance_id
 where t.lobby_id=p_lobby_id and t.hp_after=0 and (b.receipt).lobby_id is not null
  and (select auth.uid()) in(m.host_id,m.guest_id)
 order by 1 desc$new$);
end;
$install$;
revoke all on function chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb) from public,anon,authenticated;

create function public.chaotic_pass_turn_with_duardin_106(
 p_lobby_id uuid,p_expected_turn integer,p_choices jsonb
) returns public.chaotic_match_turns language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 previous chaotic_internal.duardin_106_poison_turns;
begin
 if jsonb_typeof(p_choices) is distinct from 'object' or exists(
  select 1 from jsonb_each(p_choices) v
  where v.key not in('4','5','6') or v.value not in('"duardin_proteger"'::jsonb,'"pass"'::jsonb)
 ) then raise exception 'Reação inválida ao veneno';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if m.lobby_id is not null and actor in(m.host_id,m.guest_id) then
  select * into previous from chaotic_internal.duardin_106_poison_turns b
   where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.victim_id=actor;
  if found then
   if previous.choices is distinct from p_choices then raise exception 'Reação ao veneno já liquidada';end if;
   return previous.receipt;
  end if;
 end if;

 m:=chaotic_internal.duardin_106_pass_turn(p_lobby_id,p_expected_turn,p_choices);
 update chaotic_internal.duardin_106_poison_turns b set receipt=m
 where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.victim_id=actor;
 return m;
end;
$fn$;
revoke all on function public.chaotic_pass_turn_with_duardin_106(uuid,integer,jsonb) from public,anon,authenticated;
grant execute on function public.chaotic_pass_turn_with_duardin_106(uuid,integer,jsonb) to authenticated;

create or replace function public.chaotic_pass_turn(p_lobby_id uuid,p_expected_turn integer)
returns public.chaotic_match_turns language sql security definer set search_path=''
as $fn$
 select public.chaotic_pass_turn_with_duardin_106(p_lobby_id,p_expected_turn,'{}'::jsonb)
$fn$;
commit;
