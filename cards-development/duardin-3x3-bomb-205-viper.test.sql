-- Only for isolated training databases. The seed starts a transaction.
\set bomb_205_3x3_seed_only 1
\ir duardin-3x3-bomb-205.test.sql

create function pg_temp.expect_3x3_invalid_equipment(r uuid,t integer,attacker uuid,settlement text,message text)
returns void language plpgsql as $fixture$
declare rejected text;
begin
 begin
  perform public.chaotic_pass_preview_3x3_defense(r,t);
 exception when raise_exception then
  rejected:=sqlerrm;
 end;
 if rejected is null then
  perform set_config('request.jwt.claim.sub',attacker::text,true);
  perform pg_temp.expect_3x3_bomb_error(settlement,message);
 elsif position(message in rejected)=0 or not exists(
  select 1 from public.chaotic_preview_3x3_defense_windows
  where lobby_id=r and turn_no=t and status='awaiting_defender' and defender_passed_at is null
 ) then
  raise exception 'Invalid equipment changed the defense window: %',rejected;
 end if;
end;
$fixture$;

create function pg_temp.decline_viper_if_offered(r uuid,t integer)
returns void language plpgsql as $fixture$
begin
 if public.chaotic_preview_duardin_fallen_allies_protection(r,t)->>'status'='awaiting_choice' then
  perform public.chaotic_preview_duardin_fallen_allies_protection(r,t,'pass');
 else
  perform public.chaotic_pass_preview_3x3_defense(r,t);
 end if;
end;
$fixture$;

\if :{?bomb_viper_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 gear public.chaotic_preview_3x3_private_equipment_checks;
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,attack_id=>'106');
 gear:=public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
 if gear.catalog_equipment_id is distinct from '205'
  or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
 then raise exception 'Missing genuine equipment or paid Viper';end if;
 perform public.chaotic_pass_preview_3x3_defense(r,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',r),'somente defensor SEM equipamento');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
 then raise exception 'Rejected Viper unexpectedly changed the original HP';end if;
 raise exception 'RED: Víbora 106 paga com três pontos e Bomba 205 verificada, mas a guarda encerra o fluxo antes de aplicar os 5 HP e o golpe letal';
end;
$red$;
\else
create function pg_temp.prepare_3x3_bomb_viper(
 r uuid,h uuid,g uuid,hp integer default 5,hp_att integer default 25,
 choice text default 'pass',terminal boolean default true,attacker_terminal boolean default false,
 host_leader_slot integer default null,owner_slot integer default 4,target_creature text default null,
 host_fallen integer default 0,host_creature text default null,hold_defense boolean default false
) returns void language plpgsql as $seed$
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,slot=>owner_slot,attack_id=>'106',hp=>hp,source_energy=>hp_att,
  terminal=>terminal,other_team_terminal=>attacker_terminal,host_leader_slot=>host_leader_slot,target_creature=>target_creature,
  host_fallen=>host_fallen,host_creature=>host_creature);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
 if hold_defense then return;end if;
 if choice is null then
  perform public.chaotic_pass_preview_3x3_defense(r,1);
 else
  perform public.chaotic_preview_duardin_fallen_allies_protection(r,1,choice);
 end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
end;
$seed$;

-- Seed the hand and contact for an authentic follow-up payment in the same room.
create function pg_temp.prepare_3x3_second_bomb_attack(
 r uuid,h uuid,g uuid,host_hp integer,attack_id text,arm_host boolean,
 defense_choice text default null,reflection_choice text default null,t integer default 2,
 hold_defense boolean default false
) returns void language plpgsql as $setup$
declare
 src public.chaotic_preview_3x3_hp_wallets;
 dst public.chaotic_preview_3x3_hp_wallets;
 wallet public.chaotic_preview_3x3_attack_wallets;
 card_slot integer;
 points integer;
 instance text:='owned-fixture-'||t::text;
 attack_name text;
 damage integer;
 cost integer;
 source_elements jsonb;
 target_elements jsonb;
 acid boolean:=attack_id='101';
 fire boolean:=attack_id='104';
 vine boolean:=attack_id='107';
 sonar boolean:=attack_id='110';
 decline_105 boolean:=false;
 offer jsonb;
