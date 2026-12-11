-- Staging only. Install after the 111/112 and revealed Bomb pilot.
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
  or (catalog_attack_id='113' and raw_damage in(5,10))
  or (catalog_attack_id='114' and raw_damage in(10,15,20))
 );

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_fallen_allies_context(uuid,integer,boolean)'::regprocedure);
 settlement text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
begin
 if md5(context_sql) is distinct from '3194acb14c6d45a9bc2c2b299a201d59'
  or md5(settlement) is distinct from '0114e6ccf74447b2f7dde18abe4067b4'
  or md5(direct_bomb) is distinct from '25eec714dc74ada00c259a47f71900bf'
  or md5(reflected_bomb) is distinct from '043126bfc429a650951bae0582c8da2c'
 then raise exception 'A liquidação de PURGATÓRIO, ESQUELETO, Víbora ou da Bomba mudou; revise a integração';end if;

 -- Viper still requires a verified reservation on this turn. The other two
 -- attacks can only use the proof of a Bomb that has already been revealed.
 context_sql:=replace(context_sql,$old$
  or ((gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null)
   and not coalesce(chaotic_internal.duardin_3x3_bomb_205_verified(gear,w,proj.catalog_attack_id),false))$old$,$new$
  or (proj.catalog_attack_id='106'
   and (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null)
   and not coalesce(chaotic_internal.duardin_3x3_bomb_205_verified(gear,w,proj.catalog_attack_id),false))$new$);
 execute replace(context_sql,$old$ -- Only the server-owned 3-slot HP wallets represent the graveyard$old$,
 $new$ if proj.catalog_attack_id in('113','114') then
  if (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
   or hp_def.bomb_205_revealed_turn is not null)
   and not (chaotic_internal.vento_105_has_revealed_bomb(gear)
    and chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_def,p_expected_turn,gear.equipment_instance_id))
  then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;
  if hp_att.bomb_205_revealed_turn is not null
   and not chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_att,p_expected_turn)
  then raise exception 'Bomba de Fogo do atacante diverge da revelação anterior';end if;
 end if;
 -- Only the server-owned 3-slot HP wallets represent the graveyard$new$);

 -- The direct and reflected Bombs reuse the original paid damage event.
 -- Its validated bonus is already based on the pre-reflection graveyard.
 execute replace(direct_bomb,$old$e.catalog_attack_id in('101','104','105','107','110','111','112')$old$,
  $new$e.catalog_attack_id in('101','104','105','107','110','111','112','113','114')$new$);
 execute replace(reflected_bomb,$old$r.catalog_attack_id in('101','104','105','106','107','110','111','112')$old$,
  $new$r.catalog_attack_id in('101','104','105','106','107','110','111','112','113','114')$new$);
 execute replace(settlement,$old$ if source_after_hp=0 and attack.catalog_attack_id='106' then$old$,
  $new$ if source_after_hp=0 then$new$);
end;
$install$;
commit;
