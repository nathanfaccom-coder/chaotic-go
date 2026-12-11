-- Staging only. Install after the 3x3 Viper/Bomb activation pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column blast_no smallint not null default 1 check(blast_no between 1 and 6),
 add column resolution_choice text check(resolution_choice in('pass','duardin_proteger')),
 add column resolved_by uuid,
 add column protector_slot smallint check(protector_slot between 4 and 6),
 add column hp_before integer check(hp_before between 1 and 500),
 add column damage_events_before integer check(damage_events_before between 0 and 119),
 add column hp_after integer generated always as (
  case when resolution_choice is not null
   then greatest(0,hp_before-case when resolution_choice='duardin_proteger' then 0 else 25 end) end
 ) stored,
 drop constraint duardin_3x3_bomb_205_pending_pkey,
 add primary key(lobby_id,turn_no,blast_no),
 drop constraint duardin_3x3_bomb_205_pending_lobby_id_owner_id_creature_sl_fkey,
 add constraint chaotic_bomb_205_resolution_integrity check(
  (resolution_choice is null and resolved_by is null and hp_before is null and damage_events_before is null and protector_slot is null)
  or (resolution_choice is not null and resolved_by is not null and target_id is not null
   and hp_before is not null and damage_events_before is not null
   and (resolution_choice='duardin_proteger')=(protector_slot is not null))
 ),
 add unique(lobby_id,owner_id,creature_instance_id);

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column root_owner_id uuid generated always as (case when blast_no=1 then owner_id end) stored,
 add column root_creature_slot smallint generated always as (case when blast_no=1 then creature_slot end) stored,
 add column parent_blast_no smallint generated always as (case when blast_no>1 then blast_no-1 end) stored,
 add constraint chaotic_bomb_205_root_knockout_fk foreign key(lobby_id,root_owner_id,root_creature_slot)
  references public.chaotic_preview_3x3_training_knockouts(lobby_id,defender_id,defender_slot) on delete cascade,
 add constraint chaotic_bomb_205_parent_blast_fk foreign key(lobby_id,turn_no,parent_blast_no)
  references chaotic_internal.duardin_3x3_bomb_205_pending(lobby_id,turn_no,blast_no) on delete cascade;
create unique index duardin_3x3_bomb_205_single_open_blast
 on chaotic_internal.duardin_3x3_bomb_205_pending(lobby_id,turn_no) where resolution_choice is null;

alter table public.chaotic_preview_3x3_training_outcomes
 add column bomb_205_blast_no smallint,
 add constraint chaotic_bomb_205_result_fk foreign key(lobby_id,decided_turn,bomb_205_blast_no)
  references chaotic_internal.duardin_3x3_bomb_205_pending(lobby_id,turn_no,blast_no) on delete cascade,
 add constraint chaotic_bomb_205_only_result_source check(
  bomb_205_blast_no is null or (not duardin_reflection and viper_source_turn is null)
 ),
 drop constraint chaotic_training_outcome_participants_present,
 add constraint chaotic_training_outcome_participants_present check(
  (winner_id is not null and defeated_id is not null)
  or ((duardin_reflection or bomb_205_blast_no is not null) and winner_id is null and defeated_id is null)
 );

create function chaotic_internal.describe_duardin_3x3_bomb_205(
 b chaotic_internal.duardin_3x3_bomb_205_pending,p_actor uuid
) returns jsonb language sql stable set search_path=''
as $fn$
 select jsonb_build_object(
  'status',case when b.resolution_choice is not null then 'settled'
                when b.target_id is not null then 'target_selected' else 'awaiting_target' end,
  'turn_no',b.turn_no,'blast_no',b.blast_no,'owner_id',b.owner_id,'owner_slot',b.creature_slot,
  'damage',25,'training_only',true,'target_id',b.target_id,'target_slot',b.target_slot,
  'hp_before',b.hp_before,'hp_after',b.hp_after,
  'damage_prevented',case when b.resolution_choice='duardin_proteger' then 25 else 0 end,
  'next_blast_no',n.blast_no,'winner_id',o.winner_id,'draw',o.lobby_id is not null and o.winner_id is null,
  'candidates',case when p_actor=b.owner_id and b.target_id is null then (
   select coalesce(jsonb_agg(jsonb_build_object('actor_id',h.actor_id,'slot',h.position)
    order by h.actor_id,h.position),'[]'::jsonb)
   from public.chaotic_preview_3x3_hp_wallets h
   join public.chaotic_match_turns m on m.lobby_id=h.lobby_id and h.actor_id in(m.host_id,m.guest_id)
   where h.lobby_id=b.lobby_id and h.hp_remaining>0
  ) end
 )
 from (select 1) anchor
 left join chaotic_internal.duardin_3x3_bomb_205_pending n
  on n.lobby_id=b.lobby_id and n.turn_no=b.turn_no and n.parent_blast_no=b.blast_no
 left join public.chaotic_preview_3x3_training_outcomes o
  on o.lobby_id=b.lobby_id and o.decided_turn=b.turn_no and o.bomb_205_blast_no=b.blast_no
