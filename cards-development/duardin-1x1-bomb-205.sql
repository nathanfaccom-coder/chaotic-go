-- STAGING ONLY. Install after the 1x1 periodic Viper pilot.
begin;

-- An early order table named the original one-step PASS check "check1".
-- The equipment migration used "check" for the expanded validation. Remove
-- the redundant old check only when the expanded one already exists.
do $orders$
declare
 legacy text;
begin
 select conname into legacy from pg_constraint
 where conrelid='public.chaotic_preview_burst_order_plans'::regclass
  and md5(pg_get_constraintdef(oid))='6c18501eb48f595d94617a93c106c181';
 if legacy is not null then
  if not exists(select 1 from pg_constraint
   where conrelid='public.chaotic_preview_burst_order_plans'::regclass and convalidated
    and md5(pg_get_constraintdef(oid))='749edc813f5daa8cadfe42a091752d68')
  then raise exception 'Instale a validação de ordem Burst com equipamento antes da Bomba de Fogo';end if;
  execute format('alter table public.chaotic_preview_burst_order_plans drop constraint %I',legacy);
 end if;
end;
$orders$;

create table chaotic_internal.duardin_1x1_bomb_205_events (
 lobby_id uuid not null references public.chaotic_match_turns(lobby_id) on delete cascade,
 turn_no integer not null check(turn_no between 1 and 120),
 cause text not null check(cause in('combat','viper')),
 owner_id uuid not null references auth.users(id),
 owner_creature_instance_id text not null,
 equipment_instance_id text not null,
 target_id uuid not null references auth.users(id),
 target_creature_instance_id text not null,
 target_confirmed boolean not null default false,
 choice text check(choice in('duardin_proteger','pass','unavailable')),
 hp_before integer not null check(hp_before between 1 and 550),
 hp_after integer generated always as (
  case when choice is not null then greatest(0,hp_before-case when choice='duardin_proteger' then 0 else 25 end) end
 ) stored,
 combat_receipt jsonb,
 primary key(lobby_id,turn_no),
 check(owner_id<>target_id),
 check(choice is null or target_confirmed),
 check(cause='combat' or combat_receipt is null)
);
alter table chaotic_internal.duardin_1x1_bomb_205_events enable row level security;
revoke all on chaotic_internal.duardin_1x1_bomb_205_events from public,anon,authenticated;

-- Establish the source from a lethal server receipt and from the original
-- loadout. A Burst reveal applied to the training HP ledger also counts.
create function chaotic_internal.open_duardin_1x1_bomb_205(m public.chaotic_match_turns,p_cause text)
returns boolean language plpgsql set search_path=''
as $fn$
begin
 insert into chaotic_internal.duardin_1x1_bomb_205_events(
  lobby_id,turn_no,cause,owner_id,owner_creature_instance_id,equipment_instance_id,
  target_id,target_creature_instance_id,hp_before
 )
 select m.lobby_id,m.turn_no,p_cause,dead.actor_id,dead.creature_instance_id,loadout.equipment_instance_id,
  live.actor_id,live.creature_instance_id,live.hp_remaining
 from public.chaotic_preview_hp_wallets dead
 join public.chaotic_preview_hp_wallets live on live.lobby_id=dead.lobby_id and live.actor_id<>dead.actor_id
 join public.chaotic_preview_loadouts loadout on loadout.lobby_id=dead.lobby_id and loadout.actor_id=dead.actor_id
  and loadout.card_instance_id=dead.creature_instance_id
 where dead.lobby_id=m.lobby_id and dead.actor_id in(m.host_id,m.guest_id)
  and live.actor_id in(m.host_id,m.guest_id) and dead.hp_remaining=0 and live.hp_remaining>0
  and loadout.equipment_name='Bomba de Fogo' and loadout.equipment_instance_id is not null
  and (
   exists(select 1 from public.chaotic_preview_equipment_reveals e where e.lobby_id=m.lobby_id
    and e.actor_id=dead.actor_id and e.equipment_instance_id=loadout.equipment_instance_id
    and e.equipment_name=loadout.equipment_name and e.revealed_turn<=m.turn_no)
   or exists(select 1 from public.chaotic_preview_burst_equipment_effects e where e.lobby_id=m.lobby_id
    and e.defender_id=dead.actor_id and e.creature_instance_id=dead.creature_instance_id
    and e.equipment_instance_id=loadout.equipment_instance_id and e.equipment_name=loadout.equipment_name
    and e.turn_no<=m.turn_no and e.effect_code='fire_bomb_hp'
    and e.applied_to_training_ledger and not e.applied_to_official_match)
  )
  and (
   (p_cause='combat' and exists(
    select 1 from public.chaotic_preview_hp_events e where e.lobby_id=m.lobby_id and e.turn_no=m.turn_no
     and e.attacker_id=m.current_player
     and ((e.victim_id=dead.actor_id and e.victim_creature_instance_id=dead.creature_instance_id and e.hp_after=0)
       or (e.attacker_id=dead.actor_id and exists(select 1 from chaotic_internal.duardin_1x1_reflections r
        where r.lobby_id=e.lobby_id and r.turn_no=e.turn_no and r.hp_after=0
         and r.target_instance_id=dead.creature_instance_id)))
   )) or (p_cause='viper' and exists(
    select 1 from chaotic_internal.duardin_1x1_viper_ticks t where t.lobby_id=m.lobby_id and t.turn_no=m.turn_no
     and t.victim_id=dead.actor_id and t.victim_creature_instance_id=dead.creature_instance_id and t.hp_after=0
   ))
  );
 return found;
