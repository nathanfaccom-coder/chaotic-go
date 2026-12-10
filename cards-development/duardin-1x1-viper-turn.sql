-- STAGING ONLY. Install after the Viper origin and borrowed 105 pilots.
begin;

create table chaotic_internal.duardin_1x1_viper_ticks (
 lobby_id uuid not null,
 turn_no integer not null check(turn_no between 1 and 120),
 victim_id uuid not null,
 victim_creature_instance_id text not null,
 choice text check(choice in('duardin_proteger','pass')),
 hp_before integer not null check(hp_before between 1 and 550),
 hp_after integer generated always as (
  greatest(0,hp_before-case when choice='duardin_proteger' then 0 else 5 end)
 ) stored,
 receipt public.chaotic_match_turns,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,victim_id,victim_creature_instance_id) references
  public.chaotic_preview_1x1_viper_statuses(lobby_id,victim_id,victim_creature_instance_id) on delete cascade
);
alter table chaotic_internal.duardin_1x1_viper_ticks enable row level security;
revoke all on chaotic_internal.duardin_1x1_viper_ticks from public,anon,authenticated;

create function chaotic_internal.duardin_1x1_viper_target(m public.chaotic_match_turns)
returns public.chaotic_preview_hp_wallets
language sql set search_path=''
as $fn$
 select victim.*
 from public.chaotic_preview_1x1_viper_statuses source
 join public.chaotic_preview_hp_wallets victim
  on victim.lobby_id=source.lobby_id and victim.actor_id=source.victim_id
  and victim.creature_instance_id=source.victim_creature_instance_id
 join public.chaotic_preview_hp_wallets opponent
  on opponent.lobby_id=source.lobby_id and opponent.actor_id=source.source_attacker_id
 where source.lobby_id=m.lobby_id and source.victim_id=m.current_player and source.source_turn<m.turn_no
  and source.source_attacker_id=case when m.current_player=m.host_id then m.guest_id else m.host_id end
  and victim.hp_remaining>0 and opponent.hp_remaining>0
 for update of victim
$fn$;
revoke all on function chaotic_internal.duardin_1x1_viper_target(public.chaotic_match_turns)
 from public,anon,authenticated;

