-- The guest's album and deck come from the scanner and Workshop in Chromium.
-- The opponent's approved Duardin, board placement and wounds are fixture data.
create function pg_temp.set_team_starting_wounds()
returns trigger language plpgsql as $seed$
declare
 guest uuid:=current_setting('duardin_test.team_guest')::uuid;
 target_slot integer:=current_setting('duardin_test.team_target_slot')::integer;
 terminal boolean:=current_setting('duardin_test.team_terminal')::boolean;
begin
 if terminal or (new.actor_id=guest and new.position=target_slot) then
  new.hp_remaining:=case when new.actor_id<>guest and new.position=4 then 10
   when new.actor_id=guest and new.position=target_slot then case when terminal then 5 else 15 end
   else 0 end;
  new.damage_events:=1;
 end if;
 return new;
end;
$seed$;
create trigger test_team_starting_wounds before insert on public.chaotic_preview_3x3_hp_wallets
 for each row execute function pg_temp.set_team_starting_wounds();

create function pg_temp.prepare_team_vento(room uuid,host uuid,guest uuid,target_slot integer,terminal boolean)
returns void language plpgsql as $seed$
declare
 player uuid;
 source public.chaotic_preview_3x3_hp_wallets;
 target public.chaotic_preview_3x3_hp_wallets;
 attack_id constant text:='journey-vento';
begin
 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
  values(room,upper(right(room::text,12)),host,guest,'3x3','ready');
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform public.chaotic_start_match(room);
 perform set_config('duardin_test.team_guest',guest::text,true);
 perform set_config('duardin_test.team_target_slot',target_slot::text,true);
 perform set_config('duardin_test.team_terminal',terminal::text,true);
 foreach player in array array[host,guest] loop
  update public.chaotic_match_turns set current_player=player where lobby_id=room;
  perform set_config('request.jwt.claim.sub',player::text,true);
  perform public.chaotic_prepare_preview_3x3_allies(room,1,1);
  perform public.chaotic_prepare_preview_3x3_hp(room,1);
 end loop;

 update public.chaotic_match_turns set current_player=host where lobby_id=room;
 perform set_config('request.jwt.claim.sub',host::text,true);
 select * into strict source from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=room and actor_id=host and position=4;
 select * into strict target from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=room and actor_id=guest and position=target_slot;

 insert into public.chaotic_preview_3x3_board_positions(lobby_id,actor_id,formation_slot,creature_instance_id,hex_position)
  select room,a.actor_id,a.position,a.creature_instance_id,a.position from public.chaotic_preview_3x3_allies a
   where a.lobby_id=room;
 perform public.chaotic_open_preview_3x3_contact(room,1,4,target_slot);
 if target_slot=5 then
  -- Previously revealed leader eligible for the ally's damage window.
  update public.chaotic_preview_3x3_face_states set face_up=true,revealed_turn=1,reveal_reason='combat'
   where lobby_id=room and actor_id=guest and position=4;
 end if;

 insert into public.chaotic_preview_3x3_attack_wallets
  (lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards) values(room,host,1,1,1,3);
 insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state) values(room,host,1,attack_id,1,'hand');
 insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,catalog_attack_id,
   attack_name,base_damage,attack_cost,attacker_slot,defender_id,defender_slot,defender_hp_before,
   defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(room,1,host,1,1,attack_id,'105','Vento Forte',5,1,4,guest,target_slot,target.hp_remaining,
   target.hp_remaining-5,5,target.hp_remaining=5);
 insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid,hand_verified)
  values(room,1,host,attack_id,1,'105',1,3,true,2,true);
 perform public.chaotic_spend_preview_3x3_attack(room,1);
 perform public.chaotic_open_preview_3x3_defense_window(room,1);

 insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,attack_instance_id,catalog_attack_id,
   attack_name,base_damage,fire_component,water_component,earth_component,air_component,special_resolution,
   attacker_hp_at_contact,defender_hp_at_contact)
  values(room,1,host,guest,4,target_slot,attack_id,'105','Vento Forte',5,0,0,0,0,'none',source.hp_remaining,target.hp_remaining);
 insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,attacker_creature_instance_id,
   defender_creature_instance_id,attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,fire_base_match,water_base_match,earth_base_match,air_base_match)
  select room,1,host,guest,4,target_slot,source.creature_instance_id,target.creature_instance_id,
   source.creature_name,target.creature_name,a.creature_elements,d.creature_elements,false,false,false,false
   from public.chaotic_preview_card_reference a, public.chaotic_preview_card_reference d
   where a.kind='creature' and a.card_name=source.creature_name and d.kind='creature' and d.card_name=target.creature_name;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform public.chaotic_inspect_preview_3x3_private_defender_equipment(room,1);
end;
$seed$;

update public.chaotic_game_nodes set data=data||'[
 {"id":"team-duardin","nome":"Duardin","tipoCarta":"Criatura","tribo":"Azul","tipo":"Líder","stats":{"c":90,"p":55,"s":70,"v":40,"e":65}},
 {"id":"team-promos","nome":"Promos","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":45}},
 {"id":"team-alakazaz","nome":"Alakazaz","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":25}},
 {"id":"journey-vento","nome":"Vento Forte","tipoCarta":"Ataque","quantidade":1}
]'::jsonb where user_id=:'protect_host' and node_path='album';
insert into chaotic_internal.duardin_combat_legacy_copies(owner_id,creature_instance_id,dna)
 values(:'protect_host','team-duardin','{"c":90,"p":55,"s":70,"v":40,"e":65}');
insert into public.chaotic_game_nodes(user_id,node_path,data)
 values(:'protect_host','decks/3x3_1','{"criaturas":[null,null,null,"team-duardin","team-promos","team-alakazaz"],"ataques":["journey-vento"]}');

select pg_temp.prepare_team_vento(:'team_room',:'protect_host',:'owner',5,false);
select pg_temp.prepare_team_vento(:'team_reflect_room',:'protect_host',:'owner',4,true);
select pg_temp.prepare_team_vento(:'team_draw_room',:'protect_host',:'owner',4,true);
drop trigger test_team_starting_wounds on public.chaotic_preview_3x3_hp_wallets;
