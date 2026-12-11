-- Staging only. Install after the borrowed Vento Forte and revealed Bomb pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 add column borrowed_custody_id uuid,
 add column native_damage_turn integer generated always as
  (case when borrowed_custody_id is null then turn_no end) stored,
 drop constraint duardin_3x3_bomb_205_reflected_origins_lobby_id_turn_no_fkey,
 add constraint chaotic_bomb_205_reflection_native_damage_fk foreign key(lobby_id,native_damage_turn)
  references public.chaotic_preview_3x3_training_damage_events(lobby_id,turn_no) on delete cascade,
 add constraint chaotic_bomb_205_reflection_borrowed_damage_fk foreign key(lobby_id,turn_no,borrowed_custody_id)
  references public.chaotic_preview_3x3_borrowed_105_base_events(lobby_id,turn_no,custody_id) on delete cascade,
 add constraint chaotic_bomb_205_reflection_borrowed_shape check(borrowed_custody_id is null or catalog_attack_id='105'),
 add unique(lobby_id,turn_no,borrowed_custody_id);

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 drop constraint chaotic_bomb_205_borrowed_origin_shape,
 drop constraint chaotic_bomb_205_borrowed_knockout_fk,
 drop column borrowed_root_turn,
 add constraint chaotic_bomb_205_borrowed_origin_shape check(borrowed_custody_id is null or poison_source_turn is null),
 add column borrowed_root_turn integer generated always as
  (case when blast_no=1 and borrowed_custody_id is not null and not reflection_origin then turn_no end) stored,
 add column borrowed_reflection_custody_id uuid generated always as
  (case when reflection_origin then borrowed_custody_id end) stored,
 add constraint chaotic_bomb_205_borrowed_knockout_fk foreign key(lobby_id,borrowed_root_turn)
  references public.chaotic_preview_3x3_borrowed_105_knockouts(lobby_id,turn_no) on delete cascade,
 add constraint chaotic_bomb_205_borrowed_reflection_fk foreign key(lobby_id,turn_no,borrowed_reflection_custody_id)
  references chaotic_internal.duardin_3x3_bomb_205_reflected_origins(lobby_id,turn_no,borrowed_custody_id) on delete cascade;

create function chaotic_internal.record_duardin_3x3_borrowed_reflected_bomb(
 m public.chaotic_match_turns,att public.chaotic_preview_3x3_hp_wallets,loan_id uuid
) returns void language plpgsql set search_path=''
as $fn$
declare
 reaction chaotic_internal.duardin_borrowed_105_reactions;
begin
 if att.bomb_205_revealed_turn is null or att.hp_remaining>10 or not exists(
  select 1 from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
 ) then return;end if;

 select * into strict reaction from chaotic_internal.duardin_borrowed_105_reactions r
 where (r.lobby_id,r.turn_no,r.custody_id)=(m.lobby_id,m.turn_no,loan_id);
 if reaction.reflected_prevented=10 then return;end if;

 -- Record the cause before other Bombs can change either combatant's HP.
 insert into chaotic_internal.duardin_3x3_bomb_205_reflected_origins(
  lobby_id,turn_no,owner_id,owner_slot,owner_instance_id,revealed_turn,attack_instance_id,
  catalog_attack_id,raw_damage,hp_before,damage_events_before,borrowed_custody_id
 )
 select e.lobby_id,e.turn_no,reaction.borrower_id,reaction.attacker_slot,reaction.attacker_instance,
  att.bomb_205_revealed_turn,reaction.attack_instance,'105',e.base_damage,att.hp_remaining,att.damage_events,e.custody_id
 from public.chaotic_preview_3x3_borrowed_105_base_events e
 join public.chaotic_preview_3x3_borrowed_105_plans p using(lobby_id,turn_no,custody_id)
 join public.chaotic_preview_3x3_contact_intents c using(lobby_id,turn_no)
 join public.chaotic_preview_3x3_temporary_card_custody loan on (loan.lobby_id,loan.id)=(e.lobby_id,e.custody_id)
 join public.chaotic_preview_3x3_attack_hand original
  on (original.lobby_id,original.actor_id,original.card_slot)=(loan.lobby_id,loan.source_actor_id,loan.source_card_slot)
 join public.chaotic_preview_3x3_hp_wallets src
  on (src.lobby_id,src.actor_id,src.position,src.creature_instance_id)
   =(e.lobby_id,reaction.borrower_id,reaction.attacker_slot,reaction.attacker_instance)
 join public.chaotic_preview_3x3_hp_wallets dst
  on (dst.lobby_id,dst.actor_id,dst.position,dst.creature_instance_id)
   =(e.lobby_id,reaction.defender_id,reaction.defender_slot,reaction.defender_instance)
 join chaotic_internal.duardin_3x3_bomb_205_reveals b
  on (b.lobby_id,b.turn_no,b.owner_id,b.creature_slot,b.creature_instance_id)
   =(src.lobby_id,src.bomb_205_revealed_turn,src.actor_id,src.position,src.creature_instance_id)
 where (e.lobby_id,e.turn_no,e.custody_id)=(m.lobby_id,m.turn_no,loan_id)
  and m.status='active' and m.current_player=auth.uid() and e.borrower_id=m.current_player
  and e.defender_id=case m.current_player when m.host_id then m.guest_id when m.guest_id then m.host_id end
  and reaction.choice='duardin_refletir' and reaction.settled and reaction.reflected_prevented=0
  and (reaction.borrower_id,reaction.defender_id)=(e.borrower_id,e.defender_id)
  and (reaction.reflected_hp_before,reaction.reflected_damage_events_before)=(att.hp_remaining,att.damage_events)
  and (reaction.borrower_id,reaction.attacker_slot,reaction.attacker_instance)=(att.actor_id,att.position,att.creature_instance_id)
  and (p.borrower_id,p.defender_id,p.attacker_slot,p.defender_slot)
   =(e.borrower_id,e.defender_id,reaction.attacker_slot,reaction.defender_slot)
  and p.state='base_resolved_no_optional_reveal' and p.payment_applied and p.damage_applied
  and (c.attacker_id,c.defender_id,c.attacker_slot,c.defender_slot)
   =(e.borrower_id,e.defender_id,reaction.attacker_slot,reaction.defender_slot)
  and (c.attacker_creature_instance_id,c.defender_creature_instance_id,c.attacker_hp_at_contact,c.defender_hp_at_contact)
   =(reaction.attacker_instance,reaction.defender_instance,att.hp_remaining,e.hp_before)
  and e.hp_before=p.hp_before and e.hp_after=p.hp_base_after and e.hp_after=dst.hp_remaining
  and e.duardin_prevented_damage=0 and e.training_only and not e.official_match_modified
  and e.attack_cost=1 and e.base_damage=5 and e.points_after=e.points_before-1
  and (loan.borrower_id,loan.source_actor_id,loan.catalog_attack_id,loan.source_attack_instance_id)
   =(e.borrower_id,e.defender_id,'105',reaction.attack_instance)
  and loan.custody_state='released' and loan.released_turn=e.turn_no and loan.training_only
  and original.attack_instance_id=loan.source_attack_instance_id and original.card_state='deck'
  and not original.original_card_consumed and original.spent_turn is null
  and src.hp_remaining=0 and src.damage_events=att.damage_events+1
  and b.turn_no=att.bomb_205_revealed_turn and b.turn_no<e.turn_no
  and src.hp_max=b.hp_max_before+5 and src.hp_max=src.hp_initial+5;
 if not found then raise exception 'Reflexo letal da Bomba sem recibo válido do Vento Forte emprestado';end if;
