-- Integration with synthetic match data in a disposable database only.
begin;
\if :{?acid_101_concurrency_fixture}
 select set_config('chaotic.test_101_concurrency','on',true);
 create table chaotic_internal.duardin_101_concurrency_fixture (
  lobby_id uuid primary key,host_id uuid not null,guest_id uuid not null
 );
\else
alter table public.chaotic_preview_3x3_training_damage_events
 add constraint duardin_test_101_final_write check(attack_instance_id<>'duardin-acid-7');
alter table public.chaotic_training_match_history
 add constraint duardin_test_101_terminal_archive check(lobby_id not in ('10100000-0000-4000-8000-000000000013'::uuid,'10100000-0000-4000-8000-000000000024'::uuid));
\endif
do $verify$
declare
 host uuid:=gen_random_uuid(); guest uuid:=gen_random_uuid(); room uuid;
 i integer:=1; t integer:=1; slot integer; instance text;
 target_hp integer; source_hp integer:=40; fixture_owner uuid;
 attacker_name text; attacker_elements jsonb; bonus integer;
 choice text; leader_tokens integer; leader_visible boolean:=true;
 expected_hp integer; expected_source integer; terminal boolean; draw boolean;
 host_protector_slot integer; reflect_choice text; reflect_receipt jsonb;
 concurrency_fixture boolean:=current_setting('chaotic.test_101_concurrency',true) is not distinct from 'on';
 outcome public.chaotic_preview_3x3_training_outcomes;
 opts jsonb; receipt jsonb; err text;
 dmg public.chaotic_preview_3x3_training_damage_events;
 replay public.chaotic_preview_3x3_training_damage_events;
