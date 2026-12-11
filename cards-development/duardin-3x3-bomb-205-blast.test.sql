-- Only in a disposable training database. The seed opens a transaction.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

\if :{?bomb_blast_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 receipt jsonb;
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,attacker_terminal=>true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
 receipt:=public.chaotic_target_preview_3x3_bomb_205(r,1,h,4);
 if receipt->>'status' is distinct from 'target_selected'
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>25
 then raise exception 'The original targeting phase failed before the missing settlement';end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_pass_turn(%L,1)',r),'Conclua o efeito');
 raise exception 'RED: o alvo final foi escolhido, mas permanece com 25 HP e o treino não consegue concluir a explosão';
end;
$red$;
\else
create function pg_temp.prepare_3x3_blast(
 r uuid,h uuid,g uuid,hp_att integer default 25,host_terminal boolean default true,
 guest_terminal boolean default true,host_leader_slot integer default null,owner_slot integer default 4
) returns void language plpgsql as $setup$
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp_att=>hp_att,terminal=>guest_terminal,
  attacker_terminal=>host_terminal,host_leader_slot=>host_leader_slot,owner_slot=>owner_slot);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
end;
$setup$;

\if :{?bomb_blast_concurrency}
select pg_temp.prepare_3x3_blast(:'lobby',:'host',:'guest',
 host_leader_slot=>case when :'blast_reaction'='duardin_proteger' then 4 end);
select public.chaotic_target_preview_3x3_bomb_205(:'lobby',1,:'host',4,1);
commit;
\else
do $cases$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 actor uuid;
 target_id uuid;
 choice jsonb;
 receipt jsonb;
 before_hp integer;
 after_hp integer;
 source_tokens integer;
begin
 for s in select * from (values
  ('draw',25,true,true,null::integer,4,false,'pass',true),
  ('survivor',40,true,true,null,4,false,'pass',true),
  ('own-protection',25,true,true,4,4,false,'duardin_proteger',true),
  ('ally-protection',25,false,true,5,4,false,'duardin_proteger',true),
  ('ongoing',25,false,false,null,4,false,'pass',false),
  ('friendly-protection',25,true,false,null,5,true,'duardin_proteger',false),
  ('friendly-damage',25,true,false,null,5,true,'pass',false),
  ('no-tokens',25,true,true,4,4,false,'pass',true)
 ) v(test,hp_att,host_terminal,guest_terminal,host_leader_slot,owner_slot,friendly,response,finished)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_blast(r,h,g,s.hp_att,s.host_terminal,s.guest_terminal,s.host_leader_slot,s.owner_slot);
  target_id:=case when s.friendly then g else h end;
  select hp_remaining into before_hp from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=r and actor_id=target_id and position=4;
  if s.test='no-tokens' then
   update public.chaotic_preview_3x3_allies set remaining_tokens=0 where lobby_id=r and actor_id=h and position=4;
  end if;
  select remaining_tokens into source_tokens from public.chaotic_preview_3x3_allies
  where lobby_id=r and actor_id=target_id and position=coalesce(s.host_leader_slot,4);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'pass'),'Escolha primeiro');
  choice:=public.chaotic_target_preview_3x3_bomb_205(r,1,target_id,4,1);
  if choice->>'status' is distinct from 'target_selected' then raise exception 'Missing target phase';end if;
  if s.response='duardin_proteger' and not s.friendly then
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'pass'),'Somente o controlador');
  end if;
  actor:=case when s.test in('draw','no-tokens') then g else target_id end;
  perform set_config('request.jwt.claim.sub',actor::text,true);
  if s.test='no-tokens' then
   perform set_config('request.jwt.claim.sub',h::text,true);
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'duardin_proteger'),'indisponível');
   perform set_config('request.jwt.claim.sub',g::text,true);
  end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'duardin_refletir'),'apenas proteção ou recusa');
  receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,1,1,s.response);
  after_hp:=greatest(0,before_hp-case when s.response='pass' then 25 else 0 end);
  if receipt->>'status' is distinct from 'settled' or receipt->>'hp_after' is distinct from after_hp::text
   or receipt->>'draw' is distinct from (s.test in('draw','no-tokens'))::text
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
    where lobby_id=r and actor_id=target_id and position=4) is distinct from after_hp
   or (select count(*) from public.chaotic_preview_duardin_105_knockouts(r) where catalog_attack_id='205')
     is distinct from (after_hp=0)::integer::bigint
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=target_id and position=coalesce(s.host_leader_slot,4))
     is distinct from source_tokens-(s.response='duardin_proteger')::integer
   or (select status='finished' from public.chaotic_match_turns where lobby_id=r) is distinct from s.finished
   or receipt is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,1,1,s.response)
   or (select count(*) from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
     is distinct from s.finished::integer::bigint
  then raise exception 'Incorrect Bomb settlement for %: %',s,receipt;end if;
  if s.finished and after_hp>0 and receipt->>'winner_id' is distinct from h::text
  then raise exception 'Expected the surviving host to win after the explosion';end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,
   case when s.response='pass' then 'duardin_proteger' else 'pass' end),'já foi liquidada');
  if not s.finished and s.test='ongoing' then
   perform set_config('request.jwt.claim.sub',h::text,true);
   if (public.chaotic_pass_turn(r,1)).turn_no<>2 then raise exception 'Settled Bomb blocked the next turn';end if;
   if receipt is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,1,1,s.response)
   then raise exception 'The client lost the combat receipt after advancing a turn';end if;
  end if;
 end loop;
