-- Run with psql -v ON_ERROR_STOP=1 in the disposable combined 1x1/3x3 training schema.
\set viper_1x1_seed_only 1
\ir duardin-1x1-viper.test.sql

create function pg_temp.prepare_duardin_1x1_paid_vento(
 r uuid,h uuid,g uuid,host_hp integer,guest_hp integer,
 two_duardin boolean default false,guest_tokens integer default 2,burst_ready boolean default true
) returns void language plpgsql as $setup$
begin
 perform pg_temp.seed_viper_1x1(r,h,g,case when two_duardin then 'Duardin' else 'Johnes' end);
 -- Start from wounded training wallets so the real five-point attack and
 -- its ten-point reflection can be lethal without fabricating attack damage.
 update public.chaotic_preview_hp_wallets set hp_remaining=case when actor_id=h then host_hp else guest_hp end
 where lobby_id=r;
 update public.chaotic_preview_mugic_token_wallets set remaining_tokens=guest_tokens where lobby_id=r and actor_id=g;
 perform pg_temp.prepare_viper_1x1_hit(r,h,g,p_slot=>3,p_ready=>burst_ready);
end;
$setup$;

\if :{?duardin_1x1_combined_concurrency}
\if :{?duardin_1x1_combined_reflection}
select pg_temp.prepare_duardin_1x1_paid_vento(:'lobby',:'host',:'guest',10,5,true);
select pg_temp.begin_duardin_1x1(:'lobby',3);
select set_config('request.jwt.claim.sub',:'guest',true);
select public.chaotic_respond_preview_duardin_1x1(:'lobby',3,'duardin_refletir');
\else
select pg_temp.prepare_duardin_1x1_paid_vento(:'lobby',:'host',:'guest',70,5);
select pg_temp.begin_duardin_1x1(:'lobby',3);
\endif
commit;
\else
create function pg_temp.expect_1x1_combined_error(statement text,message text)
returns void language plpgsql as $check$
begin
 begin
  execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',message,statement;
end;
$check$;

do $burst$
declare
 r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 offer jsonb; protected_receipt jsonb;
begin
 perform pg_temp.prepare_duardin_1x1_paid_vento(r,h,g,70,5,burst_ready=>false);
 perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_calculate_individual_preview(%L,3)',r),
  'Aguarde o defensor passar sua resposta Burst');
 perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_pass_turn(%L,3)',r),'Finalize os dois passes');
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=r)
 then raise exception 'Incomplete Burst opened the choice or wrote HP';end if;

 perform pg_temp.finish_1x1_training_burst(r,h,g,3);
 if to_regprocedure('public.chaotic_begin_preview_duardin_1x1(uuid,integer)') is not null then
  perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_pass_turn(%L,3)',r),'Resolva o dano de treino');
  perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_apply_preview_hp_projection(%L,3)',r),
   'Atualize o Chaotic GO');
  if not exists(select 1 from public.chaotic_match_turns where lobby_id=r and turn_no=3 and current_player=h)
   or exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=r)
   or (select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=r)<>75
  then raise exception 'Legacy pass or projection changed the paid hit before a choice';end if;
 end if;
 offer:=pg_temp.begin_duardin_1x1(r,3);
 if not offer @> '{"status":"awaiting_choice","raw_damage":5,"reflect_available":true}'::jsonb
  or not exists(select 1 from public.chaotic_preview_attack_hand where lobby_id=r and actor_id=h
   and card_slot=3 and attack_instance_id='vento-one' and draw_position between 1 and 3
   and card_state='spent' and spent_turn=3 and spent_reason='attack')
  or (select spent_points from public.chaotic_preview_attack_wallets where lobby_id=r and actor_id=h)<>1
 then raise exception 'Native attack payment or priority evidence diverged: %',offer;end if;
 perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_pass_turn(%L,3)',r),'Aguarde a escolha do Duardin');
 perform set_config('request.jwt.claim.sub',g::text,true);
 protected_receipt:=public.chaotic_respond_preview_duardin_1x1(r,3,'duardin_proteger');
 if not protected_receipt @> '{"status":"settled","hp_before":5,"hp_after":5,"duardin_prevented_damage":5}'::jsonb
 then raise exception 'Protection failed after the original Burst: %',protected_receipt;end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 if (public.chaotic_pass_turn(r,3)).turn_no<>4
  or public.chaotic_apply_preview_hp_projection(r,3) is distinct from protected_receipt
 then raise exception 'The turn did not advance or lost the protection receipt';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 if public.chaotic_respond_preview_duardin_1x1(r,3,'duardin_proteger') is distinct from protected_receipt
 then raise exception 'The defender lost the receipt after reconnect';end if;
 set local role authenticated;
 if not exists(select 1 from public.chaotic_preview_duardin_1x1_reactions e where lobby_id=r and turn_no=3 and e.receipt=protected_receipt)
 then raise exception 'The authenticated defender cannot recover the recorded receipt';end if;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=r)
 then raise exception 'A third party can read the native attack reaction';end if;
 reset role;