create function public.chaotic_preview_duardin_1x1_viper_turn(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 victim public.chaotic_preview_hp_wallets;
 wallet public.chaotic_preview_mugic_token_wallets;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if actor is null or m.lobby_id is null or m.status<>'active'
  or m.current_player is distinct from actor or m.turn_no is distinct from p_expected_turn
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='1x1'
   and l.status='ready' and l.expires_at>now() and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Somente o jogador no turno ativo pode consultar o veneno 1x1';end if;

 victim:=chaotic_internal.duardin_1x1_viper_target(m);
 if victim.lobby_id is not null then
  wallet:=chaotic_internal.duardin_1x1_wallet(victim);
 end if;
 return jsonb_build_object('turn_no',p_expected_turn,'damage',5,
  'target_slots',case when victim.lobby_id is not null then '[6]'::jsonb else '[]'::jsonb end,
  'tokens',coalesce(wallet.remaining_tokens,0));
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_1x1_viper_turn(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_preview_duardin_1x1_viper_turn(uuid,integer) to authenticated;

create function chaotic_internal.settle_duardin_1x1_viper_tick(m public.chaotic_match_turns,p_choices jsonb)
returns boolean language plpgsql set search_path=''
as $fn$
declare
 victim public.chaotic_preview_hp_wallets;
 wallet public.chaotic_preview_mugic_token_wallets;
 reaction text:=p_choices->>'6';
 next_hp integer;
begin
 if p_choices-'6'<>'{}'::jsonb then raise exception 'Alvo inválido para o veneno 1x1';end if;
 victim:=chaotic_internal.duardin_1x1_viper_target(m);
 if victim.lobby_id is null then
  if reaction is not null then raise exception 'Nenhum dano de veneno 1x1 neste turno';end if;
  return false;
 end if;

 -- The original guard runs on turn advancement. Check it before a
 -- lethal tick can end the session without advancing the current turn.
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions r
  where r.lobby_id=m.lobby_id and r.turn_no=m.turn_no and r.receipt is null)
 then raise exception 'Aguarde a escolha do Duardin';end if;
 wallet:=chaotic_internal.duardin_1x1_wallet(victim);
 if coalesce(wallet.remaining_tokens,0)>0 then
  if reaction is null then raise exception 'Escolha proteger ou recusar o dano do veneno 1x1';end if;
 elsif reaction is not null then
  raise exception 'Proteção contra veneno 1x1 indisponível';
 end if;

 insert into chaotic_internal.duardin_1x1_viper_ticks(
  lobby_id,turn_no,victim_id,victim_creature_instance_id,choice,hp_before
 ) values(m.lobby_id,m.turn_no,victim.actor_id,victim.creature_instance_id,reaction,victim.hp_remaining)
 returning hp_after into next_hp;
 if reaction='duardin_proteger' then
  update public.chaotic_preview_mugic_token_wallets set remaining_tokens=remaining_tokens-1,updated_at=now()
  where lobby_id=m.lobby_id and actor_id=victim.actor_id;
 else
  update public.chaotic_preview_hp_wallets set hp_remaining=next_hp,projected_hits=projected_hits+1
  where lobby_id=m.lobby_id and actor_id=victim.actor_id;
 end if;
 if next_hp=0 then
  update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=m.lobby_id;
  return true;
 end if;
 return false;
end;
$fn$;
revoke all on function chaotic_internal.settle_duardin_1x1_viper_tick(public.chaotic_match_turns,jsonb)
 from public,anon,authenticated;

-- Only the final result is shared with both players. A private poison
-- status on a living champion remains visible only to its owner.
create function public.chaotic_get_preview_1x1_viper_result(p_lobby_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 result jsonb;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='1x1'
   and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Resultado 1x1 restrito aos participantes';end if;
 if m.status<>'finished' then return null;end if;
 select jsonb_build_object('turn_no',t.turn_no,'winner_id',source.source_attacker_id,
  'defeated_id',t.victim_id,'source_turn',source.source_turn,'training_only',true)
 into result
 from chaotic_internal.duardin_1x1_viper_ticks t
 join public.chaotic_preview_1x1_viper_statuses source using(lobby_id,victim_id,victim_creature_instance_id)
 where t.lobby_id=m.lobby_id and t.turn_no=m.turn_no and t.hp_after=0
  and (t.receipt).status='finished';
 return result;
end;
$fn$;
revoke all on function public.chaotic_get_preview_1x1_viper_result(uuid) from public,anon,authenticated;
grant execute on function public.chaotic_get_preview_1x1_viper_result(uuid) to authenticated;

do $install$
declare
 turn_sql text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 receipt_sql text:=pg_get_functiondef('public.chaotic_pass_turn_with_duardin_106(uuid,integer,jsonb)'::regprocedure);
begin
 if md5(turn_sql) is distinct from '8229765b6aff2c4f00ecff528221637a'
  or md5(receipt_sql) is distinct from 'ad0251fed1c20f41858436970c380c90'
 then raise exception 'As RPCs de turno mudaram; revise a integração do veneno 1x1';end if;
 -- Share the original turn, Burst, and payment checks, redirecting only
 -- the training poison settlement for this mode.
 execute replace(turn_sql,$old$ elsif p_poison_choices<>'{}'::jsonb then$old$,$new$
 elsif lobby.mode='1x1' then
  if chaotic_internal.settle_duardin_1x1_viper_tick(match,p_poison_choices) then
   select * into match from public.chaotic_match_turns where lobby_id=p_lobby_id;
   return match;
  end if;
 elsif p_poison_choices<>'{}'::jsonb then$new$);

 receipt_sql:=replace(receipt_sql,' previous chaotic_internal.duardin_106_poison_turns;',$new$
 previous chaotic_internal.duardin_106_poison_turns;
 previous_1x1 chaotic_internal.duardin_1x1_viper_ticks;$new$);
 receipt_sql:=replace(receipt_sql,'  select * into previous from chaotic_internal.duardin_106_poison_turns b',$new$
  select * into previous_1x1 from chaotic_internal.duardin_1x1_viper_ticks t
   where t.lobby_id=p_lobby_id and t.turn_no=p_expected_turn and t.victim_id=actor;
  if found then
   if p_choices is distinct from (case when previous_1x1.choice is null then '{}'::jsonb
     else jsonb_build_object('6',previous_1x1.choice) end)
   then raise exception 'Reação ao veneno já liquidada';end if;
   return previous_1x1.receipt;
  end if;
  select * into previous from chaotic_internal.duardin_106_poison_turns b$new$);
 execute replace(receipt_sql,' update chaotic_internal.duardin_106_poison_turns b set receipt=m',$new$
 update chaotic_internal.duardin_1x1_viper_ticks t set receipt=m
 where t.lobby_id=p_lobby_id and t.turn_no=p_expected_turn and t.victim_id=actor;
 update chaotic_internal.duardin_106_poison_turns b set receipt=m$new$);
end;
$install$;
commit;
