-- Staging only. Install after the Fogo Primordial and revealed Bomb pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 drop constraint chaotic_bomb_205_reflected_attack_damage,
 add constraint chaotic_bomb_205_reflected_attack_damage check(
  (catalog_attack_id='101' and raw_damage in(10,15,20))
  or (catalog_attack_id='104' and raw_damage in(5,10,15,20,25,30))
  or (catalog_attack_id='105' and raw_damage=5)
  or (catalog_attack_id='106' and raw_damage=15)
  or (catalog_attack_id='107' and raw_damage in(5,10))
 );

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_107_attack_context(uuid,integer,boolean)'::regprocedure);
 vine text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_vine_107(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
begin
 if md5(context_sql) is distinct from '6d8a13e8fc99c43a7b19b4f1caaffca9'
  or md5(vine) is distinct from 'cbf5bfe5390d2230d2eeaf25d6eef25c'
  or md5(direct_bomb) is distinct from 'f97efa3f01a932ba4d0712269ae1964c'
  or md5(reflected_bomb) is distinct from '044f157d3ef660f2ea0869de97a057de'
 then raise exception 'A liquidação da Armadilha de Vinha ou da Bomba mudou; revise a integração';end if;

 context_sql:=replace(context_sql,$old$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id$new$);
 context_sql:=replace(context_sql,$old$
 -- Strict subset: original/native Fire and Water only. Dynamic element sources,
 -- Naty progression and attacker gear are not yet resolved by 3x3 training.$old$,$new$
 if (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
  or hp_def.bomb_205_revealed_turn is not null)
  and not (chaotic_internal.vento_105_has_revealed_bomb(gear)
   and chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_def,p_expected_turn,gear.equipment_instance_id))
 then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;
 -- Earth still comes from the original creature catalog. The Bomb has already
 -- added its HP during an earlier reveal and does not grant any element.$new$);
 execute replace(context_sql,$old$
  or nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null')
      is not null
 then raise exception 'Armadilha de Vinha no treino requer atacante sem equipamento e Deck original íntegro';end if;$old$,$new$
 then raise exception 'Armadilha de Vinha no treino requer atacante sem equipamento elegível e Deck original íntegro';end if;
 if (nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null') is not null
   or hp_att.bomb_205_revealed_turn is not null)
  and not chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_att,p_expected_turn)
 then raise exception 'Armadilha de Vinha no treino requer atacante sem equipamento ou com Bomba de Fogo já revelada';end if;$new$);

 direct_bomb:=replace(direct_bomb,$old$e.catalog_attack_id in('101','104','105')$old$,$new$e.catalog_attack_id in('101','104','105','107')$new$);
 execute replace(direct_bomb,$old$  and exists(select 1 from public.chaotic_preview_3x3_training_knockouts k$old$,$new$
  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))
  and exists(select 1 from public.chaotic_preview_3x3_training_knockouts k$new$);

 reflected_bomb:=replace(reflected_bomb,$old$r.catalog_attack_id in('101','104','105','106')$old$,
  $new$r.catalog_attack_id in('101','104','105','106','107')$new$);
 execute replace(reflected_bomb,$old$  and e.training_only and not e.official_hp_changed$old$,$new$
  and (e.catalog_attack_id<>'107' or chaotic_internal.duardin_107_has_attack_lock(e))
  and e.training_only and not e.official_hp_changed$new$);

 -- Keep the original 107 settlement, which writes the restriction before the
 -- knockout can be observed, then defer the outcome while a Bomb can fire.
 execute replace(vine,$old$
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=$old$,$new$
 if after_hp=0 or source_after_hp=0 then
  if after_hp=0 and dst.bomb_205_revealed_turn is not null and exists(
   select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
  ) then
   if not chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row)
   then raise exception 'Nocaute do portador da Bomba sem recibo da Armadilha de Vinha';end if;
   return event_row;
  end if;
  if source_after_hp=0 and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  defeated_teams:=$new$);
end;
$install$;
commit;
