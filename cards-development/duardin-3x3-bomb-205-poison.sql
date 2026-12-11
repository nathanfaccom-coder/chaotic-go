-- Staging only. Install after the DROME Bomb recovery pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column poison_source_turn integer,
 add column poison_tick_position smallint,
 add constraint chaotic_bomb_205_poison_evidence check(
  (poison_source_turn is null or poison_source_turn between 1 and turn_no-1)
  and (poison_tick_position is null or (poison_source_turn is not null and poison_tick_position=creature_slot))
 ),
 add column evidence_damage_turn integer generated always as (coalesce(poison_source_turn,turn_no)) stored,
 drop constraint duardin_3x3_bomb_205_pending_lobby_id_turn_no_fkey,
 add constraint chaotic_bomb_205_damage_origin_fk foreign key(lobby_id,evidence_damage_turn)
  references public.chaotic_preview_3x3_training_damage_events(lobby_id,turn_no) on delete cascade,
 add constraint chaotic_bomb_205_poison_tick_fk foreign key(lobby_id,turn_no,poison_tick_position)
  references chaotic_internal.duardin_106_poison_ticks(lobby_id,turn_no,position) on delete cascade,
 drop constraint chaotic_bomb_205_root_knockout_fk,
 drop column root_owner_id,
 drop column root_creature_slot;
alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column root_owner_id uuid generated always as (case when blast_no=1 and poison_source_turn is null then owner_id end) stored,
 add column root_creature_slot smallint generated always as (case when blast_no=1 and poison_source_turn is null then creature_slot end) stored,
 add constraint chaotic_bomb_205_root_knockout_fk foreign key(lobby_id,root_owner_id,root_creature_slot)
  references public.chaotic_preview_3x3_training_knockouts(lobby_id,defender_id,defender_slot) on delete cascade;

alter table public.chaotic_preview_3x3_training_outcomes
 add column bomb_205_source_turn integer,
 add constraint chaotic_bomb_205_poison_result_source check(
  bomb_205_source_turn is null or (bomb_205_blast_no is not null and bomb_205_source_turn between 1 and decided_turn-1)
 ),
 drop constraint chaotic_3x3_result_contact_v0184_fk,
 drop column evidence_contact_turn,
 add column evidence_contact_turn integer generated always as
  (coalesce(viper_source_turn,bomb_205_source_turn,decided_turn)) stored,
 add constraint chaotic_3x3_result_contact_v0184_fk foreign key(lobby_id,evidence_contact_turn)
  references public.chaotic_preview_3x3_contact_intents(lobby_id,turn_no) on delete cascade;

create function chaotic_internal.open_next_duardin_3x3_poison_bomb_205(m public.chaotic_match_turns)
returns boolean language plpgsql set search_path=''
as $fn$
begin
 -- All 5-HP ticks in this batch have already been processed. Take the
 -- first unused lethal holder with a matching paid origin and reveal.
 if not exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0)
 then return false;end if;
 insert into chaotic_internal.duardin_3x3_bomb_205_pending(
  lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn,poison_source_turn,poison_tick_position
 )
 select t.lobby_id,t.turn_no,coalesce((
  select max(b.blast_no) from chaotic_internal.duardin_3x3_bomb_205_pending b
  where (b.lobby_id,b.turn_no)=(t.lobby_id,t.turn_no)
 ),0)+1,p.victim_id,t.position,t.creature_instance_id,h.bomb_205_revealed_turn,t.source_turn,t.position
 from chaotic_internal.duardin_106_poison_ticks t
 join chaotic_internal.duardin_106_poison_turns p using(lobby_id,turn_no)
 join public.chaotic_preview_3x3_hp_wallets h on
  (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)=(t.lobby_id,p.victim_id,t.position,t.creature_instance_id)
 join public.chaotic_preview_3x3_poison_statuses s on
  (s.lobby_id,s.actor_id,s.position,s.creature_instance_id)=(t.lobby_id,p.victim_id,t.position,t.creature_instance_id)
 join public.chaotic_preview_3x3_training_damage_events e on (e.lobby_id,e.turn_no)=(t.lobby_id,t.source_turn)
 join public.chaotic_preview_3x3_attack_spends a on (a.lobby_id,a.turn_no)=(e.lobby_id,e.turn_no)
 where (t.lobby_id,t.turn_no,p.victim_id)=(m.lobby_id,m.turn_no,m.current_player)
  and t.hp_after=0 and not t.protected and h.hp_remaining=0 and h.damage_events=t.damage_events_before+1
  and h.bomb_205_revealed_turn is not null and h.bomb_205_revealed_turn<t.turn_no
  and s.source_turn=t.source_turn and s.source_attacker_id=t.source_attacker_id
  and e.catalog_attack_id='106' and e.attacker_id=t.source_attacker_id and e.defender_id=p.victim_id
  and e.defender_slot=t.position and e.hp_after>0 and e.damage_dealt>0
  and e.training_only and not e.official_hp_changed and not e.official_match_modified
  and a.catalog_attack_id='106' and a.actor_id=e.attacker_id and a.attack_instance_id=e.attack_instance_id
  and a.training_points_paid and a.training_card_spent and a.training_damage_applied and not a.official_match_modified
  and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
   where (b.lobby_id,b.owner_id,b.creature_instance_id)=(t.lobby_id,p.victim_id,t.creature_instance_id))
 order by t.position limit 1;
 return found;
