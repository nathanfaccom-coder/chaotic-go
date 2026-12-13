-- Run only in a disposable 1x1 training database.
begin;

-- These fixtures also run against earlier combat pilots.
create function pg_temp.begin_duardin_1x1(r uuid,t integer)
returns jsonb language plpgsql as $fixture$
begin
 if to_regprocedure('public.chaotic_begin_preview_duardin_1x1(uuid,integer)') is not null then
  return public.chaotic_begin_preview_duardin_1x1(r,t);
 end if;
 return public.chaotic_apply_preview_hp_projection(r,t);
end;
$fixture$;

create function pg_temp.seed_viper_1x1(
 r uuid,h uuid,g uuid,p_host text default 'Johnes',p_guest text default 'Duardin',p_bomb_on text default null,
 p_captured_guest boolean default false
) returns void language plpgsql as $setup$
declare
 player uuid;
 champion text;
 instance text;
 t integer:=1;
begin
 insert into auth.users(id) select id from unnest(array[h,g]) ids(id)
  where not p_captured_guest or id<>g;
 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
 values(r,upper(right(r::text,12)),h,g,'1x1','ready');
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_start_match(r);
 foreach player in array array[h,g] loop
  champion:=case when player=h then p_host else p_guest end;
  instance:=case when player=h then 'host-unit' else 'guest-unit' end;
  if player<>g or not p_captured_guest then
   insert into public.chaotic_game_nodes(user_id,node_path,data) values
   (player,'album',jsonb_build_array(jsonb_build_object('id',instance,'tipoCarta','Criatura',
    'nome',champion,'tribo','Azul','tipoClasse',case when champion='Duardin' then 'Líder' else 'Subordinado' end,
    'stats','{"c":70,"p":50,"s":65,"v":40,"e":60}'::jsonb))),
   (player,'decks/1x1_1',jsonb_build_object('criaturas',jsonb_build_array(null,null,null,null,null,instance)));
   if champion='Duardin' and to_regclass('chaotic_internal.duardin_combat_legacy_copies') is not null then
    insert into chaotic_internal.duardin_combat_legacy_copies(owner_id,creature_instance_id,dna)
     values(player,instance,'{"c":70,"p":50,"s":65,"v":40,"e":60}');
   end if;
  end if;
  if p_bomb_on=(case when player=h then 'host' else 'guest' end) then
   update public.chaotic_game_nodes set data=data||'[{"id":"fire-bomb","tipoCarta":"Equipamento","nome":"Bomba de Fogo"}]'::jsonb
   where user_id=player and node_path='album';
   update public.chaotic_game_nodes set data=data||'{"equipamentos":[null,null,null,null,null,"fire-bomb"]}'::jsonb
   where user_id=player and node_path='decks/1x1_1';
  end if;
  perform set_config('request.jwt.claim.sub',player::text,true);
  perform public.chaotic_declare_combat_action(r,t,'creature',1,6);
  perform public.chaotic_place_preview_creature(r,t);
  perform public.chaotic_capture_preview_loadout(r,t);
  perform public.chaotic_pass_turn(r,t);
  t:=t+1;
 end loop;
 insert into public.chaotic_preview_room_locations(lobby_id,selected_by,selected_turn,source_deck_slot,
  source_card_slot,location_instance_id,catalog_location_id,location_name,attribute_code)
 values(r,h,1,1,1,'test-location',501,'Cidade de Kiru','s');
 update public.chaotic_game_nodes set data=data||'{"ataques":["viper-one","viper-two","vento-one"]}'::jsonb
 where user_id=h and node_path='decks/1x1_1';
 update public.chaotic_game_nodes set data=data||
  '[{"id":"viper-one","tipoCarta":"Ataque","nome":"Armadilha de Víbora","quantidade":1},
    {"id":"viper-two","tipoCarta":"Ataque","nome":"Armadilha de Víbora","quantidade":1},
    {"id":"vento-one","tipoCarta":"Ataque","nome":"Vento Forte","quantidade":1}]'::jsonb
 where user_id=h and node_path='album';
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_prepare_preview_hp(r,3);
 perform public.chaotic_prepare_preview_hand(r,3);
end;
$setup$;

