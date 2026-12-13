-- Run in a disposable training database after the Viper hit and turn migrations.
\set duardin_seed_only 1
\ir duardin-113-114-integration.test.sql

create function pg_temp.seed_viper_victim(
 r uuid,h uuid,g uuid,slot integer,hp integer,tokens integer,
 leader boolean,other_defeated boolean default false,face_up boolean default true
) returns void language plpgsql
as $setup$
begin
 perform pg_temp.seed_duardin_fallen_allies(r,h,g,slot=>slot,target_hp=>hp,
  leader_tokens=>tokens,defender_has_duardin=>leader,defender_terminal=>other_defeated,
  defender_visible=>face_up,p_catalog_id=>'106');
 perform set_config('request.jwt.claim.sub',g::text,true);
 if public.chaotic_preview_duardin_fallen_allies_protection(r,1)->>'status'='awaiting_choice' then
  perform public.chaotic_preview_duardin_fallen_allies_protection(r,1,'pass');
 else
  perform public.chaotic_pass_preview_3x3_defense(r,1);
 end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform public.chaotic_pass_turn(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
end;
$setup$;

\if :{?tick_concurrency}
select pg_temp.seed_viper_victim(:'lobby',:'host',:'guest',4,20,2,true,true);
commit;
\else
create function pg_temp.expect_viper_error(statement text,message text)
returns void language plpgsql
as $check$
begin
 begin execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected error: %',message;
end;
$check$;

create function pg_temp.reject_viper_archive() returns trigger language plpgsql
as $check$
begin
 if current_setting('duardin.test_fail_viper_archive',true)='on' then
  raise exception 'Falha sintética no arquivo do treino';
 end if;
 return new;
end;
$check$;
create trigger test_reject_viper_archive before insert on public.chaotic_training_match_history
 for each row execute function pg_temp.reject_viper_archive();

do $test$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
 offer jsonb;
 choices jsonb;
 updated public.chaotic_match_turns;
 protector_available boolean;
 final_hp integer;
 cost integer;
 terminal boolean;
 retained jsonb;
begin
 for s in select * from (values
  (4,40,2,true,true,false,'duardin_proteger'),
  (5,40,2,true,true,false,'duardin_proteger'),
  (5,40,2,true,false,false,null),
  (4,40,1,true,true,false,'pass'),
  (4,40,0,true,true,false,null),
  (4,40,2,false,true,false,null),
  (4,20,2,true,true,false,'pass'),
  (4,20,2,true,true,true,'pass'),
  (4,20,2,false,true,true,null)
 ) v(slot,hp,tokens,leader,visible,final_champion,choice)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_viper_victim(r,h,g,s.slot,s.hp,s.tokens,s.leader,s.final_champion,s.visible);
  protector_available:=s.leader and s.visible and s.tokens>0;
  cost:=case when s.choice='duardin_proteger' then 1 else 0 end;
  final_hp:=s.hp-15-case when cost=1 then 0 else 5 end;
  terminal:=s.final_champion and final_hp=0;
  choices:=case when s.choice is null then '{}'::jsonb else jsonb_build_object(s.slot::text,s.choice) end;

  if exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)
  then raise exception 'The attack or the source owner turn applied the tick early';end if;
  offer:=public.chaotic_preview_duardin_106_poison(r,2);
  if offer is distinct from jsonb_build_object('turn_no',2,'damage',5,'target_slots',jsonb_build_array(s.slot),
    'tokens',case when protector_available then s.tokens else 0 end)
  then raise exception 'Unexpected Viper choice for %: %',s,offer;end if;
  if protector_available then
   perform pg_temp.expect_viper_error(format('select public.chaotic_pass_turn(%L,2)',r),'Escolha proteger ou recusar');
   if public.chaotic_preview_duardin_106_poison(r,2) is distinct from offer
    or exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g
      and position=s.slot and hp_remaining=s.hp-15)
   then raise exception 'Rejected legacy pass changed the offer, HP or poison ledger';end if;
  end if;
  perform pg_temp.expect_viper_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,jsonb_build_object(s.slot::text,'duardin_refletir')),
   'Reação inválida');
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_viper_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,choices),'Aguarde sua vez');
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_viper_error(format('select public.chaotic_pass_turn(%L,2)',r),'Você não participa');
  perform set_config('request.jwt.claim.sub',g::text,true);
  if terminal then
   perform set_config('duardin.test_fail_viper_archive','on',true);
   perform pg_temp.expect_viper_error(format(
    'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,choices),'Falha sintética');
   perform set_config('duardin.test_fail_viper_archive','off',true);
   if exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=r and actor_id=g and position=s.slot) is distinct from s.hp-15
   then raise exception 'Archive failure left a partial settlement';end if;
  end if;

  if s.slot=4 and cost=1 then
   begin
    insert into public.chaotic_preview_3x3_contact_intents(
     lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
     attacker_creature_instance_id,defender_creature_instance_id,
     attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact
    ) values(r,2,g,h,4,4,'G4','H4',4,4,s.hp-15,50);
    perform pg_temp.expect_viper_error(format(
     'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,choices),'Contato 3x3 pendente');
    if exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)
    then raise exception 'A pending contact still applied poison';end if;
    raise exception using errcode='ZX106';
   exception when sqlstate 'ZX106' then
    null; -- Roll back only the pending contact fixture.
   end;
  end if;

  updated:=case when s.choice is null then public.chaotic_pass_turn(r,2)
   else public.chaotic_pass_turn_with_duardin_106(r,2,choices) end;
  if updated is distinct from public.chaotic_pass_turn_with_duardin_106(r,2,choices)
   or updated.status is distinct from (case when terminal then 'finished' else 'active' end)
   or updated.turn_no is distinct from (case when terminal then 2 else 3 end)
   or (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)<>1
   or not exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=2
      and source_turn=1 and source_attacker_id=h and position=s.slot
      and hp_before=s.hp-15 and hp_after=final_hp and protected=(cost=1))
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r
       and actor_id=g and position=s.slot) is distinct from final_hp
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r
       and actor_id=g and position=4) is distinct from s.tokens-cost
  then raise exception 'Tick, tokens, replay or HP diverged: %',s;end if;
  if (select count(*) from public.chaotic_preview_duardin_105_knockouts(r)
      where defender_id=g and catalog_attack_id='106' and turn_no=2 and not duardin_reflection)<>(final_hp=0)::integer
   or (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=r and decided_turn=2
        and winner_id=h and defeated_id=g and viper_source_turn=1 and not duardin_reflection)<>terminal::integer
   or (select count(*) from public.chaotic_training_match_history where lobby_id=r and winner_id=h)<>terminal::integer
  then raise exception 'Incorrect knockout or outcome for %',s;end if;

  retained:=public.chaotic_inspect_preview_3x3_poison_crystal_206(r,s.slot);
  if retained->>'poison_tick_enabled' is distinct from (final_hp>0)::text
   or not retained @> '{"poisoned":true,"ticks_applied":1,"poison_curable":false,"crystal_cure_enabled":false}'
  then raise exception 'Protection altered the poison status: %',retained;end if;

  if cost=1 then
   perform pg_temp.expect_viper_error(format(
    'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,jsonb_build_object(s.slot::text,'pass')),
    'já liquidada');
   perform set_config('request.jwt.claim.sub',h::text,true);
   perform public.chaotic_pass_turn(r,3);
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform public.chaotic_pass_turn_with_duardin_106(r,4,jsonb_build_object(s.slot::text,'pass'));
   if (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)<>2
    or not exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=4
       and source_turn=1 and hp_after=final_hp-5 and not protected)
   then raise exception 'Protecting one tick did not preserve the next';end if;
  end if;

  perform pg_temp.expect_viper_error(format(
   'delete from public.chaotic_preview_3x3_poison_statuses where lobby_id=%L',r),'Estado de veneno');
  delete from public.chaotic_preview_3x3_attack_spends where lobby_id=r;
  delete from public.chaotic_lobbies where id=r;
  if exists(select 1 from public.chaotic_preview_3x3_poison_statuses where lobby_id=r)
   or exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r)
  then raise exception 'Cascade left Viper records in a deleted room';end if;
 end loop;
