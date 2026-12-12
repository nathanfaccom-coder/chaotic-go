-- Run only against the isolated 3x3 training schema and staged resolvers.
begin;

create function pg_temp.seed_duardin_sonar_110(
 room uuid,host uuid,guest uuid,slot integer default 4,
 target_hp integer default 50,source_hp integer default 50,
 leader_tokens integer default 2,host_protector_slot integer default null,
 defender_terminal boolean default false,attacker_terminal boolean default false,
 defender_has_duardin boolean default true,defender_visible boolean default true,
 source_element text default 'terra',target_rex boolean default false
) returns void language plpgsql as $seed$
declare
 t constant integer:=1;
 i constant integer:=1;
 instance constant text:='duardin-sonar-110';
 fixture_owner uuid;
 attacker_name text:=case when host_protector_slot=4 then 'Duardin' when source_element='terra' then 'Johnes'
                     when source_element='ar' then 'Rex' else 'Alfel' end;
 attacker_elements jsonb:=case when host_protector_slot=4 then '["fogo","terra"]'::jsonb when source_element='terra' then '["terra"]'::jsonb
                         when source_element='ar' then '["ar"]'::jsonb else '["agua"]'::jsonb end;
begin
 insert into auth.users(id,instance_id,role,aud,email,created_at,updated_at)
 select id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',id::text||'@example.invalid',now(),now()
 from unnest(array[host,guest]) u(id);
  insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
   values(room,upper(right(replace(room::text,'-',''),12)),host,guest,'3x3','ready');
  insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,turn_no)
   values(room,host,guest,host,t);
  insert into public.chaotic_preview_3x3_allies
   (lobby_id,actor_id,position,deck_slot,creature_instance_id,creature_name,starting_tokens,remaining_tokens)
   select room,actor,pos,1,(case when actor=host then 'H' else 'G' end)||pos::text,
    case when actor=guest and pos=slot and target_rex then 'Rex'
      when actor=guest and pos=4 and defender_has_duardin then 'Duardin' when actor=host and pos=host_protector_slot then 'Duardin' when actor=host and pos=4 then attacker_name when pos=4 then 'Johnes' when pos=5 then 'Promos' else 'Alakazaz' end,
    case when actor=guest and pos=slot and target_rex then 2
      when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Alfel' then 1 else case pos when 4 then 2 when 5 then 3 else 5 end end,
    case when actor=guest and pos=slot and target_rex then 2 when actor=guest and pos=4 then leader_tokens when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Alfel' then 1 when pos=4 then 2 when pos=5 then 3 else 5 end
   from (select x.actor,y.pos from (values(host),(guest)) x(actor) cross join (values(4),(5),(6)) y(pos)) q;
  for fixture_owner in select unnest(array[host,guest]) loop
   perform set_config('request.jwt.claim.sub',fixture_owner::text,true);
   update public.chaotic_match_turns set current_player=fixture_owner where lobby_id=room;
   delete from public.chaotic_game_nodes where user_id=fixture_owner
    and node_path in ('decks/3x3_slot_1','decks/3x3_1','album');
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,'decks/3x3_slot_1',
    jsonb_build_object('criaturas','[null,null,null]'::jsonb||jsonb_agg(creature_instance_id order by position))
   from public.chaotic_preview_3x3_allies where lobby_id=room and actor_id=fixture_owner;
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,'album',jsonb_agg(entry)
   from (
    select a.creature_instance_id,jsonb_build_object(
     'id',a.creature_instance_id,'tipoCarta','Criatura','nome',a.creature_name,
     'tribo','Azul','tipo',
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
     ((defender_terminal and actor_id=guest and position<>slot)
      or (attacker_terminal and actor_id=host and position<>4)) as fallen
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
  if slot<>4 and defender_visible then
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
  values(room,t,host,1,i,instance,'110','SONAR',0,2,4,guest,slot,target_hp,target_hp,0,false);
  insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state,spent_turn,spent_reason)
  values(room,host,i,instance,i,'spent',t,'attack');
  insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid)
  values(room,t,host,instance,i,'110',2,10,true,8);
  insert into public.chaotic_preview_3x3_attack_spends
  (lobby_id,turn_no,actor_id,attack_deck_slot,card_slot,attack_instance_id,
   catalog_attack_id,training_attack_cost,points_before,points_after)
  values(room,t,host,1,i,instance,'110',2,10,8);
  insert into public.chaotic_preview_3x3_defense_windows
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,training_attack_cost,status,defender_passed_at)
  values(room,t,host,guest,4,slot,instance,2,'awaiting_defender',null);
  insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,attack_name,base_damage,
   fire_component,water_component,earth_component,air_component,
   special_resolution,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,instance,'110','SONAR',0,0,0,10,10,'none',source_hp,target_hp);
  insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,
   fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(room,t,host,guest,4,slot,'H4','G'||slot,attacker_name,
   case when target_rex then 'Rex' when slot=5 then 'Promos' when not defender_has_duardin then 'Johnes' else 'Duardin' end,
   attacker_elements,case when target_rex then '["ar"]'::jsonb when slot=5 then '[]'::jsonb when not defender_has_duardin then '["terra"]'::jsonb
    else '["fogo","terra"]'::jsonb end,false,false,attacker_elements?'terra',attacker_elements?'ar');
  insert into public.chaotic_preview_3x3_private_equipment_checks
  (lobby_id,turn_no,attacker_id,defender_id,defender_slot,
   defender_creature_instance_id,source_deck_slot,equipment_status)
  values(room,t,host,guest,slot,'G'||slot,1,'no_equipment_in_slot');

  insert into public.chaotic_preview_3x3_attack_hand
   (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
  values(room,host,2,'sonar-search-105',2,'deck'),(room,host,3,'sonar-search-101',3,'deck');
  update public.chaotic_game_nodes set data=data||
   '{"ataques":["duardin-sonar-110","sonar-search-105","sonar-search-101"]}'::jsonb
   where user_id=host and node_path='decks/3x3_slot_1';
  update public.chaotic_game_nodes set data=data||'[
    {"id":"duardin-sonar-110","tipoCarta":"Ataque","nome":"SONAR"},
    {"id":"sonar-search-105","tipoCarta":"Ataque","nome":"Vento Forte"},
    {"id":"sonar-search-101","tipoCarta":"Ataque","nome":"Ácido Gástrico"}
   ]'::jsonb where user_id=host and node_path='album';