end;
$cases$;

do $chain$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 first_blast jsonb;
 next_blast jsonb;
begin
 -- The first revealed Bomb survives a paid Viper with 5 HP. A real pass
 -- starts the opposing turn, where a second paid Viper defeats its carrier.
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>15,terminal=>false,attacker_terminal=>true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform public.chaotic_pass_turn(r,1);
 update public.chaotic_preview_3x3_hp_wallets set hp_remaining=5,damage_events=damage_events+1
 where lobby_id=r and actor_id=h and position=4;
 update public.chaotic_game_nodes set data=data||'{"equipamentos":[null,null,null,"gear-host-205",null,null]}'::jsonb
 where user_id=h and node_path='decks/3x3_slot_1';
 update public.chaotic_game_nodes set data=data||
  '[{"id":"gear-host-205","tipoCarta":"Equipamento","nome":"Bomba de Fogo"}]'::jsonb
 where user_id=h and node_path='album';

 perform set_config('request.jwt.claim.sub',g::text,true);
 insert into public.chaotic_preview_3x3_attack_wallets
  (lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards) values(r,g,1,2,2,3);
 insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact)
  values(r,2,g,h,4,4,'G4','H4',4,4,5,5);
 insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
   catalog_attack_id,attack_name,base_damage,attack_cost,attacker_slot,defender_id,defender_slot,
   defender_hp_before,defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(r,2,g,1,1,'chain-viper','106','Armadilha de Víbora',15,3,4,h,4,5,0,5,true);
 insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
  values(r,g,1,'chain-viper',1,'hand');
 insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid,hand_verified)
  values(r,2,g,'chain-viper',1,'106',3,3,true,0,true);
 perform public.chaotic_spend_preview_3x3_viper(r,2);
 perform public.chaotic_open_preview_3x3_defense_window(r,2);
 insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,attack_instance_id,catalog_attack_id,
   attack_name,base_damage,fire_component,water_component,earth_component,air_component,special_resolution,
   attacker_hp_at_contact,defender_hp_at_contact)
  values(r,2,g,h,4,4,'chain-viper','106','Armadilha de Víbora',15,0,0,0,0,'none',5,5);
 insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(r,2,g,h,4,4,'G4','H4','Duardin','Johnes','["fogo","terra"]','["terra"]',false,false,false,false);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,2,'gear-host-205');
 perform public.chaotic_pass_preview_3x3_defense(r,2);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,g,4,1);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_respond_preview_3x3_bomb_205(%L,2,1,%L)',r,'pass'),'Somente o controlador');
 perform set_config('request.jwt.claim.sub',g::text,true);
 first_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass');
 if first_blast->>'next_blast_no' is distinct from '2' or first_blast->>'hp_after' is distinct from '0'
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'The lethal first explosion finalized before the earlier Bomb: %',first_blast;end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 next_blast:=public.chaotic_get_preview_3x3_bomb_205(r);
 if next_blast->>'blast_no' is distinct from '2' or next_blast->>'owner_id' is distinct from g::text
  or jsonb_array_length(next_blast->'candidates')<>2
 then raise exception 'Incorrect next Bomb or living targets: %',next_blast;end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,g,5,2);
 next_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,2,2,'pass');
 if next_blast->>'hp_after' is distinct from '15' or next_blast->>'winner_id' is distinct from g::text
  or (select bomb_205_blast_no from public.chaotic_preview_3x3_training_outcomes where lobby_id=r) is distinct from 2::smallint
  or (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r)<>2
 then raise exception 'The second genuine Bomb did not settle the final outcome: %',next_blast;end if;
 if first_blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass')
 then raise exception 'The first explosion receipt changed after the chain';end if;
end;
$chain$;

create function pg_temp.reject_bomb_blast_result() returns trigger language plpgsql as $trigger$
begin
 if new.bomb_205_blast_no is not null then raise exception 'Falha sintética após a resposta da Bomba';end if;
 return new;
end;
$trigger$;
create trigger test_reject_bomb_blast_result before insert on public.chaotic_preview_3x3_training_outcomes
 for each row execute function pg_temp.reject_bomb_blast_result();
do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_blast(r,h,g,host_leader_slot=>4);
 perform public.chaotic_target_preview_3x3_bomb_205(r,1,h,4,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'duardin_proteger'),'Falha sintética');
 if (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=h and position=4)<>2
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and resolution_choice is not null)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'Failed result left a token debit or receipt committed';end if;
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_respond_preview_3x3_bomb_205(%L,1,1,%L)',r,'pass'),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>25
  or (select status from public.chaotic_match_turns where lobby_id=r) is distinct from 'active'
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and hp_after is not null)
 then raise exception 'Failed result left damage or a knockout committed';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 10 Bomb 205 3x3 blast cases for protection, refusal, friendly damage, chain, knockout, draw and rollback' as result;
\endif
\endif
\if :{?bomb_blast_concurrency}
\else
rollback;
\endif
