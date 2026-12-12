-- Run only against the isolated 3x3 training schema and staged resolvers.
begin;

create function pg_temp.seed_duardin_vine_107(
 room uuid,host uuid,guest uuid,slot integer default 4,
 target_hp integer default 50,source_hp integer default 50,
 leader_tokens integer default 2,host_protector_slot integer default null,
 defender_terminal boolean default false,attacker_terminal boolean default false,
 defender_has_duardin boolean default true,defender_visible boolean default true,
 earth boolean default true
) returns void language plpgsql as $seed$
declare
 t constant integer:=1;
 i constant integer:=1;
 instance constant text:='duardin-vine-107';
 fixture_owner uuid;
 attacker_name text:=case when host_protector_slot=4 then 'Duardin' when earth then 'Johnes' else 'Alfel' end;
 attacker_elements jsonb:=case when host_protector_slot=4 then '["fogo","terra"]'::jsonb when earth then '["terra"]'::jsonb else '["agua"]'::jsonb end;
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
    case when actor=guest and pos=4 and defender_has_duardin then 'Duardin' when actor=host and pos=host_protector_slot then 'Duardin' when actor=host and pos=4 then attacker_name when pos=4 then 'Johnes' when pos=5 then 'Promos' else 'Alakazaz' end,
    case when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 else case pos when 4 then 2 when 5 then 3 else 5 end end,
    case when actor=guest and pos=4 then leader_tokens when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 when pos=4 then 2 when pos=5 then 3 else 5 end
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
  values(room,t,host,1,i,instance,'107','Armadilha de Vinha',5,1,4,guest,slot,target_hp,greatest(0,target_hp-5),least(target_hp,5),target_hp<=5);
  insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state,spent_turn,spent_reason)
  values(room,host,i,instance,i,'spent',t,'attack');
  insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid)
  values(room,t,host,instance,i,'107',1,10,true,9);
  insert into public.chaotic_preview_3x3_attack_spends
  (lobby_id,turn_no,actor_id,attack_deck_slot,card_slot,attack_instance_id,
   catalog_attack_id,training_attack_cost,points_before,points_after)
  values(room,t,host,1,i,instance,'107',1,10,9);
  insert into public.chaotic_preview_3x3_defense_windows
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,training_attack_cost,status,defender_passed_at)
  values(room,t,host,guest,4,slot,instance,1,'awaiting_defender',null);
  insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,attack_name,base_damage,
   fire_component,water_component,earth_component,air_component,
   special_resolution,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,instance,'107','Armadilha de Vinha',5,0,0,5,0,'none',source_hp,target_hp);
  insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,
   fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(room,t,host,guest,4,slot,'H4','G'||slot,attacker_name,
   case when slot=5 then 'Promos' when not defender_has_duardin then 'Johnes' else 'Duardin' end,
   attacker_elements,case when slot=5 then '[]'::jsonb when not defender_has_duardin then '["terra"]'::jsonb
    else '["fogo","terra"]'::jsonb end,false,false,attacker_elements?'terra',false);
  insert into public.chaotic_preview_3x3_private_equipment_checks
  (lobby_id,turn_no,attacker_id,defender_id,defender_slot,
   defender_creature_instance_id,source_deck_slot,equipment_status)
  values(room,t,host,guest,slot,'G'||slot,1,'no_equipment_in_slot');

end;
$seed$;

\if :{?vine_107_concurrency}
select pg_temp.seed_duardin_vine_107(:'lobby',:'host',:'guest',
 target_hp=>5,source_hp=>5,defender_terminal=>true,attacker_terminal=>true);
commit;
\else

create function pg_temp.expect_107_error(statement text,message text)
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

create function pg_temp.assert_107_next_turn(
 room uuid,host uuid,guest uuid,guest_slot integer,hp_d integer,hp_a integer,blocked boolean
) returns void language plpgsql as $turn$
declare
 start_draw constant text:='insert into public.chaotic_preview_3x3_hand_draw_events
  (lobby_id,turn_no,actor_id,drew_card,drawn_card_slot,recycle_cycle,recycled_count,hand_count_after,available_points)
  values(%L,2,%L,true,1,0,0,1,10)';
 start_attack constant text:='insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,attacker_hex,defender_hex,
   attacker_hp_at_contact,defender_hp_at_contact)
  values(%L,2,%L,%L,%L,4,%L,%L,4,4,%L,%L)';
