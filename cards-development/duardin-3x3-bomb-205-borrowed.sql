-- Staging only. Install after the owned Vento Forte and revealed Bomb pilot.
begin;

-- The same proof is used after the original equipment inspection for owned
-- and borrowed attacks. The 5 HP was granted by the recorded earlier reveal.
create function chaotic_internal.vento_105_has_revealed_bomb(
 p_lobby_id uuid,p_turn integer,p_owner_id uuid,p_slot smallint,p_creature text,p_equipment text
) returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_preview_3x3_hp_wallets h
  join chaotic_internal.duardin_3x3_bomb_205_reveals b
   on (b.lobby_id,b.turn_no,b.owner_id,b.creature_slot,b.creature_instance_id)
    =(h.lobby_id,h.bomb_205_revealed_turn,h.actor_id,h.position,h.creature_instance_id)
  where (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)
    =(p_lobby_id,p_owner_id,p_slot,p_creature)
   and b.turn_no<p_turn and b.equipment_instance_id=p_equipment
   and b.hp_max_before+5=h.hp_max and h.hp_max=h.hp_initial+5
 )
$fn$;
revoke all on function chaotic_internal.vento_105_has_revealed_bomb(uuid,integer,uuid,smallint,text,text)
 from public,anon,authenticated;

create or replace function chaotic_internal.vento_105_has_revealed_bomb(
 gear public.chaotic_preview_3x3_private_equipment_checks
) returns boolean language sql stable set search_path=''
as $fn$
 select coalesce(gear.equipment_status='owned_original_equipment_in_slot' and gear.catalog_equipment_id='205'
  and gear.equipment_name='Bomba de Fogo' and gear.rule_code='increase_energy_5_death_damage_25'
  and chaotic_internal.vento_105_has_revealed_bomb(gear.lobby_id,gear.turn_no,gear.defender_id,
   gear.defender_slot,gear.defender_creature_instance_id,gear.equipment_instance_id),false)
$fn$;

alter table public.chaotic_preview_3x3_borrowed_105_base_events
 add unique(lobby_id,turn_no,custody_id);

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column borrowed_custody_id uuid,
 add constraint chaotic_bomb_205_borrowed_origin_shape check(
  borrowed_custody_id is null or (poison_source_turn is null and not reflection_origin)
 ),
 drop constraint chaotic_bomb_205_damage_origin_fk,
 drop constraint chaotic_bomb_205_root_knockout_fk,
 drop column evidence_damage_turn,
 drop column root_owner_id,
 drop column root_creature_slot;
alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column evidence_damage_turn integer generated always as
  (case when borrowed_custody_id is null then coalesce(poison_source_turn,turn_no) end) stored,
 add column root_owner_id uuid generated always as
  (case when blast_no=1 and poison_source_turn is null and not reflection_origin
    and borrowed_custody_id is null then owner_id end) stored,
 add column root_creature_slot smallint generated always as
  (case when blast_no=1 and poison_source_turn is null and not reflection_origin
    and borrowed_custody_id is null then creature_slot end) stored,
 add column borrowed_root_turn integer generated always as
  (case when blast_no=1 and borrowed_custody_id is not null then turn_no end) stored,
 add constraint chaotic_bomb_205_damage_origin_fk foreign key(lobby_id,evidence_damage_turn)
  references public.chaotic_preview_3x3_training_damage_events(lobby_id,turn_no) on delete cascade,
 add constraint chaotic_bomb_205_root_knockout_fk foreign key(lobby_id,root_owner_id,root_creature_slot)
  references public.chaotic_preview_3x3_training_knockouts(lobby_id,defender_id,defender_slot) on delete cascade,
 add constraint chaotic_bomb_205_borrowed_damage_fk foreign key(lobby_id,turn_no,borrowed_custody_id)
  references public.chaotic_preview_3x3_borrowed_105_base_events(lobby_id,turn_no,custody_id) on delete cascade,
 add constraint chaotic_bomb_205_borrowed_knockout_fk foreign key(lobby_id,borrowed_root_turn)
  references public.chaotic_preview_3x3_borrowed_105_knockouts(lobby_id,turn_no) on delete cascade;

