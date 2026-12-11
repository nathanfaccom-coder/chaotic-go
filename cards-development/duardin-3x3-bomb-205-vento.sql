-- Staging only. Install after the reflected Bomb pilot and native 105 reveal RPC.
begin;

create function chaotic_internal.vento_105_has_revealed_bomb(
 gear public.chaotic_preview_3x3_private_equipment_checks
) returns boolean language sql stable set search_path=''
as $fn$
 select exists(
  select 1 from public.chaotic_preview_3x3_hp_wallets h
  join chaotic_internal.duardin_3x3_bomb_205_reveals b
   on (b.lobby_id,b.turn_no,b.owner_id,b.creature_slot,b.creature_instance_id)
    =(h.lobby_id,h.bomb_205_revealed_turn,h.actor_id,h.position,h.creature_instance_id)
  where (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)
    =(gear.lobby_id,gear.defender_id,gear.defender_slot,gear.defender_creature_instance_id)
   and b.turn_no<gear.turn_no and b.equipment_instance_id=gear.equipment_instance_id
   and b.hp_max_before+5=h.hp_max and h.hp_max=h.hp_initial+5
   and gear.equipment_status='owned_original_equipment_in_slot' and gear.catalog_equipment_id='205'
   and gear.equipment_name='Bomba de Fogo' and gear.rule_code='increase_energy_5_death_damage_25'
 )
$fn$;
revoke all on function chaotic_internal.vento_105_has_revealed_bomb(public.chaotic_preview_3x3_private_equipment_checks)
 from public,anon,authenticated;

create function chaotic_internal.open_duardin_3x3_vento_bomb(
 hp public.chaotic_preview_3x3_hp_wallets,e public.chaotic_preview_3x3_training_damage_events
) returns boolean language plpgsql set search_path=''
as $fn$
begin
 if e.hp_after<>0 or not exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=e.lobby_id and h.actor_id in(e.attacker_id,e.defender_id) and h.hp_remaining>0)
 then return false;end if;
 -- The knockout guard withheld the result for this verified equipment.
 -- Roll back the HP change if the native knockout receipt cannot open it.
 if not chaotic_internal.open_duardin_3x3_bomb_205(hp,e)
 then raise exception 'Nocaute do portador da Bomba sem recibo do Vento Forte';end if;
 return true;
end;
$fn$;
revoke all on function chaotic_internal.open_duardin_3x3_vento_bomb(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)
 from public,anon,authenticated;

do $install$
declare
 vento text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)'::regprocedure);
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_105_context(uuid,integer)'::regprocedure);
 ko text:=pg_get_functiondef('public.chaotic_record_preview_3x3_training_knockout()'::regprocedure);
 open_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reveal text:=pg_get_functiondef('public.chaotic_resolve_preview_3x3_vento_reveal(uuid,integer,integer,boolean)'::regprocedure);
