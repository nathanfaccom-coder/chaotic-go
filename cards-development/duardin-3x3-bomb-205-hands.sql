-- Staging only. Install after the SONAR 110 and revealed Bomb pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 drop constraint chaotic_bomb_205_reflected_attack_damage,
 add constraint chaotic_bomb_205_reflected_attack_damage check(
  (catalog_attack_id='101' and raw_damage in(10,15,20))
  or (catalog_attack_id='104' and raw_damage in(5,10,15,20,25,30))
  or (catalog_attack_id='105' and raw_damage=5)
  or (catalog_attack_id='106' and raw_damage=15)
  or (catalog_attack_id='107' and raw_damage in(5,10))
  or (catalog_attack_id='110' and raw_damage in(10,20))
  or (catalog_attack_id='111' and raw_damage=10)
  or (catalog_attack_id='112' and raw_damage=5)
 );

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_attack_lock_attack_context(uuid,integer,boolean)'::regprocedure);
 hands text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_attack_lock(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
begin
 if md5(context_sql) is distinct from 'fe8f00b409868ccfa0de7659453f552c'
  or md5(hands) is distinct from '9e33aae1b36bca1a1ab5e061a12d5a70'
  or md5(direct_bomb) is distinct from '006ef75ed4f6254aadaea6b052ffd49d'
  or md5(reflected_bomb) is distinct from '9f5e8c502bb14dd624bf7eff4d6750fa'
 then raise exception 'A liquidação dos ataques 111/112 ou da Bomba mudou; revise a integração';end if;

 context_sql:=replace(context_sql,$old$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id$new$);
 execute replace(context_sql,$old$
 return query select hp_att,hp_def,w.attack_instance_id,proj.catalog_attack_id,damage_points,lock_duration;$old$,$new$
 if (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
  or hp_def.bomb_205_revealed_turn is not null)
  and not (chaotic_internal.vento_105_has_revealed_bomb(gear)
   and chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_def,p_expected_turn,gear.equipment_instance_id))
 then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;
 if hp_att.bomb_205_revealed_turn is not null
  and not chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_att,p_expected_turn)
 then raise exception 'Bomba de Fogo do atacante diverge da revelação anterior';end if;
 return query select hp_att,hp_def,w.attack_instance_id,proj.catalog_attack_id,damage_points,lock_duration;$new$);

 direct_bomb:=replace(direct_bomb,$old$e.catalog_attack_id in('101','104','105','107','110')$old$,
  $new$e.catalog_attack_id in('101','104','105','107','110','111','112')$new$);
 execute replace(direct_bomb,$old$  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))$old$,
  $new$  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))
  and (e.catalog_attack_id not in('111','112') or chaotic_internal.duardin_attack_lock_has_effect(e))$new$);

 reflected_bomb:=replace(reflected_bomb,$old$r.catalog_attack_id in('101','104','105','106','107','110')$old$,
  $new$r.catalog_attack_id in('101','104','105','106','107','110','111','112')$new$);
 execute replace(reflected_bomb,$old$  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))$old$,
  $new$  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))
  and (e.catalog_attack_id not in('111','112') or chaotic_internal.duardin_attack_lock_has_effect(e))$new$);

 -- The duration and draw permission are recorded by the original attack
 -- settlement before either knockout can trigger a Bomb.
 execute replace(hands,$old$
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=$old$,$new$
 if after_hp=0 or source_after_hp=0 then
  if after_hp=0 and dst.bomb_205_revealed_turn is not null and exists(
   select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
  ) then
   if not chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row)
   then raise exception 'Nocaute do portador da Bomba sem recibo da Mão Eletrônica ou da Mão Mão';end if;
   return event_row;
  end if;
  if source_after_hp=0 and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  defeated_teams:=$new$);
end;
$install$;
commit;