create function chaotic_internal.open_duardin_3x3_borrowed_105_bomb(
 hp public.chaotic_preview_3x3_hp_wallets,loan_id uuid,attack_turn integer,equipment text
) returns boolean language plpgsql set search_path=''
as $fn$
begin
 if not exists(select 1 from public.chaotic_match_turns m
  join public.chaotic_preview_3x3_hp_wallets h on h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id)
  where (m.lobby_id,m.turn_no)=(hp.lobby_id,attack_turn) and h.hp_remaining>0)
 then return false;end if;
 insert into chaotic_internal.duardin_3x3_bomb_205_pending(
  lobby_id,turn_no,owner_id,creature_slot,creature_instance_id,revealed_turn,borrowed_custody_id
 )
 select ko.lobby_id,ko.turn_no,ko.defender_id,ko.defender_slot,ko.defender_creature_instance_id,
  hp.bomb_205_revealed_turn,e.custody_id
 from public.chaotic_preview_3x3_borrowed_105_knockouts ko
 join public.chaotic_preview_3x3_borrowed_105_base_events e using(lobby_id,turn_no,custody_id)
 join public.chaotic_preview_3x3_borrowed_105_plans plan using(lobby_id,turn_no,custody_id)
 join public.chaotic_preview_3x3_temporary_card_custody loan on loan.id=e.custody_id and loan.lobby_id=e.lobby_id
 join public.chaotic_preview_3x3_attack_hand original on
  (original.lobby_id,original.actor_id,original.card_slot)=(loan.lobby_id,loan.source_actor_id,loan.source_card_slot)
 join public.chaotic_preview_3x3_hp_wallets current_hp on
  (current_hp.lobby_id,current_hp.actor_id,current_hp.position,current_hp.creature_instance_id)
   =(ko.lobby_id,ko.defender_id,ko.defender_slot,ko.defender_creature_instance_id)
 where (ko.lobby_id,ko.turn_no,ko.custody_id)=(hp.lobby_id,attack_turn,loan_id)
  and (ko.defender_id,ko.defender_slot,ko.defender_creature_instance_id)=(hp.actor_id,hp.position,hp.creature_instance_id)
  and (e.borrower_id,e.defender_id,e.hp_before,e.hp_after)=(ko.borrower_id,ko.defender_id,hp.hp_remaining,0)
  and e.duardin_prevented_damage=0 and ko.hp_before=e.hp_before and current_hp.hp_remaining=0
  and current_hp.damage_events=hp.damage_events+1
  and (plan.borrower_id,plan.defender_id,plan.defender_slot,plan.hp_before)
   =(ko.borrower_id,ko.defender_id,ko.defender_slot,ko.hp_before)
  and plan.state='base_resolved_no_optional_reveal' and plan.payment_applied and plan.damage_applied
  and (loan.borrower_id,loan.source_actor_id,loan.catalog_attack_id)=(ko.borrower_id,ko.defender_id,'105')
  and loan.custody_state='released' and loan.released_turn=attack_turn
  and original.attack_instance_id=loan.source_attack_instance_id and original.card_state='deck'
  and not original.original_card_consumed and original.spent_turn is null
  and chaotic_internal.vento_105_has_revealed_bomb(hp.lobby_id,attack_turn,hp.actor_id,hp.position,hp.creature_instance_id,equipment);
 if not found then raise exception 'Nocaute do portador da Bomba sem recibo do Vento Forte emprestado';end if;
 return true;
end;
$fn$;
revoke all on function chaotic_internal.open_duardin_3x3_borrowed_105_bomb(
 public.chaotic_preview_3x3_hp_wallets,uuid,integer,text) from public,anon,authenticated;

