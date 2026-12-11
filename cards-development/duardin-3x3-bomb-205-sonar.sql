-- Staging only. Install after the Vine 107 and revealed Bomb pilot.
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
 );

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_110_attack_context(uuid,integer,boolean)'::regprocedure);
 sonar text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_sonar_110(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
 blast text:=pg_get_functiondef('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'::regprocedure);
 search_rpc text:=pg_get_functiondef('public.chaotic_resolve_preview_3x3_sonar_search(uuid,integer,integer,boolean)'::regprocedure);
 search_receipt constant text:=$receipt$return pg_catalog.jsonb_build_object(
  'search_succeeded',event_row.search_succeeded,
  'searched_card_slot',event_row.searched_card_slot,
  'attack_name',event_row.attack_name,
  'hand_count_after',event_row.hand_count_after,
  'effects_fully_resolved',true,
  'training_only',true,'original_card_consumed',false);$receipt$;
 match_lock constant text:=' select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;';
begin
 if md5(context_sql) is distinct from '5f053f042a44cbfe9633413b5d58dbc5'
  or md5(sonar) is distinct from 'c5959988f99a6f069f97ec42cb39905a'
  or md5(direct_bomb) is distinct from '8b0d6a8a58d791f2931ec6a0c7315dd0'
  or md5(reflected_bomb) is distinct from 'be727476ba6839dfd40e0584fcb2bdcb'
  or md5(blast) is distinct from '618db007175db18ab911b8515df1f44e'
  or md5(search_rpc) is distinct from 'c923274a1fc2a04103f059f554a68e2c'
  or strpos(search_rpc,search_receipt)=0
 then raise exception 'A liquidação ou a busca do SONAR ou da Bomba mudou; revise a integração';end if;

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
 -- The Bomb has already added HP. Native Earth/Air, Guru and the full
 -- immunity of Rex still use the original SONAR checks below.$new$);
 execute replace(context_sql,$old$
  or nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null')
      is not null
 then raise exception 'SONAR no treino requer atacante sem equipamento e Deck original íntegro';end if;$old$,$new$
 then raise exception 'SONAR no treino requer atacante sem equipamento elegível e Deck original íntegro';end if;
 if (nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null') is not null
   or hp_att.bomb_205_revealed_turn is not null)
  and not chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_att,p_expected_turn)
 then raise exception 'SONAR no treino requer atacante sem equipamento ou com Bomba de Fogo já revelada';end if;$new$);

 execute replace(direct_bomb,$old$e.catalog_attack_id in('101','104','105','107')$old$,$new$e.catalog_attack_id in('101','104','105','107','110')$new$);
 execute replace(reflected_bomb,$old$r.catalog_attack_id in('101','104','105','106','107')$old$,
  $new$r.catalog_attack_id in('101','104','105','106','107','110')$new$);

 execute replace(sonar,$old$
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=$old$,$new$
 if after_hp=0 or source_after_hp=0 then
  if after_hp=0 and dst.bomb_205_revealed_turn is not null and exists(
   select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
  ) then
   if not chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row)
   then raise exception 'Nocaute do portador da Bomba sem recibo do SONAR';end if;
   return event_row;
  end if;
  if source_after_hp=0 and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  defeated_teams:=$new$);

 -- Close the original search only when the last Bomb ends this match.
 execute replace(blast,$old$
  if cardinality(defeated_teams)>0 then
   if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;$old$,$new$
  if cardinality(defeated_teams)>0 then
   update public.chaotic_preview_3x3_training_damage_events e set effects_fully_resolved=true
    where (e.lobby_id,e.turn_no,e.catalog_attack_id)=(b.lobby_id,b.evidence_damage_turn,'110')
     and b.poison_source_turn is null and not e.effects_fully_resolved;
   if found then
    update public.chaotic_preview_3x3_attack_spends p set resolution_status='training_elemental_sonar_110_search_closed_terminal'
     where (p.lobby_id,p.turn_no,p.catalog_attack_id)=(b.lobby_id,b.evidence_damage_turn,'110')
      and p.training_damage_applied and p.resolution_status='training_elemental_sonar_110_rex_immunity_search_pending';
    if not found then raise exception 'Busca SONAR sem recibo de ataque após a Bomba';end if;
   end if;
   if cardinality(defeated_teams)=1 then defeated:=defeated_teams[1];end if;$new$);

 -- A retransmission of a committed search after a Bomb restores its private
 -- receipt to its author, even after the turn advances.
 search_rpc:=replace(search_rpc,match_lock,match_lock||$new$
 if not p_lookup_only and m.lobby_id is not null and actor in(m.host_id,m.guest_id) then
  select s.* into event_row from public.chaotic_preview_3x3_sonar_search_events s
  where (s.lobby_id,s.turn_no,s.actor_id)=(p_lobby_id,p_expected_turn,actor)
   and exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
    where (b.lobby_id,b.turn_no,b.evidence_damage_turn)=(s.lobby_id,s.turn_no,s.turn_no)
     and b.poison_source_turn is null and b.resolution_choice is not null);
  if found then
   if p_card_slot is distinct from event_row.searched_card_slot
   then raise exception 'A busca do SONAR já escolheu outra resposta';end if;
   $new$||search_receipt||$new$
  end if;
 end if;$new$);
 search_rpc:=replace(search_rpc,$old$ if not found or m.status<>'active'$old$,$new$ if m.lobby_id is null or m.status<>'active'$new$);
 execute replace(search_rpc,$old$ select * into spent from public.chaotic_preview_3x3_attack_spends$old$,$new$
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where (b.lobby_id,b.turn_no)=(p_lobby_id,p_expected_turn) and b.resolution_choice is null)
 then raise exception 'Conclua a Bomba de Fogo antes da busca do SONAR';end if;
 select * into spent from public.chaotic_preview_3x3_attack_spends$new$);
end;
$install$;
commit;