$fn$;
revoke all on function chaotic_internal.describe_duardin_3x3_bomb_205(chaotic_internal.duardin_3x3_bomb_205_pending,uuid)
 from public,anon,authenticated;

create or replace function public.chaotic_get_preview_3x3_bomb_205(p_lobby_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 b chaotic_internal.duardin_3x3_bomb_205_pending;
 target public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 receipt jsonb;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
    and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Bomba de Fogo restrita aos participantes do treino 3x3';end if;
 select * into b from chaotic_internal.duardin_3x3_bomb_205_pending
 where lobby_id=p_lobby_id and turn_no=m.turn_no order by blast_no desc limit 1;
 if not found or (m.status<>'active' and b.resolution_choice is null) then return null;end if;
 receipt:=chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 if b.resolution_choice is null and b.target_id is not null then
  select * into target from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=b.target_id and position=b.target_slot
   and creature_instance_id=b.target_instance_id and hp_remaining>0;
  if not found then return receipt;end if;
  protector:=chaotic_internal.duardin_3x3_protector(target,b.turn_no);
  receipt:=receipt||jsonb_build_object('can_protect',actor=b.target_id and protector.lobby_id is not null,
   'can_pass',actor=b.target_id or (actor=b.owner_id and protector.lobby_id is null));
 end if;
 return receipt;
end;
$fn$;

create function public.chaotic_target_preview_3x3_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_target_id uuid,p_target_slot integer,p_blast_no integer
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 b chaotic_internal.duardin_3x3_bomb_205_pending;
 target public.chaotic_preview_3x3_hp_wallets;
begin
 if actor is null or p_target_id is null or p_target_slot is null or p_target_slot not between 4 and 6
 then raise exception 'Alvo da Bomba de Fogo 3x3 inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 select * into l from public.chaotic_lobbies where id=m.lobby_id and mode='3x3'
  and host_id=m.host_id and guest_id=m.guest_id;
 if l.id is null or actor not in(m.host_id,m.guest_id) or p_target_id not in(m.host_id,m.guest_id)
 then raise exception 'A escolha exige o turno ativo do treino 3x3';end if;
 select * into b from chaotic_internal.duardin_3x3_bomb_205_pending
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and blast_no=p_blast_no;
 if b.owner_id is distinct from actor then raise exception 'Somente o dono da Bomba de Fogo escolhe o alvo';end if;
 if b.target_id is not null then
  if b.target_id is distinct from p_target_id or b.target_slot is distinct from p_target_slot
  then raise exception 'O alvo da Bomba de Fogo já foi escolhido';end if;
  return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 end if;
 if m.status<>'active' or m.turn_no is distinct from p_expected_turn or l.status<>'ready' or l.expires_at<=now()
 then raise exception 'A escolha exige o turno ativo do treino 3x3';end if;
 select * into target from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=p_lobby_id and actor_id=p_target_id and position=p_target_slot for update;
 if target.lobby_id is null or target.hp_remaining<1
 then raise exception 'A Bomba de Fogo exige um campeão vivo como alvo';end if;
 update chaotic_internal.duardin_3x3_bomb_205_pending
 set target_id=p_target_id,target_slot=p_target_slot,target_instance_id=target.creature_instance_id
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and blast_no=p_blast_no returning * into b;
 return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
end;
$fn$;
revoke all on function public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer,integer) to authenticated;

create or replace function public.chaotic_target_preview_3x3_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_target_id uuid,p_target_slot integer
) returns jsonb language sql security definer set search_path=''
as $fn$
 select public.chaotic_target_preview_3x3_bomb_205(p_lobby_id,p_expected_turn,p_target_id,p_target_slot,1)
$fn$;