-- A read begun on the active screen can reach PostgreSQL after the final blast.
create function chaotic_internal.borrowed_105_bomb_finished(m public.chaotic_match_turns)
returns boolean language sql stable set search_path=''
as $fn$
 select m.status='finished' and exists(
  select 1 from public.chaotic_preview_3x3_training_outcomes o
  join chaotic_internal.duardin_3x3_bomb_205_pending b
   on (b.lobby_id,b.turn_no,b.blast_no)=(o.lobby_id,o.decided_turn,o.bomb_205_blast_no)
  where (o.lobby_id,o.decided_turn)=(m.lobby_id,m.turn_no) and b.borrowed_custody_id is not null
 )
$fn$;
revoke all on function chaotic_internal.borrowed_105_bomb_finished(public.chaotic_match_turns)
 from public,anon,authenticated;

do $install$
declare
 settlement text:=pg_get_functiondef('public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(uuid,integer)'::regprocedure);
 native text:=pg_get_functiondef('public.chaotic_settle_preview_3x3_borrowed_105_base(uuid,integer)'::regprocedure);
 blast text:=pg_get_functiondef('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'::regprocedure);
 reveal text:=pg_get_functiondef('public.chaotic_resolve_preview_3x3_borrowed_105_reveal(uuid,integer,integer,boolean)'::regprocedure);
 priority_status text:=pg_get_functiondef('public.chaotic_get_preview_3x3_borrowed_105_priority(uuid)'::regprocedure);
 checkpoint text:=pg_get_functiondef('public.chaotic_get_preview_3x3_resume_status(uuid)'::regprocedure);
 borrowed_cards text:=pg_get_functiondef('public.chaotic_get_preview_3x3_borrowed_attacks(uuid)'::regprocedure);