begin
 select * into src from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4;
 select * into dst from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4;
 select card_name,base_damage,attack_cost into strict attack_name,damage,cost
 from public.chaotic_preview_card_reference where kind='attack' and card_id=attack_id;
 if acid or vine or sonar or attack_id='109' then
  select creature_elements into strict source_elements from public.chaotic_preview_card_reference
  where kind='creature' and card_name=src.creature_name;
 else
  source_elements:=case when src.creature_name='Duardin' then '["fogo","terra"]'::jsonb else '["terra"]'::jsonb end;
 end if;
 if sonar then
  select creature_elements into strict target_elements from public.chaotic_preview_card_reference
  where kind='creature' and card_name=dst.creature_name;
 else
  target_elements:=case when dst.creature_name='Duardin' then '["fogo","terra"]'::jsonb else '["terra"]'::jsonb end;
 end if;
 if dst.hp_remaining is distinct from host_hp then
  update public.chaotic_preview_3x3_hp_wallets set hp_remaining=host_hp,damage_events=damage_events+1
  where lobby_id=r and actor_id=h and position=4;
 end if;
 if arm_host then
  update public.chaotic_game_nodes set data=data||'{"equipamentos":[null,null,null,"gear-host-205",null,null]}'::jsonb
  where user_id=h and node_path='decks/3x3_slot_1';
  update public.chaotic_game_nodes set data=data||
   '[{"id":"gear-host-205","tipoCarta":"Equipamento","nome":"Bomba de Fogo"}]'::jsonb
  where user_id=h and node_path='album';
 end if;

 perform set_config('request.jwt.claim.sub',g::text,true);
 update public.chaotic_preview_3x3_attack_wallets set last_draw_turn=t
 where lobby_id=r and actor_id=g returning * into wallet;
 if not found then
  insert into public.chaotic_preview_3x3_attack_wallets
   (lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards) values(r,g,1,t,t,3) returning * into wallet;
 end if;
 points:=3+(t-wallet.prepared_turn)/2-wallet.spent_points;
 select coalesce(max(a.card_slot),0)+1 into card_slot
 from public.chaotic_preview_3x3_attack_hand a where a.lobby_id=r and a.actor_id=g;
 insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact)
  values(r,t,g,h,4,4,src.creature_instance_id,dst.creature_instance_id,4,4,src.hp_remaining,host_hp);
 insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
   catalog_attack_id,attack_name,base_damage,attack_cost,attacker_slot,defender_id,defender_slot,
   defender_hp_before,defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(r,t,g,1,card_slot,instance,attack_id,attack_name,damage,cost,4,h,4,
   host_hp,greatest(0,host_hp-damage),least(host_hp,damage),host_hp<=damage);
 insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
  values(r,g,card_slot,instance,card_slot,'hand');
 insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid,hand_verified)
  values(r,t,g,instance,card_slot,attack_id,cost,points,true,points-cost,true);
 if attack_id='106' then perform public.chaotic_spend_preview_3x3_viper(r,t);
 else perform public.chaotic_spend_preview_3x3_attack(r,t);end if;
 perform public.chaotic_open_preview_3x3_defense_window(r,t);
 insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,attack_instance_id,catalog_attack_id,
   attack_name,base_damage,fire_component,water_component,earth_component,air_component,special_resolution,
   attacker_hp_at_contact,defender_hp_at_contact)
  values(r,t,g,h,4,4,instance,attack_id,attack_name,damage,5*(acid or fire)::integer,5*acid::integer,5*vine::integer+10*sonar::integer,10*sonar::integer,
   case when fire then 'six_sided_base_multiplier' else 'none' end,src.hp_remaining,host_hp);
 insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(r,t,g,h,4,4,src.creature_instance_id,dst.creature_instance_id,src.creature_name,dst.creature_name,
   source_elements,target_elements,
   acid and source_elements?'fogo',acid and source_elements?'agua',(vine or sonar) and source_elements?'terra',sonar and source_elements?'ar');
 perform set_config('request.jwt.claim.sub',h::text,true);
 if arm_host then
  perform public.chaotic_reserve_preview_3x3_bomb_205(r,t,'gear-host-205');
 else
  perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,t);
 end if;
 if hold_defense then
  perform set_config('request.jwt.claim.sub',g::text,true);
  return;
 end if;
 if defense_choice is null and attack_id='105'
  and to_regprocedure('public.chaotic_preview_duardin_105_decline(uuid,integer)') is not null then
  if exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks p
   where p.lobby_id=r and p.turn_no=t and p.defender_id=h
    and ((p.equipment_status='no_equipment_in_slot' and p.equipment_instance_id is null)
     or chaotic_internal.vento_105_has_revealed_bomb(p))) then
   decline_105:=public.chaotic_preview_duardin_105_options(r,t)->>'supported'='true';
  end if;
 end if;
 if decline_105 then
  perform public.chaotic_preview_duardin_105_decline(r,t);
 elsif defense_choice is null then
  if to_regprocedure('chaotic_internal.duardin_owned_defense_response(uuid,integer,text,text)') is not null then
   offer:=chaotic_internal.duardin_owned_defense_response(r,t,attack_id);
  end if;
  if offer->>'status'='awaiting_choice' then
   perform chaotic_internal.duardin_owned_defense_response(r,t,attack_id,'pass');
  else
   perform public.chaotic_pass_preview_3x3_defense(r,t);
  end if;
 elsif acid then
  perform public.chaotic_preview_duardin_101_protection(r,t,defense_choice);
 elsif attack_id='105' then
  perform public.chaotic_preview_duardin_105_choose(r,t,defense_choice);
 else
  perform public.chaotic_preview_duardin_fallen_allies_protection(r,t,defense_choice);
 end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 if reflection_choice is not null then
  if acid then perform public.chaotic_preview_duardin_101_reflection(r,t,reflection_choice);
  elsif attack_id='105' then perform public.chaotic_preview_duardin_105_reflection(r,t,reflection_choice);
  else perform public.chaotic_preview_duardin_fallen_allies_reflection(r,t,reflection_choice);end if;
 end if;
