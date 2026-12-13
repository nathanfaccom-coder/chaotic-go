-- Run against the combined pilots in a disposable PostgreSQL database.
\set viper_1x1_seed_only 1
\ir duardin-1x1-viper.test.sql

create function pg_temp.seed_viper_1x1_turn(
 r uuid,h uuid,g uuid,p_extra_hp integer default 0,p_tokens integer default 2,
 p_guest text default 'Duardin',p_host text default 'Johnes'
) returns void language plpgsql
as $setup$
declare
 hit jsonb;
begin
 perform pg_temp.seed_viper_1x1(r,h,g,p_host,p_guest);
 if p_extra_hp>0 then
  update public.chaotic_preview_hp_wallets set hp_remaining=15+p_extra_hp
  where lobby_id=r and actor_id=g;
 end if;
 if p_guest='Duardin' then
  update public.chaotic_preview_mugic_token_wallets set remaining_tokens=p_tokens
  where lobby_id=r and actor_id=g;
 end if;
 perform pg_temp.prepare_viper_1x1_hit(r,h,g);
 hit:=pg_temp.begin_duardin_1x1(r,3);
 if hit->>'status'='awaiting_choice' then
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_respond_preview_duardin_1x1(r,3,'pass');
  perform set_config('request.jwt.claim.sub',h::text,true);
 end if;
 if not exists(select 1 from public.chaotic_preview_1x1_viper_statuses
  where lobby_id=r and victim_id=g and source_turn=3 and source_attack_instance_id='viper-one')
 then raise exception 'Expected authentic 1x1 poison source';end if;
 perform public.chaotic_pass_turn(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
end;
$setup$;

\if :{?viper_1x1_turn_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 hp integer;
begin
 perform pg_temp.seed_viper_1x1_turn(r,h,g,p_tokens=>0);
 perform public.chaotic_pass_turn(r,4);
 select hp_remaining into hp from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g;
 if hp is distinct from 50 then raise exception 'RED: vítima passou o turno com % HP em vez de 50',hp;end if;
end;
$red$;
\else
\if :{?viper_1x1_turn_concurrency}
select pg_temp.seed_viper_1x1_turn(:'lobby',:'host',:'guest',p_extra_hp=>5);
commit;
\else

create function pg_temp.expect_viper_1x1_turn_error(statement text,message text)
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
create function pg_temp.reject_viper_1x1_tick_receipt() returns trigger language plpgsql
as $check$
begin
 if current_setting('duardin.test_fail_viper_1x1_tick',true)='on' then
  raise exception 'Falha sintética no recibo do veneno 1x1';
 end if;
 return new;
end;
$check$;
create trigger test_reject_viper_1x1_tick_receipt
 before update of receipt on chaotic_internal.duardin_1x1_viper_ticks
 for each row execute function pg_temp.reject_viper_1x1_tick_receipt();

do $test$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
 offer jsonb;
 choices jsonb;
 result public.chaotic_match_turns;
 first_hp integer;
 final_hp integer;
 cost integer;
 terminal boolean;
 message jsonb;
begin
 for s in select * from (values
  ('Duardin',0,2,'duardin_proteger'),
  ('Duardin',0,2,'pass'),
  ('Duardin',0,0,null),
  ('Johnes',0,0,null),
  ('Duardin',5,1,'duardin_proteger'),
  ('Duardin',5,1,'pass'),
  ('Duardin',2,0,null)
 ) v(champion,extra_hp,tokens,choice)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_viper_1x1_turn(r,h,g,s.extra_hp,s.tokens,s.champion);
  first_hp:=case when s.extra_hp>0 then s.extra_hp else 55 end;
  cost:=case when s.choice='duardin_proteger' then 1 else 0 end;
  final_hp:=greatest(0,first_hp-case when cost=1 then 0 else 5 end);
  terminal:=final_hp=0;
  choices:=case when s.choice is null then '{}'::jsonb else jsonb_build_object('6',s.choice) end;
  offer:=public.chaotic_preview_duardin_1x1_viper_turn(r,4);
  if offer is distinct from jsonb_build_object('turn_no',4,'damage',5,'target_slots','[6]'::jsonb,'tokens',s.tokens)
   or exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>first_hp
  then raise exception 'Wrong quote or poison applied early: %, %',s,offer;end if;
  if s.tokens>0 then
   perform pg_temp.expect_viper_1x1_turn_error(format('select public.chaotic_pass_turn(%L,4)',r),'Escolha proteger ou recusar');
   if public.chaotic_preview_duardin_1x1_viper_turn(r,4) is distinct from offer
    or exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g and hp_remaining=first_hp)
   then raise exception 'Rejected legacy pass changed the offer, HP or poison ledger';end if;
  else
   perform pg_temp.expect_viper_1x1_turn_error(format(
    'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"6":"duardin_proteger"}'),'Proteção contra veneno 1x1 indisponível');
  end if;
  perform pg_temp.expect_viper_1x1_turn_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"6":"duardin_refletir"}'),'Reação inválida');
  perform pg_temp.expect_viper_1x1_turn_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"5":"duardin_proteger"}'),'Alvo inválido');
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_viper_1x1_turn_error(format(
   'select public.chaotic_preview_duardin_1x1_viper_turn(%L,4)',r),'Somente o jogador');
  perform pg_temp.expect_viper_1x1_turn_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,choices),'Aguarde sua vez');
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_viper_1x1_turn_error(format('select public.chaotic_pass_turn(%L,4)',r),'Você não participa');
  perform set_config('request.jwt.claim.sub',g::text,true);

  if terminal or cost=1 then
   perform set_config('duardin.test_fail_viper_1x1_tick','on',true);
   perform pg_temp.expect_viper_1x1_turn_error(format(
    'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,choices),'Falha sintética');
   perform set_config('duardin.test_fail_viper_1x1_tick','off',true);
   if exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)
    or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>first_hp
    or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=r and actor_id=g)<>s.tokens
    or not exists(select 1 from public.chaotic_match_turns where lobby_id=r and turn_no=4 and status='active')
   then raise exception 'Failure to write the receipt left a partial settlement';end if;
  end if;

  result:=case when s.choice is null then public.chaotic_pass_turn(r,4)
   else public.chaotic_pass_turn_with_duardin_106(r,4,choices) end;
  if result is distinct from public.chaotic_pass_turn_with_duardin_106(r,4,choices)
   or result.status is distinct from (case when terminal then 'finished' else 'active' end)
   or result.turn_no is distinct from (case when terminal then 4 else 5 end)
   or (select count(*) from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)<>1
   or not exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks
     where lobby_id=r and turn_no=4 and victim_id=g and victim_creature_instance_id='guest-unit'
      and choice is not distinct from s.choice and hp_before=first_hp and hp_after=final_hp)
   or not exists(select 1 from public.chaotic_preview_hp_wallets
     where lobby_id=r and actor_id=g and hp_remaining=final_hp and projected_hits=2-cost)
   or (s.champion='Duardin' and (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
       where lobby_id=r and actor_id=g) is distinct from s.tokens-cost)
   or (select count(*) from public.chaotic_preview_hp_events where lobby_id=r)<>1
   or (select count(*) from chaotic_internal.duardin_1x1_reflections where lobby_id=r)<>0
  then raise exception 'Invalid poison damage, choice or turn replay: %',s;end if;

  message:=public.chaotic_get_preview_1x1_viper_result(r);
  if terminal then
   if message is distinct from jsonb_build_object('turn_no',4,'winner_id',h,'defeated_id',g,'source_turn',3,'training_only',true)
    or exists(select 1 from public.chaotic_match_events where lobby_id=r and seq=5)
    or exists(select 1 from chaotic_internal.duardin_1x1_outcomes where lobby_id=r)
   then raise exception 'Poison outcome is incorrect: %',message;end if;
   perform set_config('request.jwt.claim.sub',h::text,true);
   if public.chaotic_get_preview_1x1_viper_result(r) is distinct from message
   then raise exception 'The other member cannot recover the poison outcome';end if;
   perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
   perform pg_temp.expect_viper_1x1_turn_error(format(
    'select public.chaotic_get_preview_1x1_viper_result(%L)',r),'restrito aos participantes');
   perform set_config('request.jwt.claim.sub',g::text,true);
  elsif message is not null then
   raise exception 'Living victim produced a terminal outcome';
  end if;

  if cost=1 and first_hp>5 then
   perform set_config('request.jwt.claim.sub',h::text,true);
   perform public.chaotic_pass_turn(r,5);
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform pg_temp.expect_viper_1x1_turn_error(format(
    'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"6":"pass"}'),'já liquidada');
   if result is distinct from public.chaotic_pass_turn_with_duardin_106(r,4,choices)
   then raise exception 'Original tick receipt changed after reconnect';end if;
   perform public.chaotic_pass_turn_with_duardin_106(r,6,'{"6":"pass"}');
   if (select count(*) from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)<>2
    or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>first_hp-5
    or (select count(*) from public.chaotic_preview_1x1_viper_statuses where lobby_id=r and source_turn=3)<>1
   then raise exception 'Protecting a tick removed poison for the next turn';end if;
  end if;
  delete from public.chaotic_lobbies where id=r;
  if exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)
  then raise exception 'Poison tick survived deletion of its room';end if;
 end loop;