end;
$burst$;

create function pg_temp.reject_combined_outcome() returns trigger language plpgsql as $trigger$
begin
 if current_setting('duardin_test.reject_combined_outcome',true)='on' then
  raise exception 'Falha sintética no resultado combinado';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_combined_outcome before insert on chaotic_internal.duardin_1x1_outcomes
 for each row execute function pg_temp.reject_combined_outcome();

do $choices$
declare
 r uuid; h uuid; g uuid; s record; pending jsonb; receipt jsonb; winner uuid; host_choice boolean;
begin
 for s in select * from (values
  (70,5,2,'duardin_refletir',null,60,0,0,'attacker_won'),
  (70,70,2,'pass',null,70,65,2,null),
  (70,5,2,'pass',null,70,0,2,'attacker_won'),
  (70,70,1,'pass',null,70,65,1,null),
  (70,70,0,null,null,70,65,0,null),
  (70,70,2,'duardin_refletir',null,60,65,0,null),
  (10,70,2,'duardin_refletir',null,0,65,0,'defender_won'),
  (10,5,2,'duardin_refletir',null,0,0,0,'draw'),
  (10,5,2,'duardin_refletir','duardin_proteger',10,0,0,'attacker_won'),
  (10,5,2,'duardin_refletir','pass',0,0,0,'draw')
 ) v(host_hp,guest_hp,tokens,choice,counter,host_after,guest_after,tokens_after,terminal) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();host_choice:=s.counter is not null;
  perform pg_temp.prepare_duardin_1x1_paid_vento(r,h,g,s.host_hp,s.guest_hp,host_choice,s.tokens);
  if s.tokens=0 then
   receipt:=public.chaotic_apply_preview_hp_projection(r,3);
  else
   receipt:=pg_temp.begin_duardin_1x1(r,3);
  end if;
  if s.choice is not null then
   if not receipt @> jsonb_build_object('status','awaiting_choice','raw_damage',5,'reflect_available',s.tokens=2)
    or pg_temp.begin_duardin_1x1(r,3) is distinct from receipt
    or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=r)
   then raise exception 'Wrong initial choice or HP changed before settlement: %',receipt;end if;
   perform set_config('request.jwt.claim.sub',g::text,true);
   if s.tokens=1 then
    perform pg_temp.expect_1x1_combined_error(format(
     'select public.chaotic_respond_preview_duardin_1x1(%L,3,%L)',r,'duardin_refletir'),'sem fichas para reflexão');
   end if;
   receipt:=public.chaotic_respond_preview_duardin_1x1(r,3,s.choice);
  end if;
  if host_choice then
   pending:=receipt;
   if not pending @> '{"status":"awaiting_reflection","raw_damage":10}'::jsonb
    or public.chaotic_respond_preview_duardin_1x1(r,3,s.choice) is distinct from pending
   then raise exception 'Wrong reflected option or defender lost the pending state: %',pending;end if;
   perform set_config('request.jwt.claim.sub',h::text,true);
   if pg_temp.begin_duardin_1x1(r,3) is distinct from pending
   then raise exception 'Attacker lost the outstanding reflected option';end if;
   if to_regprocedure('public.chaotic_begin_preview_duardin_1x1(uuid,integer)') is not null then
    perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_apply_preview_hp_projection(%L,3)',r),
     'Atualize o Chaotic GO');
   end if;
   perform pg_temp.expect_1x1_combined_error(format('select public.chaotic_pass_turn(%L,3)',r),'Aguarde a escolha');
   perform pg_temp.expect_1x1_combined_error(format(
    'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,3,%L)',r,'duardin_refletir'),'inválida');
   perform set_config('duardin_test.reject_combined_outcome','on',true);
   perform pg_temp.expect_1x1_combined_error(format(
    'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,3,%L)',r,s.counter),'Falha sintética');
   perform set_config('duardin_test.reject_combined_outcome','off',true);
   if pg_temp.begin_duardin_1x1(r,3) is distinct from pending
    or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=r)
    or exists(select 1 from chaotic_internal.duardin_1x1_reflections where lobby_id=r)
    or (select sum(remaining_tokens) from public.chaotic_preview_mugic_token_wallets where lobby_id=r)<>4
    or (select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=r)<>15
   then raise exception 'Failed outcome left partial HP, reflection or token debits';end if;
   receipt:=public.chaotic_respond_preview_duardin_1x1_reflection(r,3,s.counter);
   if public.chaotic_respond_preview_duardin_1x1_reflection(r,3,s.counter) is distinct from receipt
    or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=r and actor_id=h)
     is distinct from (case s.counter when 'duardin_proteger' then 1 else 2 end)
   then raise exception 'Replaying the reflected option changed the receipt or tokens';end if;
  end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  winner:=case s.terminal when 'attacker_won' then h when 'defender_won' then g end;
  if not receipt @> jsonb_build_object('status','settled','hp_after',s.guest_after,'attacker_hp_after',s.host_after,
   'training_outcome',s.terminal,'training_winner_id',winner,'official_hp_changed',false,
   'reflected_raw_damage',case s.choice when 'duardin_refletir' then 10 else 0 end,
   'reflected_prevented_damage',case s.counter when 'duardin_proteger' then 10 else 0 end)
   or pg_temp.begin_duardin_1x1(r,3) is distinct from receipt
   or (select count(*) from public.chaotic_preview_hp_events where lobby_id=r and turn_no=3)<>1
   or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=r and actor_id=g)<>s.tokens_after
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=h)<>s.host_after
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=g)<>s.guest_after
   or (select status from public.chaotic_match_turns where lobby_id=r)<>(case when s.terminal is null then 'active' else 'finished' end)
   or (select count(*) from chaotic_internal.duardin_1x1_reflections where lobby_id=r and raw_damage=10)
    <>coalesce((s.choice='duardin_refletir')::integer,0)
   or exists(select 1 from public.chaotic_preview_1x1_viper_statuses where lobby_id=r)
   or exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events where lobby_id=r)
  then raise exception 'Wrong authoritative HP, tokens or receipt for %: %',s,receipt;end if;
  if s.terminal is not null and not exists(select 1 from chaotic_internal.duardin_1x1_outcomes where lobby_id=r
   and winner_id is not distinct from winner and attacker_knocked_out=(s.host_after=0) and defender_knocked_out=(s.guest_after=0))
  then raise exception 'Missing authoritative knockout or draw for %',s;end if;
  if s.choice is not null then
   perform set_config('request.jwt.claim.sub',g::text,true);
   if public.chaotic_respond_preview_duardin_1x1(r,3,s.choice) is distinct from receipt
   then raise exception 'Defender lost the final receipt';end if;
  end if;
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_1x1_combined_error(format('select pg_temp.begin_duardin_1x1(%L,3)',r),'não autorizado');
 end loop;
end;
$choices$;

set constraints all immediate;
select 'PASS: 11 combined 1x1 cases for the native paid 105, current Burst, protection, lethal reflection, draw and replay' as result;
rollback;
\endif
