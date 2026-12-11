-- Staging only. Install after the Acid 101 and revealed Bomb pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 drop constraint chaotic_bomb_205_reflected_attack_damage,
 add constraint chaotic_bomb_205_reflected_attack_damage check(
  (catalog_attack_id='101' and raw_damage in(10,15,20))
  or (catalog_attack_id='104' and raw_damage in(5,10,15,20,25,30))
  or (catalog_attack_id='105' and raw_damage=5)
  or (catalog_attack_id='106' and raw_damage=15)
 );

create function chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(
 hp public.chaotic_preview_3x3_hp_wallets,attack_turn integer,expected_equipment text default null
) returns boolean language plpgsql set search_path=''
as $fn$
declare
 deck jsonb;
 equipment text;
begin
 select g.data into deck from public.chaotic_preview_3x3_allies a
 join public.chaotic_game_nodes g on g.user_id=a.actor_id
  and g.node_path in('decks/3x3_slot_'||a.deck_slot,'decks/3x3_'||a.deck_slot)
 where (a.lobby_id,a.actor_id,a.position,a.creature_instance_id)=(hp.lobby_id,hp.actor_id,hp.position,hp.creature_instance_id)
 order by (g.node_path='decks/3x3_slot_'||a.deck_slot) desc limit 1 for share of g;
 if jsonb_typeof(deck->'criaturas') is distinct from 'array'
  or jsonb_typeof(deck->'equipamentos') is distinct from 'array'
  or deck->'criaturas'->>(hp.position-1) is distinct from hp.creature_instance_id
 then return false;end if;
 equipment:=deck->'equipamentos'->>(hp.position-1);
 return (expected_equipment is null or expected_equipment=equipment)
  and chaotic_internal.vento_105_has_revealed_bomb(hp.lobby_id,attack_turn,hp.actor_id,hp.position,hp.creature_instance_id,equipment)
  and chaotic_internal.duardin_3x3_bomb_205_original_in_album(hp.actor_id,equipment);
end;
$fn$;
revoke all on function chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(public.chaotic_preview_3x3_hp_wallets,integer,text)
 from public,anon,authenticated;

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_104_attack_context(uuid,integer,boolean)'::regprocedure);
 fire text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fire_104(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
begin
 if md5(context_sql) is distinct from '5646d7ccf8a39b7257d5d650bfee59c7'
  or md5(fire) is distinct from '5075696ec1eadd1877610d16b08ce532'
  or md5(direct_bomb) is distinct from 'ef0ffc8a1701ef269b161776103e618c'
  or md5(reflected_bomb) is distinct from 'bb65c4c191a51e269db72a66a8b01ed1'
 then raise exception 'A liquidação do Fogo Primordial ou da Bomba mudou; revise a integração';end if;

 context_sql:=replace(context_sql,$old$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id$new$);
 execute replace(context_sql,$old$ return query select hp_att,hp_def,w.attack_instance_id;$old$,$new$
 if (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
  or hp_def.bomb_205_revealed_turn is not null)
  and not (chaotic_internal.vento_105_has_revealed_bomb(gear)
   and chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_def,p_expected_turn,gear.equipment_instance_id))
 then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;
 if hp_att.bomb_205_revealed_turn is not null
  and not chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_att,p_expected_turn)
 then raise exception 'Bomba de Fogo do atacante diverge da revelação anterior';end if;
 return query select hp_att,hp_def,w.attack_instance_id;$new$);

 -- The direct origin still requires the native knockout and the die from the
 -- paid damage event. Reflected damage uses twice that event's verified base.
 execute replace(direct_bomb,$old$e.catalog_attack_id in('101','105')$old$,$new$e.catalog_attack_id in('101','104','105')$new$);
 execute replace(reflected_bomb,$old$r.catalog_attack_id in('101','105','106')$old$,$new$r.catalog_attack_id in('101','104','105','106')$new$);

 execute replace(fire,$old$
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=$old$,$new$
 if after_hp=0 or source_after_hp=0 then
  if after_hp=0 and dst.bomb_205_revealed_turn is not null and exists(
   select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
  ) then
   if not chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row)
   then raise exception 'Nocaute do portador da Bomba sem recibo do Fogo Primordial';end if;
   return event_row;
  end if;
  if source_after_hp=0 and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  defeated_teams:=$new$);
end;
$install$;
commit;