end;
$seed$;

\if :{?sonar_110_concurrency}
select pg_temp.seed_duardin_sonar_110(:'lobby',:'host',:'guest',
 target_hp=>10,source_hp=>10,defender_terminal=>true,attacker_terminal=>true);
commit;
\else

create function pg_temp.expect_110_error(statement text,message text)
returns void language plpgsql as $check$
begin
 begin execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',message,statement;
end;
$check$;

create function pg_temp.assert_sonar_110_search(room uuid,host uuid,guest uuid)
returns void language plpgsql as $search$
declare
 choices jsonb;
 result jsonb;
begin
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform pg_temp.expect_110_error(
  format('select public.chaotic_resolve_preview_3x3_sonar_search(%L,1,null,true)',room),'Somente o atacante');
 perform set_config('request.jwt.claim.sub',host::text,true);
 choices:=public.chaotic_resolve_preview_3x3_sonar_search(room,1,null,true);
 if jsonb_array_length(choices->'choices') is distinct from 1
   or choices->'choices'->0->>'catalog_attack_id' is distinct from '105'
   or choices->'choices'->0->>'attack_cost' is distinct from '1'
   or choices->'choices'->0->>'card_slot' is distinct from '2'
   or choices->>'hand_count' is distinct from '0'
 then raise exception 'Invalid private choices after SONAR: %',choices;end if;
 perform pg_temp.expect_110_error(
  format('select public.chaotic_resolve_preview_3x3_sonar_search(%L,1,3,false)',room),'custo até 1');
 result:=public.chaotic_resolve_preview_3x3_sonar_search(room,1,2,false);
 if result->>'search_succeeded' is distinct from 'true'
   or result->>'original_card_consumed' is distinct from 'false'
   or (select card_state from public.chaotic_preview_3x3_attack_hand
        where lobby_id=room and actor_id=host and card_slot=2) is distinct from 'hand'
   or (select card_state from public.chaotic_preview_3x3_attack_hand
        where lobby_id=room and actor_id=host and card_slot=3) is distinct from 'deck'
 then raise exception 'Search did not move exactly one eligible private training card: %',result;end if;
 perform pg_temp.expect_110_error(
  format('select public.chaotic_resolve_preview_3x3_sonar_search(%L,1,2,false)',room),'resolver o dano de treino primeiro');
 if (select count(*) from public.chaotic_preview_3x3_sonar_search_events where lobby_id=room)<>1
 then raise exception 'Private search replay created a duplicate';end if;
