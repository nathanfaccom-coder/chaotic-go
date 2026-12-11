-- Staging only. Install after the revealed Bomb and original 108/109/115 RPCs.
begin;

do $install$
declare
 attack record;
 original text;
begin
 for attack in select * from (values
  ('108','chaotic_apply_preview_3x3_training_speed_108','99bb0f3abe36c79b75ce3210e2860ef7'),
  ('109','chaotic_apply_preview_3x3_training_tornado_109','0d374683dbf4db2a7e5d7690b70ac715'),
  ('115','chaotic_apply_preview_3x3_training_sopro_115','f75a07c8b0690d7e0771b9d0ed71c77b')
 ) definitions(id,rpc,expected) loop
  original:=pg_get_functiondef(format('public.%I(uuid,integer)',attack.rpc)::regprocedure);
  if md5(original) is distinct from attack.expected
  then raise exception 'A liquidação original do ataque % mudou; revise a integração',attack.id;end if;

  -- A settled receipt is scoped to the original attacker and exact attack.
  -- Keep the match lock across the lookup and all private hand mutations.
  original:=replace(original,$old$ if not found or m.status<>'active' or m.turn_no<>p_expected_turn
   or m.current_player is distinct from actor
   or actor not in(m.host_id,m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;$old$,
  format($new$ if not found or actor not in(m.host_id,m.guest_id)
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;
 select * into event_row from public.chaotic_preview_3x3_training_damage_events e
 where e.lobby_id=p_lobby_id and e.turn_no=p_expected_turn and e.attacker_id=actor and e.catalog_attack_id=%L;
 if found then return event_row;end if;
 if m.status<>'active' or m.turn_no<>p_expected_turn or m.current_player is distinct from actor
 then raise exception 'Apenas o atacante no turno ativo aplica dano de treino';end if;$new$,attack.id));
  original:=replace(original,$old$
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,'');
  execute replace(original,$old$ then raise exception 'HP alterado ou criatura diferente do contato';end if;$old$,
  $new$ then raise exception 'HP alterado ou criatura diferente do contato';end if;
 if (gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null
  or hp_def.bomb_205_revealed_turn is not null)
  and not (chaotic_internal.vento_105_has_revealed_bomb(gear)
   and chaotic_internal.duardin_3x3_revealed_bomb_matches_deck(hp_def,p_expected_turn,gear.equipment_instance_id))
 then raise exception 'Resolva a defesa: somente defensor SEM equipamento ou com Bomba de Fogo já revelada é elegível';end if;$new$);
 end loop;
end;
$install$;
commit;