begin
 if md5(settlement) is distinct from '27e525ff353c2bb13a5a127730124f12'
  or md5(native) is distinct from '29d67d79e82679b0b25fbe40a02aa04e'
  or md5(blast) is distinct from '248c46d2ebf6629302a155ee6ea45e44'
  or md5(reveal) is distinct from 'abf917ea512fdd8c37e7bf316ee9866b'
  or md5(priority_status) is distinct from '2bc1dbf2935eb5109d5ebf70d02b02bf'
  or md5(checkpoint) is distinct from '71cb4b7dbe8042e26979364b0af8b2ce'
  or md5(borrowed_cards) is distinct from 'cfcab12e98bfcb1a3ca61adcd6d7051d'
 then raise exception 'A Bomba ou o Vento Forte emprestado mudou; revise a liquidação';end if;

 settlement:=replace(settlement,' outcome_recorded boolean:=false;',$new$
 defender_bomb boolean:=false;
 bomb_open boolean:=false;
 outcome_recorded boolean:=false;$new$);
 settlement:=replace(settlement,$old$   if equip_cat.equipment_id is null$old$,$new$
   defender_bomb:=coalesce(equip_cat.equipment_id='205' and equip_cat.equipment_name='Bomba de Fogo'
    and equip_cat.rule_code='increase_energy_5_death_damage_25'
    and chaotic_internal.vento_105_has_revealed_bomb(
     p_lobby_id,p_expected_turn,plan.defender_id,plan.defender_slot,c.defender_creature_instance_id,gear),false);
   if not defender_bomb and (equip_cat.equipment_id is null$new$);
 settlement:=replace(settlement,$old$or equip_cat.equipment_id not in('202','204','206','207')$old$,
  $new$or equip_cat.equipment_id not in('202','204','206','207'))$new$);
 settlement:=replace(settlement,$old$   insert into public.chaotic_preview_3x3_borrowed_105_equipment_audits($old$,$new$
   -- This audit records inert equipment. A revealed Bomb uses its own reveal and knockout receipts.
   if not defender_bomb then
    insert into public.chaotic_preview_3x3_borrowed_105_equipment_audits($new$);
 settlement:=replace(settlement,$old$gear,equip_cat.equipment_id,equip_cat.rule_code,true,true);$old$,$new$
     gear,equip_cat.equipment_id,equip_cat.rule_code,true,true);
   end if;$new$);
 settlement:=replace(settlement,$old$ select a.prevented,a.reflected into prevented,reflected$old$,$new$
 if def.bomb_205_revealed_turn is not null and not defender_bomb
 then raise exception 'Equipamento ainda precisa de resposta defensiva completa';end if;
 select a.prevented,a.reflected into prevented,reflected$new$);
 settlement:=replace(settlement,$old$  outcome_recorded:=cardinality(defeated_teams)>0;$old$,$new$
  if defender_bomb and after_hp=0 then
   bomb_open:=chaotic_internal.open_duardin_3x3_borrowed_105_bomb(def,loan.id,p_expected_turn,gear);
  end if;
  outcome_recorded:=not bomb_open and cardinality(defeated_teams)>0;$new$);
 execute replace(settlement,$old$'optional_reveal_pending',prevented=0 and not outcome_recorded,$old$,$new$
  'optional_reveal_pending',prevented=0 and not outcome_recorded and not bomb_open,$new$);

 -- Legacy settlement cannot bypass the reveal when gear was removed from the deck.
 execute replace(native,$old$ update public.chaotic_preview_3x3_attack_wallets$old$,$new$
 if def.bomb_205_revealed_turn is not null
 then raise exception 'Bomba de Fogo revelada exige a liquidação emprestada com reação';end if;
 update public.chaotic_preview_3x3_attack_wallets$new$);

 execute replace(blast,$old$creature_instance_id,revealed_turn,poison_source_turn
  ) values(b.lobby_id,b.turn_no,b.blast_no+1,b.target_id,b.target_slot,b.target_instance_id,
    target.bomb_205_revealed_turn,b.poison_source_turn);$old$,$new$
   creature_instance_id,revealed_turn,poison_source_turn,borrowed_custody_id
  ) values(b.lobby_id,b.turn_no,b.blast_no+1,b.target_id,b.target_slot,b.target_instance_id,
    target.bomb_205_revealed_turn,b.poison_source_turn,b.borrowed_custody_id);$new$);

 execute replace(reveal,$old$ opponent:=case when actor=m.host_id then m.guest_id else m.host_id end;$old$,$new$
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.resolution_choice is null)
 then raise exception 'Conclua a Bomba de Fogo antes da revelação do Vento Forte emprestado';end if;
 opponent:=case when actor=m.host_id then m.guest_id else m.host_id end;$new$);
 priority_status:=replace(priority_status,$old$or m.status<>'active'$old$,$new$
   or (m.status<>'active' and not chaotic_internal.borrowed_105_bomb_finished(m))$new$);
 priority_status:=replace(priority_status,$old$ if plan.lobby_id is null$old$,$new$
 if plan.lobby_id is null or m.status='finished'$new$);
 execute replace(priority_status,$old$and paid.duardin_prevented_damage=0$old$,$new$and paid.duardin_prevented_damage=0
    and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
     where b.lobby_id=paid.lobby_id and b.turn_no=paid.turn_no and b.resolution_choice is null)$new$);
 execute replace(checkpoint,$old$paid.duardin_prevented_damage=0 and not exists($old$,$new$
    paid.duardin_prevented_damage=0 and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
     where b.lobby_id=paid.lobby_id and b.turn_no=paid.turn_no and b.resolution_choice is null)
    and not exists($new$);
 -- An active roster read can arrive after the final blast. Return an empty
 -- borrowed-card list in that case, keeping all original membership checks.
 borrowed_cards:=replace(borrowed_cards,$old$or m.status<>'active'$old$,$new$
   or (m.status<>'active' and not chaotic_internal.borrowed_105_bomb_finished(m))$new$);
 execute replace(borrowed_cards,$old$and c.custody_state='held' and c.training_only$old$,$new$
    and c.custody_state='held' and c.training_only and m.status='active'$new$);
end;
$install$;
commit;