create function pg_temp.finish_1x1_training_burst(r uuid,h uuid,g uuid,t integer)
returns public.chaotic_preview_individual_damage language plpgsql as $burst$
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_pass_preview_burst(r,t);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_open_preview_burst_priority(r,t);
 perform public.chaotic_pass_preview_burst_priority(r,t);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_pass_preview_burst_priority(r,t);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_prepare_preview_burst_order(r,t);
 return public.chaotic_calculate_individual_preview(r,t);
end;
$burst$;

create function pg_temp.prepare_viper_1x1_hit(
 r uuid,h uuid,g uuid,t integer default 3,p_slot integer default 1,p_ready boolean default true
) returns void language plpgsql as $setup$
declare
 spent jsonb;
 hit public.chaotic_preview_individual_damage;
begin
 perform set_config('request.jwt.claim.sub',h::text,true);
 if t<>3 then perform public.chaotic_sync_preview_hand(r,t);end if;
 perform public.chaotic_declare_combat_action(r,t,'attack',1,p_slot);
 perform public.chaotic_capture_preview_attack(r,t);
 perform public.chaotic_open_preview_clash(r,t);
 spent:=public.chaotic_spend_preview_attack(r,t);
 if spent->>'spent_cost' is distinct from (case when p_slot=3 then '1' else '3' end)
 then raise exception 'Expected authentic payment, got %',spent;end if;
 perform public.chaotic_open_preview_burst(r,t);
 if not p_ready then return;end if;
 hit:=pg_temp.finish_1x1_training_burst(r,h,g,t);
 if hit.cost_status is distinct from 'test_spent' or hit.preview_subtotal is distinct from
  (case when p_slot=3 then 5 else 15 end)
 then raise exception 'Incorrect authoritative damage preview: %',row_to_json(hit);end if;
end;
$setup$;