begin
 perform public.chaotic_pass_turn(room,1);
 perform set_config('request.jwt.claim.sub',guest::text,true);
 insert into public.chaotic_preview_3x3_attack_wallets(lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards)
 values(room,guest,1,1,1,3);
 if blocked then
  perform pg_temp.expect_107_error(format(start_draw,room,guest),'impedida de comprar cartas');
  perform pg_temp.expect_107_error(format(start_attack,room,guest,host,guest_slot,'G'||guest_slot,'H4',hp_d,hp_a),
   'impedida de atacar');
 else
  execute format(start_draw,room,guest);
  execute format(start_attack,room,guest,host,guest_slot,'G'||guest_slot,'H4',hp_d,hp_a);
 end if;
end;
$turn$;

do $test$
declare
 room uuid;
 host uuid;
 guest uuid;
 slot integer;
 opts jsonb;
 dmg public.chaotic_preview_3x3_training_damage_events;
 scenario record;
begin
 for scenario in select * from (values (4,true),(4,false),(5,true),(5,false)) as cases(target_slot,earth)
 loop
  room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();slot:=scenario.target_slot;
  perform pg_temp.seed_duardin_vine_107(room,host,guest,slot,earth=>scenario.earth);
  perform pg_temp.expect_107_error(format('select public.chaotic_preview_duardin_107_protection(%L,1)',room),
   'Somente o defensor');
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_107_error(format(
   'select public.chaotic_apply_preview_3x3_training_vine_107(%L,1)',room),'Apenas o atacante');
  perform set_config('request.jwt.claim.sub',guest::text,true);
  if to_regprocedure('chaotic_internal.guard_duardin_owned_defense_choice()') is not null then
   perform pg_temp.expect_107_error(
    format('select public.chaotic_pass_preview_3x3_defense(%L,1)',room),'Atualize o Chaotic GO');
  end if;
  opts:=public.chaotic_preview_duardin_107_protection(room,1);
  if opts->>'status' is distinct from 'awaiting_choice'
   or opts->>'raw_damage' is distinct from (5+5*scenario.earth::integer)::text
   or opts->>'target_slot' is distinct from slot::text
   or opts->>'reflect_available' is distinct from (slot=4)::text
  then raise exception 'Wrong Vine protection offer: %',opts;end if;
  if slot=5 then
   perform pg_temp.expect_107_error(format(
    'select public.chaotic_preview_duardin_107_protection(%L,1,%L)',room,'duardin_refletir'),'indisponível');
  end if;
  perform public.chaotic_preview_duardin_107_protection(room,1,'duardin_proteger');
  if public.chaotic_preview_duardin_107_protection(room,1)->>'choice' is distinct from 'duardin_proteger'
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
       where lobby_id=room and actor_id=guest and position=4)<>2
  then raise exception 'Reservation changed tokens or lost the decision';end if;
  perform set_config('request.jwt.claim.sub',host::text,true);
  dmg:=public.chaotic_apply_preview_3x3_training_vine_107(room,1);
  if dmg is distinct from public.chaotic_apply_preview_3x3_training_vine_107(room,1)
   or dmg.base_damage is distinct from 5 or dmg.elemental_bonus_damage is distinct from 5*scenario.earth::integer
   or dmg.duardin_prevented_damage is distinct from 5+5*scenario.earth::integer
   or dmg.hp_after is distinct from 50 or dmg.damage_dealt is distinct from 0 or dmg.effects_fully_resolved
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4)<>1
   or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=room)
   or (select resolution_status from public.chaotic_preview_3x3_attack_spends where lobby_id=room)
       is distinct from 'training_elemental_vine_107_protected'
  then raise exception 'Protected Vine took effect or consumed twice: %',row_to_json(dmg);end if;
  perform pg_temp.assert_107_next_turn(room,host,guest,slot,50,50,false);
 end loop;