end;
$search$;

create table pg_temp.sonar_search_privacy_fixture(room uuid,host uuid,guest uuid);

do $test$
declare
 s record;
 room uuid;
 host uuid;
 guest uuid;
 offer jsonb;
 expected integer;
 immunity integer;
 damage public.chaotic_preview_3x3_training_damage_events;
 replay public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  (4,'terra',false,'duardin_proteger'),
  (4,'ar',false,'duardin_proteger'),
  (5,'terra',false,'duardin_proteger'),
  (5,'terra',true,null),
  (5,'ar',true,null),
  (4,'none',false,null),
  (4,'terra',false,'pass')
 ) as cases(slot,source_element,rex,choice)
 loop
  room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();
  expected:=case when s.source_element='none' or s.rex then 0 else 10 end;
  immunity:=case when s.rex then 10 else 0 end;
  perform pg_temp.seed_duardin_sonar_110(room,host,guest,s.slot,source_element=>s.source_element,target_rex=>s.rex);
  perform pg_temp.expect_110_error(
   format('select public.chaotic_resolve_preview_3x3_sonar_search(%L,1,null,true)',room),'resolver o dano de treino primeiro');
  perform pg_temp.expect_110_error(
   format('select public.chaotic_preview_duardin_110_protection(%L,1)',room),'Somente o defensor');
  perform set_config('request.jwt.claim.sub',guest::text,true);
  if expected>0 and to_regprocedure('chaotic_internal.guard_duardin_owned_defense_choice()') is not null then
   perform pg_temp.expect_110_error(
    format('select public.chaotic_pass_preview_3x3_defense(%L,1)',room),'Atualize o Chaotic GO');
  end if;
  offer:=public.chaotic_preview_duardin_110_protection(room,1);
  if expected=0 then
   if offer->>'status' is distinct from 'unavailable'
    or exists(select 1 from chaotic_internal.duardin_110_intents where lobby_id=room)
   then raise exception 'Zero damage offered protection: %',offer;end if;
   perform pg_temp.expect_110_error(format(
    'select public.chaotic_preview_duardin_110_protection(%L,1,%L)',room,'duardin_proteger'),'indisponível');
   perform public.chaotic_pass_preview_3x3_defense(room,1);
  else
   if offer->>'raw_damage' is distinct from expected::text
    or offer->>'reflect_available' is distinct from (s.slot=4)::text
   then raise exception 'Incorrect Earth/Air offer: %',offer;end if;
   if s.slot=5 then
    perform pg_temp.expect_110_error(format(
     'select public.chaotic_preview_duardin_110_protection(%L,1,%L)',room,'duardin_refletir'),'indisponível');
   end if;
   perform public.chaotic_preview_duardin_110_protection(room,1,s.choice);
   if public.chaotic_preview_duardin_110_protection(room,1)->>'choice' is distinct from s.choice
   then raise exception 'Could not recover SONAR reaction';end if;
  end if;

  perform set_config('request.jwt.claim.sub',host::text,true);
  damage:=public.chaotic_apply_preview_3x3_training_sonar_110(room,1);
  replay:=public.chaotic_apply_preview_3x3_training_sonar_110(room,1);
  if damage is distinct from replay
   or damage.elemental_bonus_damage is distinct from expected
   or damage.immunity_prevented_damage is distinct from immunity
   or damage.duardin_prevented_damage is distinct from
      (case when s.choice='duardin_proteger' then expected else 0 end)
   or damage.hp_after is distinct from 50-expected+damage.duardin_prevented_damage
   or damage.effects_fully_resolved
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
       where lobby_id=room and actor_id=guest and position=4)
          is distinct from (case when s.choice='duardin_proteger' then 1 else 2 end)
   or (select damage_events from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=room and actor_id=guest and position=s.slot)
          is distinct from (damage.damage_dealt>0)::integer
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
  then raise exception 'Incorrect SONAR damage, immunity, reaction or replay in %: %',s,row_to_json(damage);end if;
  perform pg_temp.assert_sonar_110_search(room,host,guest);
  replay:=public.chaotic_apply_preview_3x3_training_sonar_110(room,1);
  if replay.damage_dealt is distinct from damage.damage_dealt or replay.hp_after is distinct from damage.hp_after
   or not replay.effects_fully_resolved
  then raise exception 'Completing search changed the damage receipt';end if;
  insert into pg_temp.sonar_search_privacy_fixture values(room,host,guest);
 end loop;