end;
$fn$;
revoke all on function chaotic_internal.open_next_duardin_3x3_poison_bomb_205(public.chaotic_match_turns)
 from public,anon,authenticated;

do $install$
declare
 tick text:=pg_get_functiondef('chaotic_internal.settle_duardin_106_tick(public.chaotic_match_turns,jsonb)'::regprocedure);
 pass_turn text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 resolve text:=pg_get_functiondef('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'::regprocedure);
 read_bomb text:=pg_get_functiondef('public.chaotic_get_preview_3x3_bomb_205(uuid)'::regprocedure);
 outcome text:=pg_get_functiondef('chaotic_internal.duardin_3x3_bomb_205_outcome(public.chaotic_preview_3x3_training_outcomes)'::regprocedure);
 describe text:=pg_get_functiondef('chaotic_internal.describe_duardin_3x3_bomb_205(chaotic_internal.duardin_3x3_bomb_205_pending,uuid)'::regprocedure);
begin
 if md5(tick) is distinct from '074ef494d55c091395c31d51a98abe1f'
  or md5(pass_turn) is distinct from 'e56ce3fa5055251b4445f1a8e9f90978'
  or md5(resolve) is distinct from 'cefea7a505818416a9575973497f7810'
  or md5(read_bomb) is distinct from '015070e4e770f8c2492cec37650216c6'
  or md5(outcome) is distinct from 'ea2f31d3d4cb89b0e39b8e9bb72ed943'
 then raise exception 'As funções de veneno, passagem ou Bomba mudaram; revise a integração 3x3';end if;

 execute replace(tick,' if chaotic_internal.duardin_3x3_defeated_teams(m.lobby_id)=array[victim] then',$new$
 if chaotic_internal.open_next_duardin_3x3_poison_bomb_205(m) then return true;end if;
 if chaotic_internal.duardin_3x3_defeated_teams(m.lobby_id)=array[victim] then$new$);

 -- The resumed pass still runs the original contact, room and priority
 -- validations. Its verified receipt is the only reason to skip the ticks.
 pass_turn:=replace(pass_turn,
  'chaotic_internal.duardin_106_pass_turn(p_lobby_id uuid, p_expected_turn integer, p_poison_choices jsonb)',
  'chaotic_internal.duardin_106_pass_turn(p_lobby_id uuid, p_expected_turn integer, p_poison_choices jsonb, p_resume_bomb boolean)');
 execute replace(pass_turn,$old$
  if chaotic_internal.settle_duardin_106_tick(match,p_poison_choices) then
   select * into match from public.chaotic_match_turns where lobby_id=p_lobby_id;
   return match;
  end if;$old$,$new$
  if not p_resume_bomb then
   if chaotic_internal.settle_duardin_106_tick(match,p_poison_choices) then
    select * into match from public.chaotic_match_turns where lobby_id=p_lobby_id;
    return match;
   end if;
  end if;$new$);

 resolve:=replace(resolve,$old$
   lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn
  ) values(b.lobby_id,b.turn_no,b.blast_no+1,b.target_id,b.target_slot,b.target_instance_id,target.bomb_205_revealed_turn);
 else$old$,$new$
   lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn,poison_source_turn
  ) values(b.lobby_id,b.turn_no,b.blast_no+1,b.target_id,b.target_slot,b.target_instance_id,
    target.bomb_205_revealed_turn,b.poison_source_turn);
 elsif b.poison_source_turn is not null and chaotic_internal.open_next_duardin_3x3_poison_bomb_205(m) then
  return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 else$new$);
 resolve:=replace(resolve,'(lobby_id,decided_turn,winner_id,defeated_id,bomb_205_blast_no)',
  '(lobby_id,decided_turn,winner_id,defeated_id,bomb_205_blast_no,bomb_205_source_turn)');
 execute replace(resolve,$old$
    defeated,b.blast_no);
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id;$old$,$new$
    defeated,b.blast_no,b.poison_source_turn);
   update public.chaotic_match_turns set status='finished',updated_at=now() where lobby_id=p_lobby_id returning * into m;
   if b.poison_source_turn is not null then
    update chaotic_internal.duardin_106_poison_turns set receipt=m
    where lobby_id=b.lobby_id and turn_no=b.turn_no;
   end if;$new$);

 execute replace(outcome,'and b.blast_no=o.bomb_205_blast_no',$new$
   and b.poison_source_turn is not distinct from o.bomb_205_source_turn
   and b.blast_no=o.bomb_205_blast_no$new$);
 execute replace(describe,'and n.parent_blast_no=b.blast_no',$new$
  and n.parent_blast_no=b.blast_no
  and (n.poison_source_turn is null)=(b.poison_source_turn is null)$new$);

 execute replace(read_bomb,' receipt:=chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);',$new$
 receipt:=chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 if m.status='active' and b.resolution_choice is not null and b.poison_source_turn is not null
  and actor=m.current_player and exists(select 1 from chaotic_internal.duardin_106_poison_turns p
   where (p.lobby_id,p.turn_no,p.victim_id)=(b.lobby_id,b.turn_no,actor)
    and (p.receipt).status='active' and (p.receipt).turn_no=b.turn_no)
 then return receipt||jsonb_build_object('resume_pass',true);end if;$new$);