end;
$setup$;

create function pg_temp.prepare_3x3_second_viper(r uuid,h uuid,g uuid,host_hp integer default 5)
returns void language plpgsql as $setup$
begin
 perform pg_temp.prepare_3x3_second_bomb_attack(r,h,g,host_hp,'106',true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
end;
$setup$;

\if :{?bomb_viper_seed_only}
\else
\if :{?bomb_viper_concurrency}
select pg_temp.prepare_3x3_bomb_viper(:'lobby',:'host',:'guest',hold_defense=>true);
commit;
\else
do $cases$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 dmg public.chaotic_preview_3x3_training_damage_events;
 dst public.chaotic_preview_3x3_hp_wallets;
 pending jsonb;
 targets jsonb;
 chosen jsonb;
 remaining integer;
 cost integer;
 outcome public.chaotic_preview_3x3_training_outcomes;
begin
 for s in select * from (values
  (5,25,'pass',true,false,true),
  (10,25,'pass',true,false,true),
  (15,25,'pass',true,false,false),
  (5,25,'duardin_proteger',true,false,false),
  (5,25,'duardin_refletir',true,true,false),
  (5,25,'duardin_refletir',false,false,true)
 ) v(hp,hp_att,choice,terminal,attacker_terminal,has_pending)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_bomb_viper(r,h,g,s.hp,s.hp_att,s.choice,s.terminal,s.attacker_terminal);
  remaining:=greatest(0,s.hp+5-case when s.choice='duardin_proteger' then 0 else 15 end);
  cost:=case s.choice when 'duardin_proteger' then 1 when 'duardin_refletir' then 2 else 0 end;
  if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
      where lobby_id=r and actor_id=g and position=4)<>s.hp
  then raise exception 'The equipment reservation changed HP before settlement';end if;
  dmg:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
  select * into dst from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4;
  if dmg.hp_before is distinct from s.hp+5 or dmg.hp_after is distinct from remaining
   or dst.hp_remaining is distinct from remaining or dst.hp_max is distinct from dst.hp_initial+5
   or dst.bomb_205_revealed_turn is distinct from 1
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2-cost
   or (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r)<>1
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
   or dmg is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,1)
   or (remaining=0) is distinct from exists(select 1 from public.chaotic_preview_3x3_training_knockouts
     where lobby_id=r and defender_id=g and defender_slot=4 and hp_before=s.hp+5)
   or (remaining>0 and cost=0) is distinct from exists(select 1 from public.chaotic_preview_3x3_poison_statuses
     where lobby_id=r and actor_id=g and position=4)
  then raise exception 'Incorrect Viper settlement for %: %, %',s,row_to_json(dmg),row_to_json(dst);end if;
  perform chaotic_internal.assert_duardin_3x3_champion(dst);

  pending:=public.chaotic_get_preview_3x3_bomb_205(r);
  if (pending is not null) is distinct from s.has_pending then
   raise exception 'Incorrect target phase: %, %',s,pending;
  end if;
  if s.has_pending then
   if pending->>'status' is distinct from 'awaiting_target' or pending->>'owner_id' is distinct from g::text
    or pending->>'candidates' is not null
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   then raise exception 'A pending Bomb exposed targets or finalized the match early';end if;
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_pass_turn(%L,1)',r),'Conclua o efeito');
   perform pg_temp.expect_3x3_bomb_error(format(
    'insert into public.chaotic_preview_3x3_training_outcomes(lobby_id,decided_turn,winner_id,defeated_id)
     values(%L,1,%L,%L)',r,h,g),'exige a liquidação da Bomba');
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_target_preview_3x3_bomb_205(%L,1,%L,5)',r,h),'Somente o dono');
   perform set_config('request.jwt.claim.sub',g::text,true);
   targets:=public.chaotic_get_preview_3x3_bomb_205(r)->'candidates';
   if jsonb_array_length(targets)<>(case when s.terminal then 3 else 4 end)
    or targets @> jsonb_build_array(jsonb_build_object('actor_id',g,'slot',4))
   then raise exception 'Incorrect living target list: %',targets;end if;
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_target_preview_3x3_bomb_205(%L,1,%L,4)',r,g),'campeão vivo');
   chosen:=public.chaotic_target_preview_3x3_bomb_205(r,1,case when s.terminal then h else g end,5);
   if chosen->>'status' is distinct from 'target_selected'
    or chosen is distinct from public.chaotic_target_preview_3x3_bomb_205(r,1,case when s.terminal then h else g end,5)
   then raise exception 'The chosen target was lost on replay: %',chosen;end if;
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_target_preview_3x3_bomb_205(%L,1,%L,6)',r,h),'já foi escolhido');
  elsif s.attacker_terminal then
   select * into outcome from public.chaotic_preview_3x3_training_outcomes where lobby_id=r;
   if outcome.lobby_id is null or outcome.winner_id is not null or not outcome.duardin_reflection
   then raise exception 'Simultaneous knockouts without a living target must still settle as a draw';end if;
  end if;
 end loop;
end;
$cases$;

do $allied_protection$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 dmg public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,slot=>5,attack_id=>'106',terminal=>false);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_preview_duardin_fallen_allies_protection(%L,1,%L)',r,'duardin_refletir'),
  'Contra-ataque 113/114 indisponível');
 perform public.chaotic_preview_duardin_fallen_allies_protection(r,1,'duardin_proteger');
 perform set_config('request.jwt.claim.sub',h::text,true);
 dmg:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 if dmg.defender_slot<>5 or dmg.hp_before<>10 or dmg.hp_after<>10 or dmg.duardin_prevented_damage<>15
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>1
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
 then raise exception 'Duardin did not preserve the equipped ally with one token';end if;
end;
$allied_protection$;

do $unreserved$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,attack_id=>'106');
 perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
 perform public.chaotic_pass_preview_3x3_defense(r,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',r),'somente defensor SEM equipamento');
end;
$unreserved$;

create function pg_temp.reject_bomb_viper_knockout() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética ao registrar nocaute';
end;
$trigger$;
create trigger test_reject_bomb_viper_knockout before insert on public.chaotic_preview_3x3_training_knockouts
 for each row execute function pg_temp.reject_bomb_viper_knockout();
do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and training_damage_applied)
 then raise exception 'Failed knockout left the Bomb reveal, damage or target phase committed';end if;
end;
$rollback$;
set constraints all immediate;
select 'PASS: 9 Bomb 205 / Viper 106 cases for HP bonus, real knockout, living targets, reflection, protection and rollback' as result;
\endif
\endif
\endif
\if :{?bomb_viper_concurrency}
\else
\if :{?bomb_viper_seed_only}
\else
rollback;
\endif
\endif