end;
$test$;

do $combat_guard$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 pending jsonb;
 finished public.chaotic_match_turns;
begin
 perform pg_temp.seed_viper_1x1_turn(r,h,g,p_extra_hp=>5,p_host=>'Duardin');

 -- The victim must finish the Burst and the other player's Duardin choice
 -- before a lethal end-of-turn tick can conclude the match.
 update public.chaotic_game_nodes set data=data||'{"ataques":["viper-one","viper-two","vento-one"]}'::jsonb
 where user_id=g and node_path='decks/1x1_1';
 update public.chaotic_game_nodes set data=data||
  '[{"id":"viper-one","tipoCarta":"Ataque","nome":"Armadilha de Víbora"},
    {"id":"viper-two","tipoCarta":"Ataque","nome":"Armadilha de Víbora"},
    {"id":"vento-one","tipoCarta":"Ataque","nome":"Vento Forte"}]'::jsonb
 where user_id=g and node_path='album';
 perform public.chaotic_prepare_preview_hand(r,4);
 begin
  perform pg_temp.prepare_viper_1x1_hit(r,g,h,t=>4,p_ready=>false);
  perform pg_temp.expect_viper_1x1_turn_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"6":"pass"}'),'Finalize os dois passes');
  if exists(select 1 from chaotic_internal.duardin_1x1_viper_ticks where lobby_id=r)
  then raise exception 'Incomplete Burst still applied poison';end if;
  raise exception using errcode='ZV106';
 exception when sqlstate 'ZV106' then
  null; -- Rebuild the test attack with a completed Burst below.
 end;
 perform pg_temp.prepare_viper_1x1_hit(r,g,h,t=>4);
 pending:=pg_temp.begin_duardin_1x1(r,4);
 if pending->>'status' is distinct from 'awaiting_choice' then raise exception 'Expected opposing Duardin choice';end if;
 perform pg_temp.expect_viper_1x1_turn_error(format(
  'select public.chaotic_pass_turn_with_duardin_106(%L,4,%L)',r,'{"6":"pass"}'),'Aguarde a escolha');
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_respond_preview_duardin_1x1(r,4,'duardin_proteger');
 perform set_config('request.jwt.claim.sub',g::text,true);
 finished:=public.chaotic_pass_turn_with_duardin_106(r,4,'{"6":"pass"}');
 if finished.status is distinct from 'finished'
  or public.chaotic_get_preview_1x1_viper_result(r)->>'winner_id' is distinct from h::text
 then raise exception 'Choosing after the completed Burst did not record the poison victory';end if;
end;
$combat_guard$;

select 'PASS: 8 Viper 1x1 turn cases with protection, replay, knockout, rollback and Burst integrity' as result;
\endif
\endif
\if :{?viper_1x1_turn_concurrency}
\else
rollback;
\endif