end;
$install$;
revoke all on function chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb,boolean) from public,anon,authenticated;

create or replace function chaotic_internal.duardin_106_pass_turn(
 p_lobby_id uuid,p_expected_turn integer,p_poison_choices jsonb
) returns public.chaotic_match_turns language sql set search_path=''
as $fn$
 select chaotic_internal.duardin_106_pass_turn(p_lobby_id,p_expected_turn,p_poison_choices,false)
$fn$;

create function public.chaotic_continue_preview_3x3_bomb_205_turn(p_lobby_id uuid,p_expected_turn integer)
returns public.chaotic_match_turns language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 batch chaotic_internal.duardin_106_poison_turns;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
   and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Passagem suspensa restrita aos participantes do treino 3x3';end if;
 select * into batch from chaotic_internal.duardin_106_poison_turns
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and victim_id=actor;
 if (batch.receipt).lobby_id is null or not exists(
  select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.poison_tick_position is not null
 ) then raise exception 'Nenhuma passagem suspensa pela Bomba de Fogo';end if;
 if (batch.receipt).turn_no>p_expected_turn or (batch.receipt).status='finished' then return batch.receipt;end if;
 if m.status<>'active' or m.turn_no is distinct from p_expected_turn or m.current_player is distinct from actor
 then raise exception 'Apenas o jogador do turno pendente pode concluir a passagem';end if;

 m:=chaotic_internal.duardin_106_pass_turn(p_lobby_id,p_expected_turn,'{}'::jsonb,true);
 update chaotic_internal.duardin_106_poison_turns set receipt=m where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return m;
end;
$fn$;
revoke all on function public.chaotic_continue_preview_3x3_bomb_205_turn(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_continue_preview_3x3_bomb_205_turn(uuid,integer) to authenticated;
commit;
