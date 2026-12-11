-- Staging only. Install after the reflected borrowed Vento Forte Bomb pilot.
begin;

alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 drop constraint duardin_3x3_bomb_205_reflected_origins_catalog_attack_id_check,
 drop constraint duardin_3x3_bomb_205_reflected_origins_check2,
 add constraint chaotic_bomb_205_reflected_attack_damage check(
  (catalog_attack_id='101' and raw_damage in(10,15,20))
  or (catalog_attack_id='105' and raw_damage=5)
  or (catalog_attack_id='106' and raw_damage=15)
 );

create function chaotic_internal.duardin_3x3_bomb_205_original_in_album(owner_id uuid,equipment text)
returns boolean language plpgsql set search_path=''
as $fn$
declare
 album jsonb;
begin
 select g.data into album from public.chaotic_game_nodes g
 where g.user_id=owner_id and g.node_path='album' for share;
 if jsonb_typeof(album)='object' then
  select coalesce(jsonb_agg(x.value),'[]'::jsonb) into album from jsonb_each(album) x;
 elsif jsonb_typeof(album) is distinct from 'array' then
  return false;
 end if;
 return (select count(*)=1 and min(x.value->>'nome')='Bomba de Fogo'
  from jsonb_array_elements(album) x
  where x.value->>'id'=equipment and x.value->>'tipoCarta'='Equipamento') is true;
end;
$fn$;
revoke all on function chaotic_internal.duardin_3x3_bomb_205_original_in_album(uuid,text) from public,anon,authenticated;

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_101_attack_context(uuid,integer,boolean)'::regprocedure);
 acid text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_acid_101(uuid,integer)'::regprocedure);
 direct_bomb text:=pg_get_functiondef('chaotic_internal.open_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events)'::regprocedure);
 reflected_bomb text:=pg_get_functiondef('chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)'::regprocedure);
begin
 if md5(context_sql) is distinct from 'ae1eac9fe5d790ef8699d3a028599932'
  or md5(acid) is distinct from 'b4d2404cb02cdf44bdb510d5a3e00326'
  or md5(direct_bomb) is distinct from '8f064e772db2b4595158e44f5d732a4f'
  or md5(reflected_bomb) is distinct from '68ee1cabd680ea09abe098a1b27d5c27'
 then raise exception 'A liquidação do Ácido Gástrico ou da Bomba mudou; revise a integração';end if;

 context_sql:=replace(context_sql,$old$ actor_deck jsonb;$old$,$new$
 actor_deck jsonb;
 attacker_gear text;
 defender_deck jsonb;$new$);
 context_sql:=replace(context_sql,$old$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
  or gear.defender_creature_instance_id is distinct from creature.defender_creature_instance_id$new$);
 context_sql:=replace(context_sql,$old$
 -- Strict subset: original/native Fire and Water only. Dynamic element sources,
 -- Naty progression and attacker gear are not yet resolved by 3x3 training.$old$,$new$
 if gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
  or hp_def.bomb_205_revealed_turn is not null then
  if not chaotic_internal.vento_105_has_revealed_bomb(gear)
  then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;
  select g.data into defender_deck from public.chaotic_game_nodes g
   where g.user_id=w.defender_id
    and g.node_path in('decks/3x3_slot_'||gear.source_deck_slot,'decks/3x3_'||gear.source_deck_slot)
   order by (g.node_path='decks/3x3_slot_'||gear.source_deck_slot) desc limit 1 for share;
  if jsonb_typeof(defender_deck->'criaturas') is distinct from 'array'
   or jsonb_typeof(defender_deck->'equipamentos') is distinct from 'array'
   or defender_deck->'criaturas'->>(w.defender_slot-1) is distinct from hp_def.creature_instance_id
   or defender_deck->'equipamentos'->>(w.defender_slot-1) is distinct from gear.equipment_instance_id
  then raise exception 'Bomba de Fogo do defensor diverge do equipamento conferido';end if;
  if not chaotic_internal.duardin_3x3_bomb_205_original_in_album(w.defender_id,gear.equipment_instance_id)
  then raise exception 'Bomba de Fogo do defensor não é original única no álbum';end if;
 end if;
 -- The revealed Bomb's HP is already part of the wallet.
 -- The Acid still uses only the attacker's original Fire and Water.$new$);
 execute replace(context_sql,$old$
  or nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null')
      is not null
 then raise exception 'Ácido Gástrico no treino requer atacante sem equipamento e Deck original íntegro';end if;$old$,$new$
 then raise exception 'Ácido Gástrico no treino requer atacante sem equipamento elegível e Deck original íntegro';end if;
 attacker_gear:=nullif(nullif(actor_deck->'equipamentos'->>(w.attacker_slot-1),''),'null');
 if (attacker_gear is not null or hp_att.bomb_205_revealed_turn is not null)
  and not (chaotic_internal.vento_105_has_revealed_bomb(
   p_lobby_id,p_expected_turn,actor,hp_att.position,hp_att.creature_instance_id,attacker_gear)
   and chaotic_internal.duardin_3x3_bomb_205_original_in_album(actor,attacker_gear))
 then raise exception 'Ácido Gástrico no treino requer atacante sem equipamento ou com Bomba de Fogo já revelada';end if;$new$);

 execute replace(direct_bomb,$old$e.catalog_attack_id='105' and exists($old$,$new$e.catalog_attack_id in('101','105') and exists($new$);
 execute replace(reflected_bomb,$old$r.catalog_attack_id in('105','106')$old$,$new$r.catalog_attack_id in('101','105','106')$new$);

 acid:=replace(acid,$old$ if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn$old$,$new$
 -- Recover an already paid Acid involving a prior Bomb even without a Duardin intent.
 select e.* into event_row from public.chaotic_preview_3x3_training_damage_events e
 join public.chaotic_preview_3x3_contact_intents c using(lobby_id,turn_no)
 where (e.lobby_id,e.turn_no,e.catalog_attack_id,e.attacker_id)=(p_lobby_id,p_expected_turn,'101',actor)
  and exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals b
   where b.lobby_id=e.lobby_id and b.turn_no<e.turn_no
    and ((b.owner_id,b.creature_slot,b.creature_instance_id)=(c.attacker_id,c.attacker_slot,c.attacker_creature_instance_id)
      or (b.owner_id,b.creature_slot,b.creature_instance_id)=(c.defender_id,c.defender_slot,c.defender_creature_instance_id)));
 if found then return event_row;end if;
 if m.status is distinct from 'active' or m.turn_no is distinct from p_expected_turn$new$);
 execute replace(acid,$old$
 if after_hp=0 or source_after_hp=0 then
  defeated_teams:=$old$,$new$
 if after_hp=0 or source_after_hp=0 then
  if after_hp=0 and dst.bomb_205_revealed_turn is not null and exists(
   select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0
  ) then
   if not chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row)
   then raise exception 'Nocaute do portador da Bomba sem recibo do Ácido Gástrico';end if;
   return event_row;
  end if;
  if source_after_hp=0 and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  defeated_teams:=$new$);
end;
$install$;
commit;