end;
$test$;

create function pg_temp.reject_vine_107_archive()
returns trigger language plpgsql as $fail$
begin
 if current_setting('duardin.test_reject_107_archive',true)='on' then
  raise exception 'Falha sintética ao arquivar o 107';
 end if;
 return new;
end;
$fail$;
create trigger test_reject_vine_107_archive before insert on public.chaotic_training_match_history
 for each row execute function pg_temp.reject_vine_107_archive();

do $test$
declare
 s record;
 room uuid;
 host uuid;
 guest uuid;
 opts jsonb;
 reflection_options jsonb;
 dmg public.chaotic_preview_3x3_training_damage_events;
 receipt public.chaotic_preview_3x3_training_outcomes;
 protected_reflection boolean;
 raw integer;
 hp_d integer;
 hp_a integer;
 winner uuid;
begin
 for s in select * from (values
  (50,50,null,false,false,null,false,true,true),
  (50,50,null,false,false,null,true,true,false),
  (5,5,null,true,true,null,true,true,true),
  (50,5,null,false,true,null,true,true,true),
  (5,50,4,true,false,'duardin_proteger',true,true,true),
  (50,50,5,false,false,'duardin_proteger',true,true,true),
  (50,5,4,false,true,'pass',true,true,true),
  (5,50,null,true,false,null,false,false,true)
 ) as cases(hp_d,hp_a,host_protector,last_d,last_a,response,reflect,duardin,earth)
 loop
  room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();
  raw:=5+5*s.earth::integer;
  protected_reflection:=s.response is not distinct from 'duardin_proteger';
  hp_d:=greatest(0,s.hp_d-raw);
  hp_a:=case when s.reflect and not protected_reflection then greatest(0,s.hp_a-2*raw) else s.hp_a end;
  perform pg_temp.seed_duardin_vine_107(room,host,guest,4,s.hp_d,s.hp_a,2,s.host_protector,s.last_d,s.last_a,s.duardin,earth=>s.earth);
  perform set_config('request.jwt.claim.sub',guest::text,true);
  opts:=public.chaotic_preview_duardin_107_protection(room,1);
  if not s.duardin then
   if opts->>'status' is distinct from 'unavailable' then raise exception 'Ordinary defense offered Duardin';end if;
   perform public.chaotic_pass_preview_3x3_defense(room,1);
  else
   if opts->>'raw_damage' is distinct from raw::text then raise exception 'Wrong Earth total: %',opts;end if;
   perform public.chaotic_preview_duardin_107_protection(room,1,case when s.reflect then 'duardin_refletir' else 'pass' end);
  end if;
  perform set_config('request.jwt.claim.sub',host::text,true);
  if s.reflect and s.host_protector is not null then
   reflection_options:=public.chaotic_preview_duardin_107_reflection(room,1);
   if reflection_options->>'raw_damage' is distinct from (2*raw)::text
   then raise exception 'Incorrect reflected Earth total in %: %',s,reflection_options;end if;
   perform pg_temp.expect_107_error(format(
    'select public.chaotic_apply_preview_3x3_training_vine_107(%L,1)',room),'Escolha a reação');
   perform pg_temp.expect_107_error(format(
    'select public.chaotic_preview_duardin_107_reflection(%L,1,%L)',room,'duardin_refletir'),'Escolha inválida');
   perform public.chaotic_preview_duardin_107_reflection(room,1,s.response);
  end if;
  if s.reflect and s.last_d and not s.last_a then
   perform set_config('duardin.test_reject_107_archive','on',true);
   perform pg_temp.expect_107_error(format(
    'select public.chaotic_apply_preview_3x3_training_vine_107(%L,1)',room),'Falha sintética');
   perform set_config('duardin.test_reject_107_archive','off',true);
   if exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
    or exists(select 1 from chaotic_internal.duardin_107_reflections where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=room)
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4)<>2
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=host and position=s.host_protector)<>2
   then raise exception 'Archive failure left partial Vine writes';end if;
  end if;

  dmg:=public.chaotic_apply_preview_3x3_training_vine_107(room,1);
  if dmg is distinct from public.chaotic_apply_preview_3x3_training_vine_107(room,1)
   or dmg.base_damage+dmg.elemental_bonus_damage is distinct from raw
   or dmg.hp_after is distinct from hp_d or dmg.effects_fully_resolved
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from hp_a
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
       where lobby_id=room and actor_id=guest and position=4)<>(case when s.reflect then 0 else 2 end)
   or (select count(*) from public.chaotic_preview_3x3_training_attack_locks
       where lobby_id=room and inflicted_turn=1 and defender_id=guest and attacker_id=host
        and blocks_draw and last_blocked_turn=2 and catalog_attack_id='107')<>1
   or (select count(*) from public.chaotic_preview_3x3_training_attack_locks where lobby_id=room)<>1
  then raise exception 'Incorrect damage or lock for %: %',s,row_to_json(dmg);end if;
  if s.reflect and not exists(select 1 from chaotic_internal.duardin_107_reflections
    where lobby_id=room and raw_damage=raw and hp_after=hp_a
     and prevented_damage=case when protected_reflection then 2*raw else 0 end)
  then raise exception 'Wrong reflected event for %',s;end if;
  if (select count(*) from public.chaotic_preview_3x3_training_knockouts
      where lobby_id=room and catalog_attack_id='107')<>(hp_d=0)::integer
   or (select count(*) from public.chaotic_preview_duardin_105_knockouts(room)
       where duardin_reflection and catalog_attack_id='107' and defender_id=host)<>(hp_a=0)::integer
  then raise exception 'Incorrect knockout evidence for %',s;end if;
  if s.last_d or s.last_a then
   winner:=case when s.last_d and not s.last_a then host when s.last_a and not s.last_d then guest end;
   select * into receipt from public.chaotic_preview_3x3_training_outcomes where lobby_id=room;
   if receipt.lobby_id is null or receipt.winner_id is distinct from winner
    or receipt.duardin_reflection is distinct from s.reflect
    or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'finished'
    or (select count(*) from public.chaotic_training_match_history where lobby_id=room)
       <>(case when winner is null then 0 else 1 end)
   then raise exception 'Incorrect terminal evidence for %: %',s,row_to_json(receipt);end if;
  else
   perform pg_temp.assert_107_next_turn(room,host,guest,4,hp_d,hp_a,true);
  end if;
 end loop;