begin
 insert into auth.users(id,instance_id,role,aud,email,created_at,updated_at)
 select id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',id::text||'@example.invalid',now(),now()
 from unnest(array[host,guest]) u(id);
 for scenario in 1..24 loop
  if concurrency_fixture and scenario<>18 then continue;end if;
  room:=case when scenario in (13,24) then ('10100000-0000-4000-8000-0000000000'||scenario)::uuid else gen_random_uuid() end;
  instance:='duardin-acid-'||scenario;
  terminal:=scenario in (11,12,13,18,21,22,24);
  draw:=scenario=18;
  host_protector_slot:=case when scenario in (19,21) then 4 when scenario=20 then 5 end;
  reflect_choice:=case when scenario in (19,20) then 'duardin_proteger' when scenario=21 then 'pass' end;
  source_hp:=case when scenario in (16,18,19,20,21,24) then 30 else 40 end;
  slot:=case when scenario=2 then 5 else 4 end;
  target_hp:=case when scenario=2 then 10 when scenario in (10,11,12,13,14,17,18,22) then 15 else 40 end;
  attacker_name:=case when host_protector_slot=4 then 'Duardin' when scenario in (2,11,17) then 'Alfel' when scenario in (4,5,9,15) then 'Johnes' else 'Lion' end;
  attacker_elements:=case attacker_name
   when 'Lion' then '["fogo","terra"]'::jsonb when 'Duardin' then '["fogo","terra"]'::jsonb when 'Alfel' then '["agua"]'::jsonb else '["terra"]'::jsonb end;
  bonus:=case when attacker_name='Johnes' then 0 else 5 end;
  choice:=case when scenario in (3,12,13) then 'pass'
   when scenario in (1,2,6,7,8,9,23) then 'duardin_proteger'
   when scenario in (15,16,17,18,19,20,21,22,24) then 'duardin_refletir' end;
  leader_tokens:=case when scenario=4 then 0 when scenario=23 then 1 else 2 end;
  expected_hp:=case when choice='duardin_proteger' then target_hp else greatest(0,target_hp-10-bonus) end;
  expected_source:=case when choice='duardin_refletir' and reflect_choice is distinct from 'duardin_proteger'
   then greatest(0,source_hp-2*(10+bonus)) else source_hp end;
  insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
   values(room,upper(right(replace(room::text,'-',''),12)),host,guest,'3x3','ready');
  insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,turn_no)
   values(room,host,guest,host,t);
  insert into public.chaotic_preview_3x3_allies
   (lobby_id,actor_id,position,deck_slot,creature_instance_id,creature_name,starting_tokens,remaining_tokens)
   select room,actor,pos,1,(case when actor=host then 'H' else 'G' end)||pos::text,
    case when actor=guest and pos=4 and scenario not in (5,10,11,14) then 'Duardin' when actor=host and pos=host_protector_slot then 'Duardin' when actor=host and pos=4 then attacker_name when pos=4 then 'Johnes' when pos=5 then 'Promos' else 'Alakazaz' end,
    case when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 else case pos when 4 then 2 when 5 then 3 else 5 end end,
    case when actor=guest and pos=4 then leader_tokens when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 when pos=4 then 2 when pos=5 then 3 else 5 end
   from (select x.actor,y.pos from (values(host),(guest)) x(actor) cross join (values(4),(5),(6)) y(pos)) q;
  for fixture_owner in select unnest(array[host,guest]) loop
   perform set_config('request.jwt.claim.sub',fixture_owner::text,true);
   update public.chaotic_match_turns set current_player=fixture_owner where lobby_id=room;
   delete from public.chaotic_game_nodes where user_id=fixture_owner
    and node_path in ('decks/3x3_slot_1','decks/3x3_1','album');
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,case when scenario=2 then 'decks/3x3_1' else 'decks/3x3_slot_1' end,
    jsonb_build_object('criaturas','[null,null,null]'::jsonb||jsonb_agg(creature_instance_id order by position))
   from public.chaotic_preview_3x3_allies where lobby_id=room and actor_id=fixture_owner;
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,'album',case when scenario=2 then jsonb_object_agg(creature_instance_id,entry)
                                    else jsonb_agg(entry) end
   from (
    select a.creature_instance_id,jsonb_build_object(
     'id',a.creature_instance_id,'tipoCarta','Criatura','nome',a.creature_name,
     'tribo','Azul',case when scenario=2 then 'tipoClasse' else 'tipo' end,
     case when a.creature_name='Duardin' then 'Lider' else 'Subordinado' end,
     'stats',jsonb_build_object('c','70','p','40','s','65','v','30','e',case
      when fixture_owner=host and position=4 then greatest(15,source_hp)
      when fixture_owner=guest and position=slot then greatest(15,target_hp) else 40 end)
    ) as entry
    from public.chaotic_preview_3x3_allies a where lobby_id=room and actor_id=fixture_owner
   ) cards;
   insert into public.chaotic_preview_3x3_hp_wallets
    (lobby_id,actor_id,position,creature_instance_id,creature_name,hp_initial,hp_max,hp_remaining,initialized_turn,damage_events)
   select room,actor_id,position,creature_instance_id,creature_name,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when fallen then 0 else hp end,1,
     case when fallen or (creature_name='Duardin' and hp<15) then 1 else 0 end
   from (select a.*,case when actor_id=host and position=4 then source_hp
     when actor_id=guest and position=slot then target_hp else 40 end as hp,
     ((scenario in (11,12,13,18,22) and actor_id=guest and position<>slot)
      or (scenario in (18,21,24) and actor_id=host and position<>4)) as fallen
     from public.chaotic_preview_3x3_allies a where lobby_id=room and actor_id=fixture_owner) h;
  end loop;
  update public.chaotic_match_turns set current_player=host where lobby_id=room;
  insert into public.chaotic_preview_3x3_board_positions
   (lobby_id,actor_id,formation_slot,creature_instance_id,hex_position)
   select room,actor_id,position,creature_instance_id,
     case when actor_id=guest and position=slot then 4
       when actor_id=guest and position=4 and slot=5 then 5
       when position=4 then 4 when position=5 then 5 else 1 end
   from public.chaotic_preview_3x3_allies where lobby_id=room;
  insert into public.chaotic_preview_3x3_attack_wallets
   (lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards)
   values(room,host,1,1,1,3);
  perform set_config('request.jwt.claim.sub',host::text,true);
  insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,'H4','G'||slot,4,4,source_hp,target_hp);
  -- Formation and contact triggers create the face states and reveal the
  -- combatants. An allied leader can separately have been revealed earlier.
  if leader_visible and slot<>4 then
   update public.chaotic_preview_3x3_face_states
    set face_up=true,revealed_turn=t,reveal_reason='combat'
    where lobby_id=room and actor_id=guest and position=4;
  end if;
  if host_protector_slot=5 then
   update public.chaotic_preview_3x3_face_states set face_up=true,revealed_turn=t,reveal_reason='combat'
    where lobby_id=room and actor_id=host and position=host_protector_slot;
  end if;
  insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
   catalog_attack_id,attack_name,base_damage,attack_cost,
   attacker_slot,defender_id,defender_slot,defender_hp_before,
   defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(room,t,host,1,i,instance,'101','Ácido Gástrico',10,3,4,guest,slot,target_hp,greatest(0,target_hp-10),least(target_hp,10),target_hp<=10);
  insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state,spent_turn,spent_reason)
  values(room,host,i,instance,i,'spent',t,'attack');
  insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid)
  values(room,t,host,instance,i,'101',3,10,true,7);
  insert into public.chaotic_preview_3x3_attack_spends
  (lobby_id,turn_no,actor_id,attack_deck_slot,card_slot,attack_instance_id,
   catalog_attack_id,training_attack_cost,points_before,points_after)
  values(room,t,host,1,i,instance,'101',3,10,7);
  insert into public.chaotic_preview_3x3_defense_windows
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,training_attack_cost,status,defender_passed_at)
  values(room,t,host,guest,4,slot,instance,3,'awaiting_defender',null);
  insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,attack_name,base_damage,
   fire_component,water_component,earth_component,air_component,
   special_resolution,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,instance,'101','Ácido Gástrico',10,5,5,0,0,'none',source_hp,target_hp);
  insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,
   fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(room,t,host,guest,4,slot,'H4','G'||slot,attacker_name,
   case when slot=5 then 'Promos' when scenario in (5,10,11,14) then 'Johnes' else 'Duardin' end,
   attacker_elements,case when slot=5 then '[]'::jsonb when scenario in (5,10,11,14) then '["terra"]'::jsonb
    else '["fogo","terra"]'::jsonb end,attacker_elements?'fogo',attacker_elements?'agua',false,false);
  insert into public.chaotic_preview_3x3_private_equipment_checks
  (lobby_id,turn_no,attacker_id,defender_id,defender_slot,
   defender_creature_instance_id,source_deck_slot,equipment_status)
  values(room,t,host,guest,slot,'G'||slot,1,'no_equipment_in_slot');

  err:=null;
  begin perform public.chaotic_preview_duardin_101_protection(room,t,'duardin_proteger');
  exception when others then get stacked diagnostics err=message_text;end;
  if err is null or err not like '%Somente o defensor%'
  then raise exception 'Attacker could respond to the defender choice: %',err;end if;
  perform set_config('request.jwt.claim.sub',guest::text,true);
  if scenario=6 then
   update public.chaotic_game_nodes set data=data||'{"equipamentos":[null,null,null,"fixture-gear",null,null]}'::jsonb
    where user_id=host and node_path='decks/3x3_slot_1';
   err:=null;
   begin perform public.chaotic_preview_duardin_101_protection(room,t,'duardin_proteger');
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or err not like '%atacante sem equipamento%'
    or exists(select 1 from chaotic_internal.duardin_101_intents where lobby_id=room)
   then raise exception 'Unsupported equipment reached reservation: %',err;end if;
   continue;
  end if;
  if scenario=1 and to_regprocedure('chaotic_internal.guard_duardin_owned_defense_choice()') is not null then
   err:=null;
   begin perform public.chaotic_pass_preview_3x3_defense(room,t);
   exception when raise_exception then err:=sqlerrm;end;
   if err is null or err not like 'Atualize o Chaotic GO%'
    or (select status from public.chaotic_preview_3x3_defense_windows where lobby_id=room and turn_no=t) is distinct from 'awaiting_defender'
    or exists(select 1 from chaotic_internal.duardin_101_intents where lobby_id=room)
   then raise exception 'Legacy pass skipped the Ácido Gástrico choice: %',err;end if;
  end if;
  opts:=public.chaotic_preview_duardin_101_protection(room,t);
  if choice is null then
   if opts->>'status' is distinct from 'unavailable'
   then raise exception 'An ineligible leader offered protection: %',opts;end if;
   perform public.chaotic_pass_preview_3x3_defense(room,t);
  else
   if opts->>'status' is distinct from 'awaiting_choice'
    or opts->>'raw_damage' is distinct from (10+bonus)::text
    or opts->>'target_slot' is distinct from slot::text
   then raise exception 'Wrong original elemental damage or target scenario %: %',scenario,opts;end if;
   if scenario in (2,23) then
    if opts->>'reflect_available' is distinct from 'false'
    then raise exception 'Ineligible direct reflection was offered: %',opts;end if;
    err:=null;
    begin perform public.chaotic_preview_duardin_101_protection(room,t,'duardin_refletir');
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or err not like '%Contra-ataque 101 indisponível%'
    then raise exception 'Ineligible direct reflection was reserved: %',err;end if;
   elsif choice='duardin_refletir' and opts->>'reflect_available' is distinct from 'true' then
    raise exception 'Eligible 101 reflection was not offered: %',opts;
   end if;
   receipt:=public.chaotic_preview_duardin_101_protection(room,t,choice);
   if receipt->>'choice' is distinct from choice
    or receipt is distinct from public.chaotic_preview_duardin_101_protection(room,t,choice)
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
   then raise exception 'Reservation charged a token or changed on replay';end if;
   err:=null;
   begin perform public.chaotic_preview_duardin_101_protection(room,t,
      case when choice='pass' then 'duardin_proteger' else 'pass' end);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null then raise exception 'Reservation could be overwritten';end if;
  end if;
  if choice='duardin_refletir' then
   err:=null;
   begin perform public.chaotic_preview_duardin_101_reflection(room,t,'duardin_proteger');
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or err not like '%Somente o atacante%'
   then raise exception 'Defender answered the other side of reflection: %',err;end if;
  end if;
  perform set_config('request.jwt.claim.sub',host::text,true);
  if choice='duardin_refletir' then
   opts:=public.chaotic_preview_duardin_101_reflection(room,t);
   if reflect_choice is not null then
    if opts->>'status' is distinct from 'awaiting_choice'
     or opts->>'raw_damage' is distinct from (2*(10+bonus))::text
     or opts->>'target_slot' is distinct from '4'
    then raise exception 'Wrong reflected damage or target: %',opts;end if;
    err:=null;
    begin perform public.chaotic_apply_preview_3x3_training_acid_101(room,t);
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or err not like '%Escolha a reação%'
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
    then raise exception 'Unanswered reflection was settled: %',err;end if;
    err:=null;
    begin perform public.chaotic_preview_duardin_101_reflection(room,t,'duardin_refletir');
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or err not like '%Escolha inválida%'
    then raise exception 'Reflection was allowed to recurse';end if;
    reflect_receipt:=public.chaotic_preview_duardin_101_reflection(room,t,reflect_choice);
    if reflect_receipt->>'choice' is distinct from reflect_choice
     or reflect_receipt is distinct from public.chaotic_preview_duardin_101_reflection(room,t,reflect_choice)
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=host and position=host_protector_slot) is distinct from 2
    then raise exception 'Response to reflection charged before settlement or was not idempotent';end if;
   elsif opts->>'status' is distinct from 'unavailable' then
    raise exception 'Reflection response offered without an eligible protector: %',opts;
   end if;
  end if;
  if concurrency_fixture then
   insert into chaotic_internal.duardin_101_concurrency_fixture values(room,host,guest);
   continue;
  end if;
  if scenario=14 then
   -- Exercise the trigger with a synthetic transition before the settlement
   -- RPC has written its evidence. The ordinary RPC must still work after it.
   err:=null;
   begin
    update public.chaotic_preview_3x3_hp_wallets
     set hp_remaining=0,damage_events=damage_events+1
     where lobby_id=room and actor_id=guest and position=slot;
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or err not like '%sem recibo de dano validado%'
    or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
   then raise exception 'Missing evidence reached knockout: %',err;end if;
  end if;
  if scenario=8 then
   update public.chaotic_preview_3x3_creature_element_checks set fire_base_match=false
    where lobby_id=room and turn_no=t;
  end if;
  if scenario in (7,8,13,24) then
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_acid_101(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or (scenario=7 and err not like '%duardin_test_101_final_write%')
    or (scenario=8 and err not like '%componentes elementais inconsistente%')
    or (scenario in (13,24) and err not like '%duardin_test_101_terminal_archive%')
    or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=room and training_damage_applied)
    or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'active'
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=guest and position=slot) is distinct from target_hp
    or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
    or exists(select 1 from chaotic_internal.duardin_101_reflections where lobby_id=room)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from source_hp
    or exists(select 1 from chaotic_internal.duardin_101_intents where lobby_id=room and settled)
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
   then raise exception 'Failed settlement did not preserve state scenario %: %',scenario,err;end if;
   continue;
  end if;
  dmg:=public.chaotic_apply_preview_3x3_training_acid_101(room,t);
  if dmg.catalog_attack_id is distinct from '101' or dmg.elemental_bonus_damage is distinct from bonus
   or dmg.hp_after is distinct from expected_hp
   or dmg.duardin_prevented_damage is distinct from (case when choice='duardin_proteger' then 10+bonus else 0 end)
   or not dmg.effects_fully_resolved or dmg.optional_reveal_pending
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=room and actor_id=guest and position=slot) is distinct from dmg.hp_after
   or (select damage_events from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=room and actor_id=guest and position=slot) is distinct from (case when choice='duardin_proteger' then 0 else 1 end)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
       where lobby_id=room and actor_id=guest and position=4)
      is distinct from (leader_tokens-case when choice='duardin_proteger' then 1 when choice='duardin_refletir' then 2 else 0 end)
  then raise exception 'Wrong damage or debit scenario %: %',scenario,dmg;end if;
  if (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
     is distinct from (case when expected_hp=0 then 1::bigint else 0::bigint end)
   or (expected_hp=0 and not exists(select 1 from public.chaotic_preview_3x3_training_knockouts
       where lobby_id=room and turn_no=t and attacker_id=host and defender_id=guest
        and defender_slot=slot and attack_instance_id=instance and catalog_attack_id='101'
        and hp_before=target_hp and hp_after=0 and training_only))
  then raise exception 'Wrong 101 knockout scenario %',scenario;end if;
  if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=room and actor_id=host and position=4) is distinct from expected_source
   or (select damage_events from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=room and actor_id=host and position=4)
      is distinct from (case when expected_source=source_hp then 0 else 1 end)
  then raise exception 'Reflected damage incorrect scenario %',scenario;end if;
  if choice='duardin_refletir' then
   if not exists(select 1 from chaotic_internal.duardin_101_reflections r
       where r.lobby_id=room and r.turn_no=t and r.raw_damage=10+bonus
        and r.hp_before=source_hp and r.hp_after=expected_source
        and r.prevented_damage=(case when reflect_choice='duardin_proteger' then 2*(10+bonus) else 0 end))
    or (select count(*) from public.chaotic_preview_duardin_105_knockouts(room)
        where catalog_attack_id='101' and attacker_id=guest and defender_id=host
         and defender_slot=4 and duardin_reflection)
       is distinct from (case when expected_source=0 then 1::bigint else 0::bigint end)
   then raise exception 'Missing or divergent reflection proof scenario %',scenario;end if;
   if host_protector_slot is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
      where lobby_id=room and actor_id=host and position=host_protector_slot)
      is distinct from (case when reflect_choice='duardin_proteger' then 1 else 2 end)
   then raise exception 'Wrong defense against reflection debit';end if;
   if reflect_choice is not null and
    public.chaotic_preview_duardin_101_reflection(room,t,reflect_choice) is distinct from reflect_receipt
   then raise exception 'Reflection protection receipt was lost after settlement';end if;
  elsif exists(select 1 from chaotic_internal.duardin_101_reflections where lobby_id=room) then
   raise exception 'Reflection was applied without an explicit choice';
  end if;
  select * into outcome from public.chaotic_preview_3x3_training_outcomes where lobby_id=room;
  if terminal then
   if not found
    or outcome.winner_id is distinct from (case when draw then null when scenario=21 then guest else host end)
    or outcome.defeated_id is distinct from (case when draw then null when scenario=21 then host else guest end)
    or outcome.duardin_reflection is distinct from (choice is not distinct from 'duardin_refletir')
    or outcome.decided_turn is distinct from t or outcome.official_match_ended
    or outcome.official_match_modified or outcome.experience_awarded or outcome.currency_awarded
    or (select count(*) from public.chaotic_training_match_history where lobby_id=room)
      is distinct from (case when draw then 0::bigint else 1::bigint end)
    or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'finished'
   then raise exception 'Invalid terminal 101 result scenario %: %',scenario,outcome;end if;
  elsif found then raise exception 'Unexpected terminal result scenario %',scenario;
  end if;
  if choice is not null then
   replay:=public.chaotic_apply_preview_3x3_training_acid_101(room,t);
   if replay is distinct from dmg
   then raise exception 'Replay changed the settled receipt';end if;
   perform set_config('request.jwt.claim.sub',guest::text,true);
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_acid_101(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or err not like '%Apenas o atacante%'
   then raise exception 'Defender replayed attacker receipt';end if;
  else
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_acid_101(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or (not terminal and err not like '%antirreplay%')
    or (terminal and err not like '%Apenas o atacante%')
   then raise exception 'Ordinary 101 replay behavior changed';end if;
  end if;
 end loop;
end $verify$;
\if :{?acid_101_concurrency_fixture}
commit;
\else
rollback;
select 'PASS: twenty-four Duardin Acid 101 reaction and knockout scenarios, fixtures rolled back' as result;
\endif
