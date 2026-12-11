-- Staging only. Install after duardin-3x3-bomb-205-blast.sql.
begin;

create function chaotic_internal.preview_duardin_3x3_bomb_205_reservation(
 m public.chaotic_match_turns,p_defender uuid
) returns jsonb language sql stable set search_path=''
as $fn$
 select jsonb_build_object('status',case when b.turn_no is null then 'awaiting_reservation' else 'reserved' end,
  'turn_no',w.turn_no,'equipment_instance_id',e.equipment_instance_id,'hp_bonus',5,'training_only',true)
 from public.chaotic_preview_3x3_defense_windows w
 join public.chaotic_lobbies l on l.id=w.lobby_id and l.status='ready' and l.expires_at>now()
 join public.chaotic_preview_3x3_attack_spends s using(lobby_id,turn_no)
 join public.chaotic_preview_3x3_private_equipment_checks e using(lobby_id,turn_no)
 join public.chaotic_preview_3x3_hp_wallets h on (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)
  =(e.lobby_id,e.defender_id,e.defender_slot,e.defender_creature_instance_id)
 left join chaotic_internal.duardin_3x3_bomb_205_reservations b
  on (b.lobby_id,b.turn_no,b.owner_id,b.creature_slot,b.creature_instance_id,b.equipment_instance_id,b.attack_instance_id)
    =(w.lobby_id,w.turn_no,w.defender_id,w.defender_slot,h.creature_instance_id,e.equipment_instance_id,w.attack_instance_id)
 where (w.lobby_id,w.turn_no,w.attacker_id)=(m.lobby_id,m.turn_no,m.current_player)
  and w.defender_id=p_defender and w.defender_id<>w.attacker_id
  and m.status='active' and (w.status='awaiting_defender' or b.turn_no is not null)
  and s.catalog_attack_id='106' and s.training_attack_cost=3
  and s.actor_id=w.attacker_id and s.attack_instance_id=w.attack_instance_id
  and s.training_points_paid and s.training_card_spent and not s.training_damage_applied and not s.official_match_modified
  and (e.defender_id,e.defender_slot,e.attacker_id)=(w.defender_id,w.defender_slot,w.attacker_id)
  and e.catalog_equipment_id='205' and e.equipment_status='owned_original_equipment_in_slot'
  and e.equipment_instance_id is not null and h.hp_remaining>0 and h.bomb_205_revealed_turn is null
$fn$;
revoke all on function chaotic_internal.preview_duardin_3x3_bomb_205_reservation(public.chaotic_match_turns,uuid)
 from public,anon,authenticated;

do $install$
declare
 reader text:=pg_get_functiondef('public.chaotic_get_preview_3x3_bomb_205(uuid)'::regprocedure);
begin
 if md5(reader) is distinct from 'b95e71ea8b0ea52089b21707a2e9c343'
 then raise exception 'O RPC da Bomba mudou; revise a recuperação do DROME';end if;
 execute replace(reader,$old$
 if not found or (m.status<>'active' and b.resolution_choice is null) then return null;end if;$old$,$new$
 if not found then return chaotic_internal.preview_duardin_3x3_bomb_205_reservation(m,actor);end if;
 if m.status<>'active' and b.resolution_choice is null then return null;end if;$new$);
end;
$install$;
commit;