begin
 if md5(vento) is distinct from 'd1f99c07f2890d6ef934f73429407d34'
  or md5(context_sql) is distinct from 'd5ee5ab4790806d2cad1431f9810d883'
  or md5(ko) is distinct from '4dc0e44c74b694670e469e13da608f87'
  or md5(open_bomb) is distinct from '05776e6d9826fe6cf42ba6b7824f4f76'
  or md5(reveal) is distinct from '92e5888e38cf3b6c39e27b2d1ed1a9ac'
 then raise exception 'O Vento Forte ou a Bomba mudou; revise a liquidação do 105 com equipamento revelado';end if;

 execute replace(context_sql,$old$
 and g.equipment_status='no_equipment_in_slot' and g.equipment_instance_id is null)$old$,$new$
 and ((g.equipment_status='no_equipment_in_slot' and g.equipment_instance_id is null)
  or chaotic_internal.vento_105_has_revealed_bomb(g)))$new$);

 open_bomb:=replace(open_bomb,$old$
 where e.catalog_attack_id='106' and e.hp_after=0 and hp.bomb_205_revealed_turn is not null$old$,$new$
 where e.hp_after=0 and hp.bomb_205_revealed_turn is not null
  and (e.catalog_attack_id='106' or (e.catalog_attack_id='105' and exists(
   select 1 from public.chaotic_preview_3x3_private_equipment_checks g
   where (g.lobby_id,g.turn_no,g.defender_id,g.defender_slot,g.defender_creature_instance_id)
    =(e.lobby_id,e.turn_no,hp.actor_id,hp.position,hp.creature_instance_id)
    and chaotic_internal.vento_105_has_revealed_bomb(g)
  )))$new$);
 execute replace(open_bomb,$anchor$and k.catalog_attack_id='106'$anchor$, 'and k.catalog_attack_id=e.catalog_attack_id');

 execute replace(ko,$old$
 if paid.catalog_attack_id='105' and n=3 and dead_count=3 and not exists($old$,$new$
 if paid.catalog_attack_id='105' and n=3 and dead_count=3 and not (
  exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks g
   where (g.lobby_id,g.turn_no,g.defender_id,g.defender_slot,g.defender_creature_instance_id)
    =(new.lobby_id,m.turn_no,new.actor_id,new.position,new.creature_instance_id)
    and chaotic_internal.vento_105_has_revealed_bomb(g))
  and exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0)
 ) and not exists($new$);

 vento:=replace(vento,' reveal_pending boolean;',' reveal_pending boolean; defender_bomb boolean;');
 vento:=replace(vento,$old$
 if found then return event_row;end if;
 if m.status is distinct from 'active'$old$,$new$
 if found then return event_row;end if;
 select e.* into event_row
 from public.chaotic_preview_3x3_training_damage_events e
 join public.chaotic_preview_3x3_private_equipment_checks g
  on (g.lobby_id,g.turn_no,g.defender_id,g.defender_slot)=(e.lobby_id,e.turn_no,e.defender_id,e.defender_slot)
 where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn and e.catalog_attack_id='105'
  and e.attacker_id=actor and chaotic_internal.vento_105_has_revealed_bomb(g);
 if found then return event_row;end if;
 if m.status is distinct from 'active'$new$);
 vento:=replace(vento,$old$
 if gear.lobby_id is null or gear.defender_id is distinct from w.defender_id
  or gear.defender_slot is distinct from w.defender_slot
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
 defender_bomb:=chaotic_internal.vento_105_has_revealed_bomb(gear);
 if gear.lobby_id is null or gear.defender_id is distinct from w.defender_id
  or gear.defender_slot is distinct from w.defender_slot
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or ((gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null) and not defender_bomb)$new$);
 vento:=replace(vento,$old$  if (reaction->>'reflected_damage')::integer>0 then$old$,$new$
  if (reaction->>'reflected_damage')::integer>0 or (defender_bomb and after_hp=0) then$new$);
 vento:=replace(vento,$old$  if chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;$old$,$new$
  if defender_bomb and chaotic_internal.open_duardin_3x3_vento_bomb(hp_def,event_row) then return event_row;end if;
  if chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;$new$);
 execute replace(vento,$old$
 update public.chaotic_preview_3x3_attack_spends
  set training_damage_applied=true,
      resolution_status='training_base_damage_105_optional_reveal_pending'
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,hp_before,hp_after,damage_dealt
 ) values(
  p_lobby_id,p_expected_turn,actor,w.defender_id,w.attacker_slot,w.defender_slot,
  w.attack_instance_id,before_hp,after_hp,before_hp-after_hp
 ) returning * into event_row;
 return event_row;$old$,$new$
 reveal_pending:=not (defender_bomb and after_hp=0
   and w.defender_id=any(chaotic_internal.duardin_3x3_defeated_teams(p_lobby_id)));
 update public.chaotic_preview_3x3_attack_spends
  set training_damage_applied=true,resolution_status=case when reveal_pending
   then 'training_base_damage_105_optional_reveal_pending' else 'training_base_damage_105_reveal_resolved' end
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 insert into public.chaotic_preview_3x3_training_damage_events(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attack_instance_id,hp_before,hp_after,damage_dealt,optional_reveal_pending,effects_fully_resolved
 ) values(
  p_lobby_id,p_expected_turn,actor,w.defender_id,w.attacker_slot,w.defender_slot,
  w.attack_instance_id,before_hp,after_hp,before_hp-after_hp,reveal_pending,not reveal_pending
 ) returning * into event_row;
 if defender_bomb then perform chaotic_internal.open_duardin_3x3_vento_bomb(hp_def,event_row);end if;
 return event_row;$new$);

 execute replace(reveal,' opponent:=case when actor=m.host_id then m.guest_id else m.host_id end;',$new$
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn and b.resolution_choice is null)
 then raise exception 'Conclua a Bomba de Fogo antes da revelação do Vento Forte';end if;
 opponent:=case when actor=m.host_id then m.guest_id else m.host_id end;$new$);
end;
$install$;
commit;