end;
$test$;

do $test$
declare
 room uuid:=gen_random_uuid();host uuid:=gen_random_uuid();guest uuid:=gen_random_uuid();
 options jsonb;
 dmg public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.seed_duardin_vine_107(room,host,guest,leader_tokens=>1);
 perform set_config('request.jwt.claim.sub',guest::text,true);
 update public.chaotic_preview_3x3_creature_element_checks set earth_base_match=false where lobby_id=room;
 perform pg_temp.expect_107_error(format('select public.chaotic_preview_duardin_107_protection(%L,1)',room),
  'componente Terra inconsistente');
 if exists(select 1 from chaotic_internal.duardin_107_intents where lobby_id=room)
 then raise exception 'Invalid Earth quote persisted a decision';end if;
 update public.chaotic_preview_3x3_creature_element_checks set earth_base_match=true where lobby_id=room;
 options:=public.chaotic_preview_duardin_107_protection(room,1);
 if options->>'reflect_available' is distinct from 'false' then raise exception 'One token can reflect';end if;
 perform pg_temp.expect_107_error(format(
  'select public.chaotic_preview_duardin_107_protection(%L,1,%L)',room,'duardin_refletir'),'indisponível');
 perform public.chaotic_preview_duardin_107_protection(room,1,'duardin_proteger');
 perform set_config('request.jwt.claim.sub',host::text,true);
 dmg:=public.chaotic_apply_preview_3x3_training_vine_107(room,1);
 if dmg.duardin_prevented_damage<>10
  or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4)<>0
 then raise exception 'Protection did not consume exactly the last token';end if;
end;
$test$;

rollback;
select 'PASS: Vine 107 native Earth, Duardin reactions, real draw/attack locks, terminal evidence and replay' as result;
\endif