end;
$test$;

create function pg_temp.reject_sonar_110_archive()
returns trigger language plpgsql as $fail$
begin
 if current_setting('duardin.test_reject_110_archive',true)='on' then
  raise exception 'Falha sintética ao arquivar o 110';
 end if;
 return new;
end;
$fail$;
create trigger test_reject_sonar_110_archive before insert on public.chaotic_training_match_history
 for each row execute function pg_temp.reject_sonar_110_archive();

do $test$
declare
 s record;
 room uuid;
 host uuid;
 guest uuid;
 response text;
 options jsonb;
 damage public.chaotic_preview_3x3_training_damage_events;
 receipt public.chaotic_preview_3x3_training_outcomes;
 hp_d integer;
 hp_a integer;
 winner uuid;
begin
 for s in select * from (values
  (50,50,null,false,false,null,'ar',true),
  (50,50,5,false,false,'duardin_proteger','terra',true),
  (10,50,4,true,false,'duardin_proteger','terra',true),
  (50,10,null,false,true,null,'terra',true),
  (10,10,null,true,true,null,'terra',true),
  (50,10,4,false,true,'pass','terra',true),
  (10,50,null,true,false,null,'terra',false)
 ) as cases(hp_d,hp_a,host_protector,last_d,last_a,response,source_element,reflect)
 loop
  room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();
  response:=s.response;
  hp_d:=s.hp_d-10;
  hp_a:=case when s.reflect and response is distinct from 'duardin_proteger'
             then greatest(0,s.hp_a-20) else s.hp_a end;
  perform pg_temp.seed_duardin_sonar_110(room,host,guest,4,s.hp_d,s.hp_a,2,
   s.host_protector,s.last_d,s.last_a,source_element=>s.source_element);
  perform set_config('request.jwt.claim.sub',guest::text,true);
  perform public.chaotic_preview_duardin_110_protection(room,1,case when s.reflect then 'duardin_refletir' else 'pass' end);
  perform set_config('request.jwt.claim.sub',host::text,true);
  if s.host_protector is not null then
   options:=public.chaotic_preview_duardin_110_reflection(room,1);
   if options->>'raw_damage' is distinct from '20' then raise exception 'Wrong reflected quote: %',options;end if;
   perform pg_temp.expect_110_error(
    format('select public.chaotic_apply_preview_3x3_training_sonar_110(%L,1)',room),'Escolha a reação');
   perform pg_temp.expect_110_error(format(
    'select public.chaotic_preview_duardin_110_reflection(%L,1,%L)',room,'duardin_refletir'),'Escolha inválida');
   perform public.chaotic_preview_duardin_110_reflection(room,1,response);
  end if;
  if s.last_d and not s.last_a and s.reflect then
   perform set_config('duardin.test_reject_110_archive','on',true);
   perform pg_temp.expect_110_error(
    format('select public.chaotic_apply_preview_3x3_training_sonar_110(%L,1)',room),'Falha sintética');
   perform set_config('duardin.test_reject_110_archive','off',true);
   if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
    or exists(select 1 from chaotic_internal.duardin_110_reflections where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
    or (select resolution_status from public.chaotic_preview_3x3_attack_spends where lobby_id=room)
         is distinct from 'paid_training_unresolved'
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
         where lobby_id=room and actor_id=guest and position=4)<>2
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
         where lobby_id=room and actor_id=host and position=4)<>2
   then raise exception 'Archive failure left partial SONAR settlement';end if;
  end if;

  damage:=public.chaotic_apply_preview_3x3_training_sonar_110(room,1);
  if damage is distinct from public.chaotic_apply_preview_3x3_training_sonar_110(room,1)
   or damage.hp_after is distinct from hp_d
   or damage.damage_dealt is distinct from 10
   or damage.immunity_prevented_damage is distinct from 0
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from hp_a
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
       where lobby_id=room and actor_id=guest and position=4)
          is distinct from (case when s.reflect then 0 else 2 end)
   or (select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)<>1
  then raise exception 'Wrong atomic SONAR settlement for %: %',s,row_to_json(damage);end if;
  if s.reflect and not exists(select 1 from chaotic_internal.duardin_110_reflections
   where lobby_id=room and raw_damage=10 and hp_after=hp_a
    and prevented_damage=case when response='duardin_proteger' then 20 else 0 end)
  then raise exception 'Wrong reflected damage in %',s;end if;
  if s.host_protector is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
   where lobby_id=room and actor_id=host and position=s.host_protector)
    is distinct from (case when response='duardin_proteger' then 1 else 2 end)
  then raise exception 'Wrong response token cost in %',s;end if;
  if (select count(*) from public.chaotic_preview_3x3_training_knockouts where lobby_id=room and catalog_attack_id='110')
     <>(hp_d=0)::integer
   or (select count(*) from public.chaotic_preview_duardin_105_knockouts(room)
       where duardin_reflection and catalog_attack_id='110' and defender_id=host)
     <>(hp_a=0)::integer
  then raise exception 'Missing SONAR knockout evidence for %',s;end if;

  if s.last_d or s.last_a then
   winner:=case when s.last_d and not s.last_a then host when s.last_a and not s.last_d then guest end;
   select * into receipt from public.chaotic_preview_3x3_training_outcomes where lobby_id=room;
   if receipt.lobby_id is null or receipt.winner_id is distinct from winner
    or receipt.duardin_reflection is distinct from s.reflect
    or not damage.effects_fully_resolved
    or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'finished'
    or (select resolution_status from public.chaotic_preview_3x3_attack_spends where lobby_id=room)
      is distinct from 'training_elemental_sonar_110_search_closed_terminal'
    or exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=room)
    or (select count(*) from public.chaotic_training_match_history where lobby_id=room)
       <>(case when winner is null then 0 else 1 end)
   then raise exception 'Wrong terminal SONAR outcome or search state in %: %',s,row_to_json(receipt);end if;
   perform pg_temp.expect_110_error(
    format('select public.chaotic_resolve_preview_3x3_sonar_search(%L,1,null,true)',room),'Somente o atacante');
  else
   if damage.effects_fully_resolved then raise exception 'Premature search closure';end if;
   perform pg_temp.assert_sonar_110_search(room,host,guest);
  end if;
 end loop;