\if :{?viper_1x1_seed_only}
\else
\if :{?viper_1x1_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 answer jsonb;
begin
 perform pg_temp.seed_viper_1x1(r,h,g);
 perform pg_temp.prepare_viper_1x1_hit(r,h,g);
 if pg_temp.begin_duardin_1x1(r,3)->>'raw_damage' is distinct from '15'
 then raise exception 'Missing authentic Viper damage quote';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 answer:=public.chaotic_respond_preview_duardin_1x1(r,3,'pass');
 if answer->>'hp_after' is distinct from '55' then
  raise exception 'Unexpected original settlement: %',answer;
 end if;
 if to_regclass('public.chaotic_preview_1x1_viper_statuses') is null then
  raise exception 'RED: the authentic Viper hit lowered Duardin from 70 HP to 55 HP without a poison record';
 end if;
end;
$red$;
\else
\if :{?viper_1x1_concurrency}
select pg_temp.seed_viper_1x1(:'lobby',:'host',:'guest');
select pg_temp.prepare_viper_1x1_hit(:'lobby',:'host',:'guest');
select pg_temp.begin_duardin_1x1(:'lobby',3);
commit;
\else

create function pg_temp.expect_viper_1x1_error(statement text,message text)
returns void language plpgsql
as $check$
begin
 begin execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',message,statement;
end;
$check$;

create function pg_temp.reject_viper_1x1_status() returns trigger language plpgsql
as $check$
begin
 if current_setting('duardin.test_reject_viper_1x1',true)='on' then
  raise exception 'Falha sintética no registro de veneno';
 end if;
 return new;
end;
$check$;
create trigger test_reject_viper_1x1_status before insert on public.chaotic_preview_1x1_viper_statuses
 for each row execute function pg_temp.reject_viper_1x1_status();

do $test$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
 answer jsonb;
 source_rec public.chaotic_preview_1x1_viper_statuses;
 victim_hp integer;
 attacker_hp integer;
 damage integer;
 reflected boolean;
 infected boolean;
 expected_tokens integer;
 visible integer;
begin
 for s in select * from (values
  ('Johnes','Duardin',70,70,2,'pass',null,1),
  ('Johnes','Duardin',70,70,2,'duardin_proteger',null,1),
  ('Johnes','Duardin',70,70,0,null,null,1),
  ('Johnes','Johnes',70,70,0,null,null,1),
  ('Johnes','Duardin',70,15,2,'pass',null,1),
  ('Johnes','Duardin',70,70,2,'duardin_refletir',null,1),
  ('Johnes','Duardin',30,70,2,'duardin_refletir',null,1),
  ('Johnes','Duardin',30,15,2,'duardin_refletir',null,1),
  ('Duardin','Duardin',70,70,2,'duardin_refletir','duardin_proteger',1),
  ('Johnes','Duardin',70,70,2,'pass',null,3)
 ) v(host_name,guest_name,host_hp,guest_hp,tokens,choice,reflection_choice,slot)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_viper_1x1(r,h,g,s.host_name,s.guest_name);
  update public.chaotic_preview_hp_wallets set hp_remaining=case when actor_id=h then s.host_hp else s.guest_hp end
  where lobby_id=r;
  update public.chaotic_preview_mugic_token_wallets set remaining_tokens=s.tokens where lobby_id=r and actor_id=g;
  perform pg_temp.prepare_viper_1x1_hit(r,h,g,p_slot=>s.slot);
  if exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)
  then raise exception 'Paying the attack applied poison before HP settlement';end if;
  damage:=case when s.slot=3 then 5 else 15 end;
  reflected:=s.choice is not distinct from 'duardin_refletir';
  victim_hp:=greatest(0,s.guest_hp-case when s.choice='duardin_proteger' then 0 else damage end);
  attacker_hp:=greatest(0,s.host_hp-case when reflected and s.reflection_choice is distinct from 'duardin_proteger'
    then 2*damage else 0 end);
  infected:=s.slot=1 and victim_hp>0 and victim_hp<s.guest_hp and attacker_hp>0;
  expected_tokens:=s.tokens-case when reflected then 2 when s.choice='duardin_proteger' then 1 else 0 end;

  answer:=pg_temp.begin_duardin_1x1(r,3);
  if s.choice is not null then
   if answer->>'status' is distinct from 'awaiting_choice' or answer->>'raw_damage' is distinct from damage::text
   then raise exception 'Missing 1x1 damage choice: %',answer;end if;
   perform set_config('request.jwt.claim.sub',g::text,true);
   if s.slot=1 and s.choice='pass' and victim_hp>0 then
    update public.chaotic_preview_attack_wallets set spent_points=2 where lobby_id=r and actor_id=h;
    perform pg_temp.expect_viper_1x1_error(format(
     'select public.chaotic_respond_preview_duardin_1x1(%L,3,%L)',r,s.choice),'origem paga e verificada');
    update public.chaotic_preview_attack_wallets set spent_points=3 where lobby_id=r and actor_id=h;
   end if;
   answer:=public.chaotic_respond_preview_duardin_1x1(r,3,s.choice);
   if s.reflection_choice is not null then
    if answer->>'status' is distinct from 'awaiting_reflection'
    then raise exception 'Missing reflected choice: %',answer;end if;
    perform set_config('request.jwt.claim.sub',h::text,true);
    perform set_config('duardin.test_reject_viper_1x1','on',true);
    perform pg_temp.expect_viper_1x1_error(format(
     'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,3,%L)',r,s.reflection_choice),'Falha sintética');
    perform set_config('duardin.test_reject_viper_1x1','off',true);
    if (select count(*) from public.chaotic_preview_mugic_token_wallets
         where lobby_id=r and remaining_tokens=2)<>2
     or exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)
     or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=r)
     or exists(select 1 from chaotic_internal.duardin_1x1_reflections where lobby_id=r)
     or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=r and actor_id=g)<>2
     or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>s.guest_hp
    then raise exception 'Failed source write left changes from the reflection';end if;
    answer:=public.chaotic_respond_preview_duardin_1x1_reflection(r,3,s.reflection_choice);
   end if;
  end if;

  if answer->>'hp_after' is distinct from victim_hp::text
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=h) is distinct from attacker_hp
   or (select count(*) from public.chaotic_preview_hp_events where lobby_id=r)<>1
   or (select count(*) from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)<>infected::integer
   or (s.guest_name='Duardin' and (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
       where lobby_id=r and actor_id=g) is distinct from expected_tokens)
  then raise exception 'Wrong Viper settlement for %: %',s,answer;end if;
  if infected then
   select * into strict source_rec from public.chaotic_preview_1x1_viper_statuses where lobby_id=r;
   if (source_rec.victim_id,source_rec.victim_creature_instance_id,source_rec.source_turn,
      source_rec.source_attacker_id,source_rec.source_attack_instance_id)
    is distinct from (g,'guest-unit',3,h,'viper-one')
   then raise exception 'Incorrect poison provenance: %',row_to_json(source_rec);end if;
  end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  if s.guest_name='Duardin' then
   if pg_temp.begin_duardin_1x1(r,3) is distinct from answer
   then raise exception 'The attack replay returned a different receipt';end if;
  else
   perform pg_temp.expect_viper_1x1_error(
    format('select pg_temp.begin_duardin_1x1(%L,3)',r),'já acumulado');
  end if;
  if infected and s.choice='pass' then
   execute 'set local role authenticated';
   select count(*) into visible from public.chaotic_preview_1x1_viper_statuses where lobby_id=r;
   if visible<>0 then raise exception 'Poison visible to attacker';end if;
   perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
   select count(*) into visible from public.chaotic_preview_1x1_viper_statuses where lobby_id=r;
   if visible<>0 then raise exception 'Poison visible outside the room';end if;
   perform set_config('request.jwt.claim.sub',g::text,true);
   select count(*) into visible from public.chaotic_preview_1x1_viper_statuses where lobby_id=r;
   if visible<>1 or has_table_privilege('public.chaotic_preview_1x1_viper_statuses','INSERT')
    or has_table_privilege('public.chaotic_preview_1x1_viper_statuses','UPDATE')
    or has_table_privilege('public.chaotic_preview_1x1_viper_statuses','DELETE')
   then raise exception 'Victim visibility or source write privileges are incorrect';end if;
   execute 'reset role';
  end if;
 end loop;
