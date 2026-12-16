-- Duardin: end-to-end fixture for isolated test DB only.
-- Prerequisites: base game schema and five staged Duardin SQL files installed.
-- Rolls back all synthetic users/rooms. NOT executed on production.
begin;
-- Force only the rollback scenario to fail at the final damage write, after
-- both HP transitions and the token debit would have been applied.
alter table public.chaotic_preview_3x3_training_damage_events
 add constraint duardin_test_final_write_failure check(attack_instance_id not in ('duardin-test-14','duardin-test-22'));
do $verify$
declare
 host uuid; guest uuid; room uuid;
 i int; t int:=1; slot int; instance text; err text; opts jsonb; choice text;
 target_hp integer; source_hp integer; expected_hp integer; expected_source integer;
 expected_tokens integer; leader_visible boolean; leader_tokens integer;
 dmg public.chaotic_preview_3x3_training_damage_events;
 replay public.chaotic_preview_3x3_training_damage_events;
 outcome public.chaotic_preview_3x3_training_outcomes;
 terminal boolean;
 expires_before timestamptz;
 fixture_owner uuid;
 protector_slot integer; protector_tokens integer; reflection_choice text;
 reflect_receipt jsonb;
 receipt jsonb;
begin
 if pg_catalog.to_regprocedure('chaotic_internal.settle_duardin_105(uuid,integer,integer)') is null then
   raise exception 'Install the staged pilot on an isolated test database first';end if;
 for scenario in 1..(case when to_regprocedure('public.chaotic_preview_duardin_105_decline(uuid,integer)') is null then 25 else 26 end) loop
  -- Each synthetic host may own only one active lobby.
  host:=gen_random_uuid(); guest:=gen_random_uuid();
  insert into auth.users(id,instance_id,role,aud,email,created_at,updated_at)
  values(host,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',host::text||'@example.invalid',now(),now()),
  (guest,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',guest::text||'@example.invalid',now(),now());
  room:=gen_random_uuid();i:=1;instance:='duardin-test-'||scenario;
  slot:=case when scenario in (1,4,5) then 5 else 4 end;
  target_hp:=case when scenario in (4,7,9,10,12,13,14,15,21,22) then 5 else 40 end;
  source_hp:=case when scenario in (6,10,11,13,14,16,18,21,22) then 10 else 30 end;
  leader_visible:=scenario<>5;
  leader_tokens:=case when scenario=8 then 0 else 2 end;
  choice:=case when scenario in (1,2,4,7,23,24,25) then 'duardin_proteger'
     when scenario in (3,6,9,10,11,12,13,14,16,17,18,19,20,21,22) then 'duardin_refletir' else null end;
  terminal:=scenario in (11,12,13,21);
  protector_slot:=case when scenario in (16,18,19,21,22) then 4 when scenario in (17,20) then 5 end;
  protector_tokens:=case when scenario=19 then 0 else 2 end;
  reflection_choice:=case when scenario in (16,17,21,22) then 'duardin_proteger' when scenario=18 then 'pass' end;
  expected_hp:=case when choice='duardin_proteger' then target_hp else greatest(0,target_hp-5) end;
  expected_source:=case when choice='duardin_refletir' and reflection_choice is distinct from 'duardin_proteger' then greatest(0,source_hp-10) else source_hp end;
  expected_tokens:=leader_tokens-case when choice='duardin_proteger' then 1 when choice='duardin_refletir' then 2 else 0 end;
  insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
   values(room,upper(left(replace(room::text,'-',''),12)),host,guest,'3x3','ready');
  insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,turn_no)
   values(room,host,guest,host,t);
  insert into public.chaotic_preview_3x3_allies
   (lobby_id,actor_id,position,deck_slot,creature_instance_id,creature_name,starting_tokens,remaining_tokens)
   select room,actor,pos,1,(case when actor=host then 'H' else 'G' end)||pos::text,
    case when (actor=guest and pos=4) or (actor=host and pos=protector_slot) then 'Duardin' when pos=4 then 'Johnes' when pos=5 then 'Promos' else 'Alakazaz' end,
    case when actor=host and pos=protector_slot then 2 else case pos when 4 then 2 when 5 then 3 else 5 end end,
    case when actor=guest and pos=4 then leader_tokens when actor=host and pos=protector_slot then protector_tokens when pos=4 then 2 when pos=5 then 3 else 5 end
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
   if to_regclass('chaotic_internal.duardin_combat_legacy_copies') is not null then
    -- The combat fixture creates known synthetic pre-receipt copies with
    -- controlled HP in each scenario. Register those exact copies as operator.
    insert into chaotic_internal.duardin_combat_legacy_copies(owner_id,creature_instance_id,dna)
    select g.user_id,c.card->>'id',chaotic_internal.normalize_duardin_combat_dna(c.card->'stats')
     from public.chaotic_game_nodes g
     cross join lateral chaotic_internal.duardin_album_entries(g.data) c
     where g.user_id=fixture_owner and g.node_path='album' and c.card->>'nome'='Duardin'
    on conflict(owner_id,creature_instance_id) do update set dna=excluded.dna;
   end if;
   insert into public.chaotic_preview_3x3_hp_wallets
    (lobby_id,actor_id,position,creature_instance_id,creature_name,hp_initial,hp_max,hp_remaining,initialized_turn,damage_events)
   select room,actor_id,position,creature_instance_id,creature_name,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when eliminated then 0 else hp end,1,
     case when eliminated or (creature_name='Duardin' and hp<15) then 1 else 0 end
   from (select a.*,case when actor_id=host and position=4 then source_hp
     when actor_id=guest and position=slot then target_hp else 40 end as hp,
     position<>4 and ((actor_id=host and scenario in (11,13)) or
                      (actor_id=guest and scenario in (12,13,15,21))) as eliminated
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
  if scenario=17 then
   update public.chaotic_preview_3x3_face_states
    set face_up=true,revealed_turn=t,reveal_reason='combat'
    where lobby_id=room and actor_id=host and position=protector_slot;
  end if;
  if (select face_up from public.chaotic_preview_3x3_face_states
      where lobby_id=room and actor_id=guest and position=4) is distinct from leader_visible
   then raise exception 'Duardin face state mismatch scenario %',scenario;end if;
  insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
   catalog_attack_id,attack_name,base_damage,attack_cost,
   attacker_slot,defender_id,defender_slot,defender_hp_before,
   defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(room,t,host,1,i,instance,'105','Vento Forte',5,1,4,guest,slot,target_hp,greatest(0,target_hp-5),least(target_hp,5),target_hp<=5);
  insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state,spent_turn,spent_reason)
  values(room,host,i,instance,i,'spent',t,'attack');
  insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid)
  values(room,t,host,instance,i,'105',1,10,true,9);
  insert into public.chaotic_preview_3x3_attack_spends
  (lobby_id,turn_no,actor_id,attack_deck_slot,card_slot,attack_instance_id,
   catalog_attack_id,training_attack_cost,points_before,points_after)
  values(room,t,host,1,i,instance,'105',1,10,9);
  insert into public.chaotic_preview_3x3_defense_windows
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,training_attack_cost,status,defender_passed_at)
  values(room,t,host,guest,4,slot,instance,1,'awaiting_defender',null);
  insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,attack_name,base_damage,
   fire_component,water_component,earth_component,air_component,
   special_resolution,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,instance,'105','Vento Forte',5,0,0,0,0,'none',source_hp,target_hp);
  insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,
   fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(room,t,host,guest,4,slot,'H4','G'||slot,case when protector_slot=4 then 'Duardin' else 'Johnes' end,
   case slot when 4 then 'Duardin' when 5 then 'Promos' else 'Alakazaz' end,
   case when protector_slot=4 then '["fogo","terra"]'::jsonb else '["terra"]'::jsonb end,
   case when slot=4 then '["fogo","terra"]'::jsonb else '[]'::jsonb end,false,false,false,false);
  insert into public.chaotic_preview_3x3_private_equipment_checks
  (lobby_id,turn_no,attacker_id,defender_id,defender_slot,
   defender_creature_instance_id,source_deck_slot,equipment_status)
  values(room,t,host,guest,slot,'G'||slot,1,'no_equipment_in_slot');

  if scenario=13 then
   insert into public.chaotic_preview_3x3_attack_hand
    (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
   values(room,host,2,'duardin-draw-loan',2,'loaned');
   insert into public.chaotic_preview_3x3_temporary_card_custody
    (lobby_id,source_actor_id,borrower_id,source_card_slot,source_attack_instance_id,
     catalog_attack_id,granted_turn,custody_state)
   values(room,host,guest,2,'duardin-draw-loan','105',t,'held');
  end if;

  -- Attacker must not query or reserve the defender's choice.
  err:=null;
  begin perform public.chaotic_preview_duardin_105_options(room,t);
  exception when others then get stacked diagnostics err=message_text;end;
  if err is null or position('Somente o defensor' in err)=0 then
    raise exception 'Attacker was not denied: %',err;end if;
  perform set_config('request.jwt.claim.sub',guest::text,true);
  if scenario in (23,25) then
   if scenario=23 then
    update public.chaotic_preview_3x3_creature_element_checks set attacker_creature_name='Promos'
     where lobby_id=room and turn_no=t;
   else
    delete from chaotic_internal.duardin_3x3_identity where lobby_id=room and actor_id=guest;
   end if;
   err:=null;
   begin perform public.chaotic_preview_duardin_105_options(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or (scenario=23 and err not like '%Combatentes do evento Duardin%')
    or (scenario=25 and err not like '%Snapshot validado%')
   then raise exception 'Invalid reaction opportunity scenario %: %',scenario,err;end if;
   if exists(select 1 from chaotic_internal.duardin_105_intents where lobby_id=room)
   then raise exception 'Invalid context created a reservation';end if;
   continue;
  end if;
  opts:=public.chaotic_preview_duardin_105_options(room,t);
  if (scenario in (5,8)) is distinct from (opts->>'supported'='false') then
    raise exception 'Availability mismatch scenario %: %',scenario,opts;end if;
  if scenario in (1,4) and coalesce(opts->'options','[]') @> '[{"id":"duardin_refletir"}]'::jsonb then
    raise exception 'Unsupported reflection offered scenario %',scenario;end if;
  if scenario=26 then
   err:=null;
   begin perform public.chaotic_pass_preview_3x3_defense(room,t);
   exception when raise_exception then err:=sqlerrm;end;
   if err is null or err not like 'Atualize o Chaotic GO%'
    or (select status from public.chaotic_preview_3x3_defense_windows where lobby_id=room and turn_no=t) is distinct from 'awaiting_defender'
    or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
   then raise exception 'Legacy pass skipped a valid reaction: %',err;end if;
   perform set_config('request.jwt.claim.sub',host::text,true);
   err:=null;
   begin perform public.chaotic_preview_duardin_105_decline(room,t);
   exception when raise_exception then err:=sqlerrm;end;
   if err is null or err not like 'Somente o defensor%' then raise exception 'Attacker declined for the defender';end if;
   perform set_config('request.jwt.claim.sub',guest::text,true);
   receipt:=public.chaotic_preview_duardin_105_decline(room,t);
   if receipt is distinct from jsonb_build_object('status','declined','turn_no',t)
    or public.chaotic_preview_duardin_105_decline(room,t) is distinct from receipt
    or (select count(*) from chaotic_internal.duardin_105_declines where lobby_id=room and turn_no=t)<>1
    or exists(select 1 from chaotic_internal.duardin_105_intents where lobby_id=room and turn_no=t)
   then raise exception 'Explicit decline did not preserve one refusal receipt';end if;
  elsif choice is not null then
   if not (opts->'options' @> jsonb_build_array(jsonb_build_object('id',choice))) then
    raise exception 'Missing eligible choice scenario %',scenario;end if;
   receipt:=public.chaotic_preview_duardin_105_choose(room,t,choice);
   if receipt->>'settled' is distinct from 'false' then raise exception 'Premature settlement';end if;
   if (select remaining_tokens from public.chaotic_preview_3x3_allies
     where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
   then raise exception 'Tokens charged at reservation';end if;
   err:=null;
   begin perform public.chaotic_preview_duardin_105_choose(room,t,choice);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null then raise exception 'Duplicate reservation accepted';end if;
  elsif opts->>'supported'='true' and to_regprocedure('public.chaotic_preview_duardin_105_decline(uuid,integer)') is not null then
   perform public.chaotic_preview_duardin_105_decline(room,t);
  else
   perform public.chaotic_pass_preview_3x3_defense(room,t);
  end if;
  if scenario=24 then
   update public.chaotic_preview_3x3_creature_element_checks set defender_base_elements='["fogo"]'::jsonb
    where lobby_id=room and turn_no=t;
   perform set_config('request.jwt.claim.sub',host::text,true);
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_base_105(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or err not like '%Combatentes do evento Duardin%'
    or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
   then raise exception 'Divergent combatant was settled: %',err;end if;
   continue;
  end if;
  if scenario>=16 and scenario<26 then
   err:=null;
   begin perform public.chaotic_preview_duardin_105_reflection(room,t,'duardin_proteger');
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null or position('Somente o atacante' in err)=0
    then raise exception 'Defender controlled the incoming reflection choice: %',err;end if;
  end if;
  perform set_config('request.jwt.claim.sub',host::text,true);
  if scenario>=16 and scenario<26 then
   opts:=public.chaotic_preview_duardin_105_reflection(room,t);
   if reflection_choice is not null then
    if opts->>'status' is distinct from 'awaiting_choice'
     or opts->>'target_slot' is distinct from '4' or opts->>'raw_damage' is distinct from '10'
     or opts->>'tokens' is distinct from protector_tokens::text
    then raise exception 'Reflection protection unavailable scenario %: %',scenario,opts;end if;
    err:=null;
    begin perform public.chaotic_apply_preview_3x3_training_base_105(room,t);
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or position('Escolha a reação' in err)=0
     then raise exception 'Unanswered protection choice allowed damage: %',err;end if;
    err:=null;
    begin perform public.chaotic_preview_duardin_105_reflection(room,t,'duardin_refletir');
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or position('Escolha inválida' in err)=0
     then raise exception 'Recursive reflection accepted: %',err;end if;
    if scenario=17 then
     err:=null;
     begin perform public.chaotic_preview_duardin_105_reflection(room,t+1,reflection_choice);
     exception when others then get stacked diagnostics err=message_text;end;
     if err is null or position('turno da reflexão' in err)=0
      then raise exception 'Wrong-turn reflection reservation accepted: %',err;end if;
     select expires_at into expires_before from public.chaotic_lobbies where id=room;
     update public.chaotic_lobbies set expires_at=statement_timestamp()-interval '1 second' where id=room;
     err:=null;
     begin perform public.chaotic_preview_duardin_105_reflection(room,t,reflection_choice);
     exception when others then get stacked diagnostics err=message_text;end;
     if err is null or position('Sala indisponível' in err)=0
      then raise exception 'Expired reflection reservation accepted: %',err;end if;
     update public.chaotic_lobbies set expires_at=expires_before where id=room;
    end if;
    reflect_receipt:=public.chaotic_preview_duardin_105_reflection(room,t,reflection_choice);
    if reflect_receipt->>'status' is distinct from 'chosen'
     or reflect_receipt->>'choice' is distinct from reflection_choice
     or public.chaotic_preview_duardin_105_reflection(room,t,reflection_choice) is distinct from reflect_receipt
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
          where lobby_id=room and actor_id=host and position=protector_slot) is distinct from protector_tokens
    then raise exception 'Invalid, duplicated or charged reflection reservation';end if;
    err:=null;
    begin perform public.chaotic_preview_duardin_105_reflection(room,t,
        case when reflection_choice='pass' then 'duardin_proteger' else 'pass' end);
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null then raise exception 'Conflicting replay overwrote reflection reservation';end if;
   elsif opts->>'status' is distinct from 'unavailable' then
    raise exception 'Ineligible protector offered scenario %: %',scenario,opts;
   end if;
  end if;
  if scenario in (14,22) then
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_base_105(room,t);
   exception when check_violation then get stacked diagnostics err=constraint_name;end;
   if err is distinct from 'duardin_test_final_write_failure'
    or exists(select 1 from chaotic_internal.duardin_105_reflections where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
    or (select state from chaotic_internal.duardin_105_intents where lobby_id=room and turn_no=t) is distinct from 'pending'
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from leader_tokens
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from source_hp
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=guest and position=slot) is distinct from target_hp
    or (scenario=22 and (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=host and position=protector_slot) is distinct from protector_tokens)
   then raise exception 'Partial damage or token settlement after forced failure: %',err;end if;
   continue;
  end if;
  dmg:=public.chaotic_apply_preview_3x3_training_base_105(room,t);
  if dmg.hp_before is distinct from target_hp or dmg.hp_after is distinct from expected_hp
   or dmg.damage_dealt is distinct from target_hp-expected_hp
   or dmg.duardin_prevented_damage is distinct from (case when choice='duardin_proteger' then 5 else 0 end)
   or dmg.optional_reveal_pending is distinct from (expected_hp<target_hp and not terminal)
  then raise exception 'Damage receipt mismatch scenario %',scenario;end if;
  if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
    where lobby_id=room and actor_id=host and position=4) is distinct from expected_source
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
    where lobby_id=room and actor_id=guest and position=slot) is distinct from expected_hp
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=room and actor_id=guest and position=4) is distinct from expected_tokens
   then raise exception 'HP/token settlement mismatch scenario %',scenario;end if;
  if choice is null then
   err:=null;
   begin perform public.chaotic_apply_preview_3x3_training_base_105(room,t);
   exception when others then get stacked diagnostics err=message_text;end;
   if err is null then raise exception 'Ordinary attack replay accepted';end if;
  else
   replay:=public.chaotic_apply_preview_3x3_training_base_105(room,t);
   if replay is distinct from dmg then raise exception 'Duardin replay receipt changed scenario %',scenario;end if;
   if (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=room and turn_no=t)<>1
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from expected_source
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=guest and position=slot) is distinct from expected_hp
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from expected_tokens
   then raise exception 'Duardin replay changed settlement scenario %',scenario;end if;
   for j in 1..2 loop
    perform set_config('request.jwt.claim.sub',case when j=1 then guest::text else gen_random_uuid()::text end,true);
    err:=null;
    begin perform public.chaotic_apply_preview_3x3_training_base_105(room,t);
    exception when others then get stacked diagnostics err=message_text;end;
    if err is null or position('Apenas o atacante' in err)=0 then
     raise exception 'Duardin replay disclosed to unauthorized actor: %',err;end if;
   end loop;
   perform set_config('request.jwt.claim.sub',host::text,true);
   if scenario=1 then
    update public.chaotic_match_turns
     set turn_no=t+1,last_player=host,current_player=guest
     where lobby_id=room;
    replay:=public.chaotic_apply_preview_3x3_training_base_105(room,t);
    if replay is distinct from dmg then raise exception 'Previous-turn Duardin receipt changed';end if;
   end if;
  end if;
  if protector_slot is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
      where lobby_id=room and actor_id=host and position=protector_slot)
   is distinct from (protector_tokens-case when reflection_choice='duardin_proteger' then 1 else 0 end)
   then raise exception 'Incorrect reflection protection debit scenario %',scenario;end if;
  if scenario>=16 and reflection_choice is not null
   and public.chaotic_preview_duardin_105_reflection(room,t,reflection_choice) is distinct from reflect_receipt
   then raise exception 'Reflection response was not replayable after settlement';end if;
  if choice='duardin_refletir' then
   if not exists(select 1 from chaotic_internal.duardin_105_reflections r
    join chaotic_internal.duardin_105_intents intent using(lobby_id,turn_no)
    where r.lobby_id=room and r.turn_no=t and r.hp_before=source_hp and r.hp_after=expected_source
     and r.prevented_damage=(case when reflection_choice='duardin_proteger' then 10 else 0 end)
     and r.damage_events_before=(case when protector_slot=4 and source_hp<15 then 1 else 0 end) and intent.state='settled'
     and intent.attacker_instance='H4' and intent.leader_instance='G4')
   then raise exception 'Missing or divergent reflection evidence scenario %',scenario;end if;
   if expected_source=0 then
    perform set_config('request.jwt.claim.sub',guest::text,true);
    if (select count(*) from public.chaotic_preview_duardin_105_knockouts(room)
        where turn_no=t and attacker_id=guest and defender_id=host and defender_slot=4
         and hp_before=source_hp and hp_after=0 and training_only and duardin_reflection)<>1
    then raise exception 'Member could not read reflected knockout scenario %',scenario;end if;
    perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
    if exists(select 1 from public.chaotic_preview_duardin_105_knockouts(room))
    then raise exception 'Reflected knockout disclosed outside the room';end if;
   end if;
  elsif exists(select 1 from chaotic_internal.duardin_105_reflections where lobby_id=room) then
   raise exception 'Unexpected reflection evidence scenario %',scenario;
  end if;
  select * into outcome from public.chaotic_preview_3x3_training_outcomes where lobby_id=room;
  if terminal or scenario=15 then
   if not found or outcome.decided_turn is distinct from t
    or outcome.winner_id is distinct from (case when scenario=11 then guest when scenario in (12,15,21) then host end)
    or outcome.defeated_id is distinct from (case when scenario=11 then host when scenario in (12,15,21) then guest end)
    or outcome.official_match_modified or outcome.official_match_ended
    or outcome.experience_awarded or outcome.currency_awarded
   then raise exception 'Invalid team outcome scenario %: %',scenario,outcome;end if;
   if terminal and (not dmg.effects_fully_resolved
    or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'finished'
    or (select resolution_status from public.chaotic_preview_3x3_attack_spends where lobby_id=room and turn_no=t)
        is distinct from 'training_base_damage_105_reveal_resolved')
   then raise exception 'Terminal settlement remained open scenario %',scenario;end if;
   if (select count(*) from public.chaotic_training_match_history where lobby_id=room)
    is distinct from (case when scenario=13 then 0::bigint else 1::bigint end)
   then raise exception 'Wrong decisive archive count scenario %',scenario;end if;
   if scenario=13 and (not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody
       where lobby_id=room and source_attack_instance_id='duardin-draw-loan'
        and custody_state='released' and released_turn=t)
    or not exists(select 1 from public.chaotic_preview_3x3_attack_hand
       where lobby_id=room and actor_id=host and attack_instance_id='duardin-draw-loan' and card_state='deck'))
   then raise exception 'Draw did not restore the outstanding loan';end if;
  elsif found then
   raise exception 'Premature team outcome scenario %',scenario;
  end if;
  if (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
   is distinct from (case when expected_hp=0 then 1::bigint else 0::bigint end)
  then raise exception 'Wrong knockout count scenario %',scenario;end if;
  if choice='duardin_proteger' then
    if (select resolution_status from public.chaotic_preview_3x3_attack_spends where lobby_id=room and turn_no=t)
     is distinct from 'training_base_damage_105_reveal_resolved' then raise exception 'Reveal not closed';end if;
  end if;
 end loop;
end $verify$;
rollback;
select case when to_regprocedure('public.chaotic_preview_duardin_105_decline(uuid,integer)') is null
 then 'PASS: twenty-five Duardin 105 pilot scenarios, fixtures rolled back'
 else 'PASS: twenty-six Duardin 105 scenarios, including the blocked legacy pass and explicit decline' end as result;