create function chaotic_internal.duardin_3x3_bomb_205_knockout(
 old_hp public.chaotic_preview_3x3_hp_wallets,new_hp public.chaotic_preview_3x3_hp_wallets
) returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_match_turns m
  join chaotic_internal.duardin_3x3_bomb_205_pending b using(lobby_id,turn_no)
  join public.chaotic_preview_3x3_hp_wallets source_hp
   on (source_hp.lobby_id,source_hp.actor_id,source_hp.position,source_hp.creature_instance_id)
    =(b.lobby_id,b.owner_id,b.creature_slot,b.creature_instance_id)
  where m.lobby_id=old_hp.lobby_id and m.status='active' and auth.uid() in(m.host_id,m.guest_id)
   and b.resolution_choice='pass' and b.resolved_by=auth.uid()
   and source_hp.hp_remaining=0 and source_hp.bomb_205_revealed_turn=b.revealed_turn
   and (b.target_id,b.target_slot,b.target_instance_id)=(old_hp.actor_id,old_hp.position,old_hp.creature_instance_id)
   and b.hp_before=old_hp.hp_remaining and b.hp_after=new_hp.hp_remaining and b.hp_after=0
   and new_hp.damage_events=old_hp.damage_events+1 and b.damage_events_before=old_hp.damage_events
   and new_hp.creature_instance_id=old_hp.creature_instance_id and new_hp.creature_name=old_hp.creature_name
   and new_hp.hp_max=old_hp.hp_max and new_hp.hp_initial=old_hp.hp_initial
   and new_hp.bomb_205_revealed_turn is not distinct from old_hp.bomb_205_revealed_turn
 )
$fn$;
revoke all on function chaotic_internal.duardin_3x3_bomb_205_knockout(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets) from public,anon,authenticated;

create function chaotic_internal.duardin_3x3_bomb_205_outcome(o public.chaotic_preview_3x3_training_outcomes)
returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_match_turns m
  join chaotic_internal.duardin_3x3_bomb_205_pending b using(lobby_id,turn_no)
  join public.chaotic_preview_3x3_hp_wallets h
   on (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)=(b.lobby_id,b.target_id,b.target_slot,b.target_instance_id)
  cross join lateral (select chaotic_internal.duardin_3x3_defeated_teams(m.lobby_id) as teams) d
  where m.lobby_id=o.lobby_id and m.status='active' and m.turn_no=o.decided_turn
   and b.blast_no=o.bomb_205_blast_no and b.resolved_by=auth.uid() and auth.uid() in(m.host_id,m.guest_id)
   and b.resolution_choice is not null and h.hp_remaining=b.hp_after
   and h.damage_events=b.damage_events_before+(b.resolution_choice='pass')::integer
   and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending p
    where p.lobby_id=b.lobby_id and p.turn_no=b.turn_no and p.blast_no>b.blast_no)
   and cardinality(d.teams)>0
   and o.defeated_id is not distinct from (case when cardinality(d.teams)=1 then d.teams[1] end)
   and o.winner_id is not distinct from (case o.defeated_id when m.host_id then m.guest_id when m.guest_id then m.host_id end)
 )
$fn$;
revoke all on function chaotic_internal.duardin_3x3_bomb_205_outcome(public.chaotic_preview_3x3_training_outcomes)
 from public,anon,authenticated;

create function public.chaotic_respond_preview_3x3_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_blast_no integer,p_choice text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 b chaotic_internal.duardin_3x3_bomb_205_pending;
 target public.chaotic_preview_3x3_hp_wallets;
 protector public.chaotic_preview_3x3_allies;
 defeated_teams uuid[];
 defeated uuid;