end;
$test$;

do $multiple_targets$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_viper_victim(r,h,g,4,55,2,true);
 perform public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"duardin_proteger"}');
 for victim_turn in 4..6 by 2 loop
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform public.chaotic_pass_turn(r,victim_turn-1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_pass_turn_with_duardin_106(r,victim_turn,'{"4":"pass"}');
 end loop;

 -- At turn seven the original wallet has earned the three points for a second Viper.
 perform set_config('request.jwt.claim.sub',h::text,true);
 update public.chaotic_preview_3x3_board_positions set hex_position=3
 where lobby_id=r and actor_id=g and formation_slot=4;
 update public.chaotic_preview_3x3_board_positions set hex_position=4
 where lobby_id=r and actor_id=g and formation_slot=5;
 update public.chaotic_preview_3x3_attack_wallets set last_draw_turn=7
 where lobby_id=r and actor_id=h;
 insert into public.chaotic_preview_3x3_contact_intents(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attacker_creature_instance_id,defender_creature_instance_id,
  attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact
 ) values(r,7,h,g,4,5,'H4','G5',4,4,50,40);
 insert into public.chaotic_preview_3x3_attack_projections(
  lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
  catalog_attack_id,attack_name,base_damage,attack_cost,attacker_slot,defender_id,defender_slot,
  defender_hp_before,defender_hp_projected,projected_hp_loss,hypothetical_knockout
 ) values(r,7,h,1,2,'viper-second','106','Armadilha de Víbora',15,3,4,g,5,40,25,15,false);
 insert into public.chaotic_preview_3x3_attack_hand(
  lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state
 ) values(r,h,2,'viper-second',2,'hand');
 insert into public.chaotic_preview_3x3_cost_inspections(
  lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
  attack_cost,points_available,can_afford,points_after_if_paid,hand_verified
 ) values(r,7,h,'viper-second',2,'106',3,3,true,0,true);
 perform public.chaotic_spend_preview_3x3_viper(r,7);
 perform public.chaotic_open_preview_3x3_defense_window(r,7);
 insert into public.chaotic_preview_3x3_elemental_inspections(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,attack_instance_id,
  catalog_attack_id,attack_name,base_damage,fire_component,water_component,earth_component,
  air_component,special_resolution,attacker_hp_at_contact,defender_hp_at_contact
 ) values(r,7,h,g,4,5,'viper-second','106','Armadilha de Víbora',15,0,0,0,0,'none',50,40);
 insert into public.chaotic_preview_3x3_creature_element_checks(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attacker_creature_instance_id,defender_creature_instance_id,
  attacker_creature_name,defender_creature_name,attacker_base_elements,defender_base_elements,
  fire_base_match,water_base_match,earth_base_match,air_base_match
 ) values(r,7,h,g,4,5,'H4','G5','Johnes','Promos','["terra"]','[]',false,false,false,false);
 insert into public.chaotic_preview_3x3_private_equipment_checks(
  lobby_id,turn_no,attacker_id,defender_id,defender_slot,defender_creature_instance_id,source_deck_slot,equipment_status
 ) values(r,7,h,g,5,'G5',1,'no_equipment_in_slot');
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_preview_duardin_fallen_allies_protection(r,7,'pass');
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
 perform public.chaotic_pass_turn(r,7);

 perform set_config('request.jwt.claim.sub',g::text,true);
 if public.chaotic_preview_duardin_106_poison(r,8) is distinct from
  '{"damage":5,"tokens":1,"turn_no":8,"target_slots":[4,5]}'::jsonb
 then raise exception 'Expected two authentic poison sources on one turn';end if;
 perform pg_temp.expect_viper_error(format('select public.chaotic_pass_turn_with_duardin_106(%L,8,%L)',
  r,'{"4":"duardin_proteger","5":"duardin_proteger"}'),'Fichas insuficientes');
 perform pg_temp.expect_viper_error(format('select public.chaotic_pass_turn_with_duardin_106(%L,8,%L)',
  r,'{"5":"duardin_proteger"}'),'Escolha proteger ou recusar');
 perform public.chaotic_pass_turn_with_duardin_106(r,8,'{"4":"pass","5":"duardin_proteger"}');
 if (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=8)<>2
  or not exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=8
    and position=4 and source_turn=1 and hp_before=30 and hp_after=25 and not protected)
  or not exists(select 1 from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=8
    and position=5 and source_turn=7 and hp_before=25 and hp_after=25 and protected)
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>0
 then raise exception 'Multiple ticks did not apply their own choice or preserve their distinct sources';end if;
end;
$multiple_targets$;

rollback;
select 'PASS: 10 Viper turn scenarios, protection, repeat ticks, authorization, lethal outcome and cascade' as result;
\endif