end;
$test$;

do $second_hit$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 ticks_enabled boolean:=to_regprocedure('public.chaotic_preview_duardin_1x1_viper_turn(uuid,integer)') is not null;
 calculation_blocked boolean:=false;
begin
 perform pg_temp.seed_viper_1x1(r,h,g);
 begin
  perform pg_temp.prepare_viper_1x1_hit(r,h,g,p_ready=>false);
  begin
   perform public.chaotic_calculate_individual_preview(r,3);
  exception when raise_exception then
   if sqlerrm<>'Aguarde o defensor passar sua resposta Burst' then raise;end if;
   calculation_blocked:=true;
  end;
  if not calculation_blocked then
   perform pg_temp.expect_viper_1x1_error(
    format('select pg_temp.begin_duardin_1x1(%L,3)',r),'inspeção Burst incompleta');
  end if;
  if exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)
  then raise exception 'An unresolved Burst registered poison';end if;
  raise exception using errcode='ZV106';
 exception when sqlstate 'ZV106' then
  null; -- Roll back the intentionally incomplete Burst and the test payment.
 end;
 perform pg_temp.prepare_viper_1x1_hit(r,h,g);
 perform pg_temp.begin_duardin_1x1(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_respond_preview_duardin_1x1(r,3,'pass');
 for i in 3..8 loop
  perform set_config('request.jwt.claim.sub',case when i%2=1 then h::text else g::text end,true);
  if ticks_enabled and i%2=0 then
   perform public.chaotic_pass_turn_with_duardin_106(r,i,'{"6":"pass"}');
  else
   perform public.chaotic_pass_turn(r,i);
  end if;
 end loop;
 perform pg_temp.prepare_viper_1x1_hit(r,h,g,t=>9,p_slot=>2);
 perform pg_temp.begin_duardin_1x1(r,9);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_respond_preview_duardin_1x1(r,9,'pass');
 if (select count(*) from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)<>1
  or not exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r
   and source_turn=3 and source_attack_instance_id='viper-one')
  or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>(case when ticks_enabled then 25 else 40 end)
 then raise exception 'Second confirmed Viper hit did not preserve the first poison origin';end if;
 delete from public.chaotic_lobbies where id=r;
 if exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)
 then raise exception 'Deleting the training room left a Viper status';end if;
end;
$second_hit$;

select 'PASS: 11 Viper 1x1 cases with native payment, reactions, verified source, privacy and cleanup' as result;
\endif
\endif
\if :{?viper_1x1_concurrency}
\else
rollback;
\endif
\endif