end;
$test$;

do $test$
declare
 room uuid:=gen_random_uuid();host uuid:=gen_random_uuid();guest uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_duardin_sonar_110(room,host,guest);
 update public.chaotic_preview_3x3_allies set creature_name='Guru'
  where lobby_id=room and actor_id=host and position=5;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform pg_temp.expect_110_error(format('select public.chaotic_preview_duardin_110_protection(%L,1)',room),
  'Bônus dinâmico de Guru');
 if exists(select 1 from chaotic_internal.duardin_110_intents where lobby_id=room)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
 then raise exception 'Unresolved dynamic Air reserved a SONAR reaction';end if;
end;
$test$;

grant select on pg_temp.sonar_search_privacy_fixture to authenticated;
set local role authenticated;
do $test$
declare
 fixture record;
begin
 select * into strict fixture from pg_temp.sonar_search_privacy_fixture
 order by room limit 1;
 perform set_config('request.jwt.claim.sub',fixture.guest::text,true);
 if exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=fixture.room)
 then raise exception 'Defender can see the selected card';end if;
 perform set_config('request.jwt.claim.sub',fixture.host::text,true);
 if not exists(select 1 from public.chaotic_preview_3x3_sonar_search_events
   where lobby_id=fixture.room and catalog_attack_id='105')
 then raise exception 'Attacker cannot recover the private search receipt';end if;
end;
$test$;
reset role;
rollback;
select 'PASS: SONAR 110 native Earth/Air, Rex, Duardin, private search, terminal outcomes and replay' as result;
\endif