begin
 if actor is null or p_choice is null or p_choice not in('pass','duardin_proteger')
 then raise exception 'A Bomba de Fogo aceita apenas proteção ou recusa';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 select * into l from public.chaotic_lobbies where id=m.lobby_id and mode='3x3'
  and host_id=m.host_id and guest_id=m.guest_id;
 if l.id is null or actor not in(m.host_id,m.guest_id)
 then raise exception 'Bomba de Fogo restrita aos participantes do treino 3x3';end if;
 select * into b from chaotic_internal.duardin_3x3_bomb_205_pending
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and blast_no=p_blast_no;
 if b.target_id is null then raise exception 'Escolha primeiro um alvo para esta explosão';end if;
 if b.resolution_choice is not null then
  if b.resolved_by is distinct from actor and b.target_id is distinct from actor
  then raise exception 'Somente o responsável pode recuperar esta resposta da Bomba';end if;
  if b.resolution_choice is distinct from p_choice then raise exception 'Esta explosão já foi liquidada';end if;
  return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 end if;
 if m.status<>'active' or m.turn_no is distinct from p_expected_turn or l.status<>'ready' or l.expires_at<=now()
 then raise exception 'A explosão exige o turno ativo do treino 3x3';end if;
 select * into target from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=p_lobby_id and actor_id=b.target_id and position=b.target_slot for update;
 if target.creature_instance_id is distinct from b.target_instance_id or target.hp_remaining<1
  or not exists(select 1 from public.chaotic_preview_3x3_hp_wallets source_hp
   where (source_hp.lobby_id,source_hp.actor_id,source_hp.position,source_hp.creature_instance_id)
    =(b.lobby_id,b.owner_id,b.creature_slot,b.creature_instance_id)
    and source_hp.hp_remaining=0 and source_hp.bomb_205_revealed_turn=b.revealed_turn)
 then raise exception 'Portador ou alvo da Bomba mudou antes da explosão';end if;
 protector:=chaotic_internal.duardin_3x3_protector(target,b.turn_no);
 if actor<>b.target_id and (actor<>b.owner_id or p_choice<>'pass' or protector.lobby_id is not null)
 then raise exception 'Somente o controlador do alvo pode responder à proteção';end if;
 if p_choice='duardin_proteger' then
  if protector.lobby_id is null then raise exception 'Proteção do Duardin indisponível contra a Bomba';end if;
  update public.chaotic_preview_3x3_allies set remaining_tokens=remaining_tokens-1,updated_at=now()
  where lobby_id=p_lobby_id and actor_id=b.target_id and position=protector.position;
 end if;

 update chaotic_internal.duardin_3x3_bomb_205_pending
 set resolution_choice=p_choice,resolved_by=actor,hp_before=target.hp_remaining,
  damage_events_before=target.damage_events,protector_slot=case when p_choice='duardin_proteger' then protector.position end
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and blast_no=p_blast_no returning * into b;
 if b.resolution_choice='pass' then
  update public.chaotic_preview_3x3_hp_wallets set hp_remaining=b.hp_after,damage_events=damage_events+1
  where lobby_id=p_lobby_id and actor_id=b.target_id and position=b.target_slot;
 end if;

 if b.hp_after=0 and target.bomb_205_revealed_turn is not null and exists(
  select 1 from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
 ) then
  insert into chaotic_internal.duardin_3x3_bomb_205_pending(
   lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn
  ) values(b.lobby_id,b.turn_no,b.blast_no+1,b.target_id,b.target_slot,b.target_instance_id,target.bomb_205_revealed_turn);
 else
  defeated_teams:=chaotic_internal.duardin_3x3_defeated_teams(p_lobby_id);
  if cardinality(defeated_teams)>0 then
   if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;
   insert into public.chaotic_preview_3x3_training_outcomes(lobby_id,decided_turn,winner_id,defeated_id,bomb_205_blast_no)
   values(p_lobby_id,p_expected_turn,case defeated when m.host_id then m.guest_id when m.guest_id then m.host_id end,
    defeated,b.blast_no);
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;
  end if;
 end if;
 return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
end;
$fn$;
revoke all on function public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text) to authenticated;

do $install$
declare
 knockout text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 outcome text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
 pass_turn text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 history text:=pg_get_functiondef('public.chaotic_preview_duardin_105_knockouts(uuid)'::regprocedure);
begin
 if md5(knockout) is distinct from 'a57a9bf00835005f771ead0091facd8d'
  or md5(outcome) is distinct from 'e2c4788aa916be819a796e672a18e467'
  or md5(pass_turn) is distinct from 'de43ae09f3d55c5cd8a4d60ee9fac7ba'
  or md5(history) is distinct from '5c0fca8a6f9cd241602e9afb3f5adc5a'
 then raise exception 'O esquema de nocaute ou desfecho mudou; revise a liquidação da Bomba 205';end if;

 execute replace(knockout,' select * into m from public.chaotic_match_turns',$new$
 if chaotic_internal.duardin_3x3_bomb_205_knockout(old,new) then return new;end if;
 select * into m from public.chaotic_match_turns$new$);
 execute replace(outcome,$old$
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=new.lobby_id and b.turn_no=new.decided_turn)$old$,$new$
 if new.bomb_205_blast_no is not null then
  if not chaotic_internal.duardin_3x3_bomb_205_outcome(new)
  then raise exception 'Resultado exige a explosão e os HPs verificados da Bomba de Fogo';end if;
  return new;
 end if;
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=new.lobby_id and b.turn_no=new.decided_turn and b.resolution_choice is null)$new$);
 execute replace(pass_turn,$old$
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn)
 then raise exception 'Conclua o efeito da Bomba de Fogo 3x3$old$,$new$
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.resolution_choice is null)
 then raise exception 'Conclua o efeito da Bomba de Fogo 3x3$new$);
 execute replace(history,' order by 1 desc',$new$
 union all
 select b.turn_no,b.owner_id,b.target_id,b.target_slot,h.creature_name,'205',b.hp_before,b.hp_after,true,false,false,false
 from chaotic_internal.duardin_3x3_bomb_205_pending b
 join public.chaotic_match_turns m using(lobby_id)
 join public.chaotic_preview_3x3_hp_wallets h
  on (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)=(b.lobby_id,b.target_id,b.target_slot,b.target_instance_id)
 where b.lobby_id=p_lobby_id and b.hp_after=0 and (select auth.uid()) in(m.host_id,m.guest_id)
 order by 1 desc$new$);
end;
$install$;
commit;