end;
$fn$;
revoke all on function chaotic_internal.open_duardin_1x1_bomb_205(public.chaotic_match_turns,text)
 from public,anon,authenticated;

create function chaotic_internal.describe_duardin_1x1_bomb_205(b chaotic_internal.duardin_1x1_bomb_205_events)
returns jsonb language sql stable set search_path=''
as $fn$
 select jsonb_build_object(
  'status',case when b.choice is not null then 'settled'
                when b.target_confirmed then 'awaiting_choice' else 'awaiting_target' end,
  'turn_no',b.turn_no,'source',b.cause,'owner_id',b.owner_id,'target_id',b.target_id,'damage',25,
  'hp_before',b.hp_before,'hp_after',b.hp_after,
  'damage_prevented',case when b.choice='duardin_proteger' then 25 else 0 end,
  'winner_id',case when b.hp_after>0 then b.target_id end,
  'draw',b.hp_after is not distinct from 0,'training_only',true
 )
$fn$;
revoke all on function chaotic_internal.describe_duardin_1x1_bomb_205(chaotic_internal.duardin_1x1_bomb_205_events)
 from public,anon,authenticated;

create function public.chaotic_get_preview_1x1_bomb_205(p_lobby_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare
 m public.chaotic_match_turns;
 b chaotic_internal.duardin_1x1_bomb_205_events;
 actor uuid:=auth.uid();
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='1x1'
    and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Efeito da Bomba de Fogo restrito aos participantes do treino';end if;
 select * into b from chaotic_internal.duardin_1x1_bomb_205_events
 where lobby_id=p_lobby_id and turn_no=m.turn_no;
 if not found or (m.status='finished' and b.choice is null) then return null;end if;
 return chaotic_internal.describe_duardin_1x1_bomb_205(b);
end;
$fn$;
revoke all on function public.chaotic_get_preview_1x1_bomb_205(uuid) from public,anon,authenticated;
grant execute on function public.chaotic_get_preview_1x1_bomb_205(uuid) to authenticated;

create function public.chaotic_respond_preview_1x1_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_choice text,p_target_id uuid default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 b chaotic_internal.duardin_1x1_bomb_205_events;
 target public.chaotic_preview_hp_wallets;
 wallet public.chaotic_preview_mugic_token_wallets;
 response text;
 winner uuid;
 final_result jsonb;
begin
 if p_choice is null or p_choice not in('target','duardin_proteger','pass')
  or (p_choice='target') is distinct from (p_target_id is not null)
 then raise exception 'Escolha inválida para a Bomba de Fogo';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 select * into l from public.chaotic_lobbies where id=m.lobby_id and mode='1x1'
  and host_id=m.host_id and guest_id=m.guest_id;
 if actor is null or l.id is null or actor not in(m.host_id,m.guest_id)
 then raise exception 'Efeito da Bomba de Fogo restrito aos participantes do treino';end if;
 select * into b from chaotic_internal.duardin_1x1_bomb_205_events
 where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
 if b.lobby_id is null then raise exception 'Nenhum efeito de Bomba de Fogo neste turno';end if;

 if p_choice='target' then
  if actor is distinct from b.owner_id or p_target_id is distinct from b.target_id
  then raise exception 'Somente o dono da Bomba de Fogo pode selecionar o alvo vivo';end if;
  if b.target_confirmed then
   return chaotic_internal.describe_duardin_1x1_bomb_205(b);
  end if;
 else
  if actor is distinct from b.target_id or not b.target_confirmed
  then raise exception 'Somente o alvo pode reagir após a confirmação da Bomba de Fogo';end if;
  if b.choice is not null then
   if b.choice is distinct from p_choice then raise exception 'Dano da Bomba de Fogo já liquidado';end if;
   return chaotic_internal.describe_duardin_1x1_bomb_205(b);
  end if;
 end if;
 if m.status<>'active' or m.turn_no is distinct from p_expected_turn
  or l.status<>'ready' or l.expires_at<=now()
 then raise exception 'A janela da Bomba de Fogo foi encerrada';end if;
 select * into target from public.chaotic_preview_hp_wallets
 where lobby_id=p_lobby_id and actor_id=b.target_id for update;
 if target.creature_instance_id is distinct from b.target_creature_instance_id
  or target.hp_remaining is distinct from b.hp_before
  or not exists(select 1 from public.chaotic_preview_hp_wallets h
   where h.lobby_id=b.lobby_id and h.actor_id=b.owner_id
    and h.creature_instance_id=b.owner_creature_instance_id and h.hp_remaining=0)
 then raise exception 'Alvo ou nocaute da Bomba de Fogo mudou';end if;

 wallet:=chaotic_internal.duardin_1x1_wallet(target);
 if p_choice='target' then
  update chaotic_internal.duardin_1x1_bomb_205_events set target_confirmed=true
  where lobby_id=p_lobby_id and turn_no=p_expected_turn returning * into b;
  if wallet.remaining_tokens>0 then return chaotic_internal.describe_duardin_1x1_bomb_205(b);end if;
  response:='unavailable';
 else
  response:=p_choice;
 end if;
 if response='duardin_proteger' then
  if coalesce(wallet.remaining_tokens,0)<1 then raise exception 'Duardin sem fichas contra a Bomba de Fogo';end if;
  update public.chaotic_preview_mugic_token_wallets set remaining_tokens=remaining_tokens-1,updated_at=now()
  where lobby_id=p_lobby_id and actor_id=b.target_id;
 end if;
 update chaotic_internal.duardin_1x1_bomb_205_events set choice=response
 where lobby_id=p_lobby_id and turn_no=p_expected_turn returning * into b;
 if response<>'duardin_proteger' then
  update public.chaotic_preview_hp_wallets set hp_remaining=b.hp_after,projected_hits=projected_hits+1
  where lobby_id=p_lobby_id and actor_id=b.target_id;
 end if;
 winner:=case when b.hp_after>0 then b.target_id end;
 update public.chaotic_match_turns set status='finished',updated_at=now()
 where lobby_id=p_lobby_id returning * into m;

 if b.cause='combat' then
  -- Keep the original combat figures in its HP ledger, while the
  -- reconnection receipt exposes the final match outcome.
  final_result:=b.combat_receipt||jsonb_build_object(
   'status','settled','training_winner_id',winner,
   'training_outcome',case when winner is null then 'draw'
     when winner=m.current_player then 'attacker_won' else 'defender_won' end,
   'attacker_knocked_out',winner is distinct from m.current_player,
   'defender_knocked_out',winner is null or winner=m.current_player
  );
  update chaotic_internal.duardin_1x1_bomb_205_events set combat_receipt=final_result
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  update public.chaotic_preview_duardin_1x1_reactions set receipt=final_result
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  if found then
   insert into chaotic_internal.duardin_1x1_outcomes(
    lobby_id,turn_no,attacker_knocked_out,defender_knocked_out,winner_id
   ) values(p_lobby_id,p_expected_turn,winner is distinct from m.current_player,
    winner is null or winner=m.current_player,winner);
  end if;
 else
  update chaotic_internal.duardin_1x1_viper_ticks set receipt=m
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 end if;
 return chaotic_internal.describe_duardin_1x1_bomb_205(b);
end;
$fn$;
revoke all on function public.chaotic_respond_preview_1x1_bomb_205(uuid,integer,text,uuid)
 from public,anon,authenticated;
grant execute on function public.chaotic_respond_preview_1x1_bomb_205(uuid,integer,text,uuid) to authenticated;

do $install$
declare
 combat text:=pg_get_functiondef('chaotic_internal.settle_duardin_1x1(uuid,integer,text,boolean)'::regprocedure);
 viper text:=pg_get_functiondef('chaotic_internal.settle_duardin_1x1_viper_tick(public.chaotic_match_turns,jsonb)'::regprocedure);
 pass_turn text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 viper_result text:=pg_get_functiondef('public.chaotic_get_preview_1x1_viper_result(uuid)'::regprocedure);
begin
 if md5(combat) is distinct from 'beed9738cc9ad33ee63cbdd4bbb9884a'
  or md5(viper) is distinct from '1f54b098016d259e2e5adf35b3eeefc0'
  or md5(pass_turn) is distinct from '1eadcb9f1687d6e72321c5502eb843ce'
  or md5(viper_result) is distinct from 'e09b85d1f4240a21de3e146171666563'
 then raise exception 'As RPCs de nocaute 1x1 mudaram; revise a integração da Bomba de Fogo';end if;

 combat:=replace(combat,' reply jsonb;',' reply jsonb; bomb_pending boolean:=false;');
 combat:=replace(combat,' elsif p_choice is not null then',$new$
 elsif p_choice is null and caller=m.current_player then
  select b.combat_receipt into reply from chaotic_internal.duardin_1x1_bomb_205_events b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.cause='combat';
  if found then return reply;end if;
 elsif p_choice is not null then$new$);
 combat:=replace(combat,$old$
 if reaction.lobby_id is not null then
  if remaining=0 or attacker_after=0 then$old$,$new$
 if remaining=0 or attacker_after=0 then
  bomb_pending:=chaotic_internal.open_duardin_1x1_bomb_205(m,'combat');
 end if;
 if reaction.lobby_id is not null then
  if (remaining=0 or attacker_after=0) and not bomb_pending then$new$);
 execute replace(combat,$old$
 return reply;
end;$old$,$new$
 if bomb_pending then
  reply:=reply||jsonb_build_object('status','awaiting_bomb_target','training_outcome',null,'training_winner_id',null);
  update chaotic_internal.duardin_1x1_bomb_205_events set combat_receipt=reply
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  update public.chaotic_preview_duardin_1x1_reactions set receipt=reply
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 end if;
 return reply;
end;$new$);
 execute replace(viper,' if next_hp=0 then',$new$
 if next_hp=0 then
  if chaotic_internal.open_duardin_1x1_bomb_205(m,'viper') then return true;end if;$new$);
 execute replace(pass_turn,$old$ if lobby.mode='1x1' and exists($old$,$new$
 if lobby.mode='1x1' and exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.choice is null)
 then raise exception 'Conclua o efeito da Bomba de Fogo antes de passar o turno';end if;
 if lobby.mode='1x1' and exists($new$);
 execute replace(viper_result,$old$ if m.status<>'finished' then return null;end if;$old$,$new$
 if m.status<>'finished' or exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events b
  where b.lobby_id=m.lobby_id and b.turn_no=m.turn_no)
 then return null;end if;$new$);
end;
$install$;
commit;