end;
$fn$;
revoke all on function chaotic_internal.record_duardin_3x3_borrowed_reflected_bomb(
 public.chaotic_match_turns,public.chaotic_preview_3x3_hp_wallets,uuid) from public,anon,authenticated;

create function chaotic_internal.open_next_duardin_3x3_borrowed_reflected_bomb(m public.chaotic_match_turns,loan_id uuid)
returns boolean language plpgsql set search_path=''
as $fn$
begin
 insert into chaotic_internal.duardin_3x3_bomb_205_pending(
  lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn,reflection_origin,borrowed_custody_id
 )
 select o.lobby_id,o.turn_no,coalesce((
  select max(b.blast_no) from chaotic_internal.duardin_3x3_bomb_205_pending b
  where (b.lobby_id,b.turn_no)=(o.lobby_id,o.turn_no)
 ),0)+1,o.owner_id,o.owner_slot,o.owner_instance_id,o.revealed_turn,true,o.borrowed_custody_id
 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins o
 where (o.lobby_id,o.turn_no,o.borrowed_custody_id)=(m.lobby_id,m.turn_no,loan_id)
  and m.status='active' and o.owner_id=m.current_player
  and exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0)
  and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
   where (b.lobby_id,b.turn_no)=(o.lobby_id,o.turn_no)
    and (b.resolution_choice is null or (b.owner_id,b.creature_instance_id)=(o.owner_id,o.owner_instance_id)));
 return found;
end;
$fn$;
revoke all on function chaotic_internal.open_next_duardin_3x3_borrowed_reflected_bomb(public.chaotic_match_turns,uuid)
 from public,anon,authenticated;

do $install$
declare
 settlement text:=pg_get_functiondef('public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(uuid,integer)'::regprocedure);
 blast text:=pg_get_functiondef('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'::regprocedure);
begin
 if md5(settlement) is distinct from '9ce4ce15e54c57d31934d4a095d7a05c'
  or md5(blast) is distinct from 'dc9f6868777eedaec2397154e06459c2'
 then raise exception 'A liquidação da Bomba ou do Vento Forte emprestado mudou; revise o reflexo';end if;

 execute replace(settlement,$old$  outcome_recorded:=not bomb_open and cardinality(defeated_teams)>0;$old$,$new$
  if reflected>0 then
   perform chaotic_internal.record_duardin_3x3_borrowed_reflected_bomb(m,att,loan.id);
   if not bomb_open then bomb_open:=chaotic_internal.open_next_duardin_3x3_borrowed_reflected_bomb(m,loan.id);end if;
  end if;
  outcome_recorded:=not bomb_open and cardinality(defeated_teams)>0;$new$);

 execute replace(blast,$old$ elsif b.poison_source_turn is null and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then$old$,$new$
 elsif b.borrowed_custody_id is not null and chaotic_internal.open_next_duardin_3x3_borrowed_reflected_bomb(m,b.borrowed_custody_id) then
  return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 elsif b.borrowed_custody_id is null and b.poison_source_turn is null and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then$new$);
end;
$install$;
commit;
