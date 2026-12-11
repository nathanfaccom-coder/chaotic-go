-- Run only with disposable 1x1 training data.
\set viper_1x1_seed_only 1
\ir duardin-1x1-viper.test.sql

create function pg_temp.prepare_bomb_205_hit(
 r uuid,attacker uuid,defender uuid,t integer,p_reveal boolean,p_slot integer default 1
) returns void language plpgsql
as $setup$
declare
 hit public.chaotic_preview_individual_damage;
 effect public.chaotic_preview_burst_equipment_effects;
begin
 perform set_config('request.jwt.claim.sub',attacker::text,true);
 if t<>3 then perform public.chaotic_sync_preview_hand(r,t);end if;
 perform public.chaotic_declare_combat_action(r,t,'attack',1,p_slot);
 perform public.chaotic_capture_preview_attack(r,t);
 perform public.chaotic_open_preview_clash(r,t);
 perform public.chaotic_spend_preview_attack(r,t);
 perform public.chaotic_open_preview_burst(r,t);
 perform set_config('request.jwt.claim.sub',defender::text,true);
 if p_reveal then perform public.chaotic_queue_preview_burst_equipment(r,t);end if;
 perform public.chaotic_pass_preview_burst(r,t);
 perform set_config('request.jwt.claim.sub',attacker::text,true);
 perform public.chaotic_open_preview_burst_priority(r,t);
 perform public.chaotic_pass_preview_burst_priority(r,t);
 perform set_config('request.jwt.claim.sub',defender::text,true);
 perform public.chaotic_pass_preview_burst_priority(r,t);
 perform set_config('request.jwt.claim.sub',attacker::text,true);
 perform public.chaotic_prepare_preview_burst_order(r,t);
 if p_reveal then
  effect:=public.chaotic_apply_preview_burst_equipment_effect(r,t);
  if effect.effect_code is distinct from 'fire_bomb_hp' or effect.hp_after is distinct from effect.hp_before+5
  then raise exception 'Bomba 205 original não foi revelada no Burst';end if;
 end if;
 hit:=public.chaotic_calculate_individual_preview(r,t);
 if hit.cost_status<>'test_spent' or hit.preview_subtotal is distinct from (case when p_slot=1 then 15 else 5 end)
 then raise exception 'Dano pago inesperado: %',row_to_json(hit);end if;
end;
$setup$;

create function pg_temp.seed_bomb_205_defender(
 r uuid,h uuid,g uuid,p_attacker_hp integer default 25,p_defender_hp integer default 5,
 p_attacker_name text default 'Duardin',p_defender_name text default 'Duardin',p_reveal boolean default true,
 p_choice text default 'pass',p_attacker_tokens integer default 2
) returns jsonb language plpgsql
as $setup$
declare reply jsonb;
begin
 perform pg_temp.seed_viper_1x1(r,h,g,p_attacker_name,p_defender_name,p_bomb_on=>'guest');
 update public.chaotic_preview_hp_wallets set hp_remaining=case when actor_id=h then p_attacker_hp else p_defender_hp end
 where lobby_id=r;
 update public.chaotic_preview_mugic_token_wallets set remaining_tokens=p_attacker_tokens where lobby_id=r and actor_id=h;
 perform pg_temp.prepare_bomb_205_hit(r,h,g,3,p_reveal);
 reply:=public.chaotic_apply_preview_hp_projection(r,3);
 if reply->>'status'='awaiting_choice' then
  perform set_config('request.jwt.claim.sub',g::text,true);
  reply:=public.chaotic_respond_preview_duardin_1x1(r,3,p_choice);
 end if;
 return reply;
end;
$setup$;

\if :{?bomb_205_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 reply jsonb;
begin
 reply:=pg_temp.seed_bomb_205_defender(r,h,g);
 if reply->>'status' is distinct from 'awaiting_bomb_target' then
  raise exception 'RED: a Bomba de Fogo revelou +5 HP, mas o nocaute encerrou o treino sem alvo: %',reply;
 end if;
end;
$red$;
\else
\if :{?bomb_205_concurrency}
select pg_temp.seed_bomb_205_defender(:'lobby',:'host',:'guest');
commit;
\else
create function pg_temp.expect_bomb_205_error(statement text,message text)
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

create function pg_temp.reject_bomb_205_result() returns trigger language plpgsql
as $check$
begin
 if current_setting('duardin.test_reject_bomb_205',true)='on' and new.status='finished' then
  raise exception 'Falha sintética ao finalizar depois da Bomba de Fogo';
 end if;
 return new;
end;
$check$;
create trigger test_reject_bomb_205_result before update of status on public.chaotic_match_turns
 for each row execute function pg_temp.reject_bomb_205_result();

do $test$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
 reply jsonb;
 bomb jsonb;
 result jsonb;
 remaining integer;
 cost integer;
begin
 for s in select * from (values
  (25,'Duardin','Duardin',2,'duardin_proteger'),
  (25,'Duardin','Duardin',2,'pass'),
  (40,'Duardin','Duardin',2,'pass'),
  (24,'Duardin','Duardin',0,null),
  (40,'Johnes','Duardin',0,null),
  (40,'Johnes','Johnes',0,null),
  (40,'Duardin','Johnes',2,'duardin_proteger')
 ) v(hp,attacker,defender,tokens,choice)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  reply:=pg_temp.seed_bomb_205_defender(r,h,g,p_attacker_hp=>s.hp,
   p_attacker_name=>s.attacker,p_defender_name=>s.defender,p_attacker_tokens=>s.tokens);
  cost:=case when s.choice='duardin_proteger' then 1 else 0 end;
  remaining:=greatest(0,s.hp-case when cost=1 then 0 else 25 end);
  bomb:=public.chaotic_get_preview_1x1_bomb_205(r);
  if reply->>'status' is distinct from 'awaiting_bomb_target'
   or reply->>'training_outcome' is not null
   or not bomb @> jsonb_build_object('status','awaiting_target','turn_no',3,'source','combat',
      'owner_id',g,'target_id',h,'hp_before',s.hp,'damage',25)
   or (select status from public.chaotic_match_turns where lobby_id=r) is distinct from 'active'
   or exists(select 1 from chaotic_internal.duardin_1x1_outcomes where lobby_id=r)
  then raise exception 'Expected pending bomb before any victory: %, %',reply,bomb;end if;

  perform set_config('request.jwt.claim.sub',h::text,true);
  if public.chaotic_apply_preview_hp_projection(r,3) is distinct from reply
  then raise exception 'Pending primary combat receipt changed';end if;
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_pass_turn(%L,3)',r),'Conclua o efeito da Bomba de Fogo');
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L,%L)',r,'target',h),'Somente o dono');
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L)',r,'pass'),'após a confirmação');
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,4,%L,%L)',r,'target',h),'Nenhum efeito');
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L,%L)',r,'target',g),'alvo vivo');

  result:=public.chaotic_respond_preview_1x1_bomb_205(r,3,'target',h);
  if s.choice is not null then
   if result->>'status' is distinct from 'awaiting_choice'
    or result is distinct from public.chaotic_respond_preview_1x1_bomb_205(r,3,'target',h)
    or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=h)<>s.hp
   then raise exception 'Target confirmation applied damage early or replay failed';end if;
   perform set_config('request.jwt.claim.sub',h::text,true);
   if cost=1 then
    perform set_config('duardin.test_reject_bomb_205','on',true);
    perform pg_temp.expect_bomb_205_error(format(
     'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L)',r,s.choice),'Falha sintética');
    perform set_config('duardin.test_reject_bomb_205','off',true);
    if (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
          where lobby_id=r and actor_id=h)<>s.tokens
     or public.chaotic_get_preview_1x1_bomb_205(r)->>'status' is distinct from 'awaiting_choice'
    then raise exception 'Failed finish spent a token or settled the bomb';end if;
   end if;
   result:=public.chaotic_respond_preview_1x1_bomb_205(r,3,s.choice);
   if public.chaotic_respond_preview_1x1_bomb_205(r,3,s.choice) is distinct from result
   then raise exception 'Final bomb choice did not replay';end if;
   perform pg_temp.expect_bomb_205_error(format(
    'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L)',r,
    case when s.choice='pass' then 'duardin_proteger' else 'pass' end),'já liquidado');
  elsif result is distinct from public.chaotic_respond_preview_1x1_bomb_205(r,3,'target',h) then
   raise exception 'Unprotected effect did not replay';
  end if;
  if result->>'status' is distinct from 'settled' or result->>'hp_after' is distinct from remaining::text
   or result->>'draw' is distinct from (remaining=0)::text
   or result->>'damage_prevented' is distinct from (25*cost)::text
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=r and actor_id=h)<>remaining
   or (s.attacker='Duardin' and (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
       where lobby_id=r and actor_id=h) is distinct from s.tokens-cost)
   or (select status from public.chaotic_match_turns where lobby_id=r) is distinct from 'finished'
   or (select count(*) from chaotic_internal.duardin_1x1_bomb_205_events where lobby_id=r)<>1
   or (select count(*) from public.chaotic_preview_hp_events where lobby_id=r)<>1
   or exists(select 1 from chaotic_internal.duardin_1x1_reflections where lobby_id=r)
  then raise exception 'Unexpected 205 resolution: %, %',s,result;end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  reply:=public.chaotic_apply_preview_hp_projection(r,3);
  if reply->>'training_outcome' is distinct from (case when remaining=0 then 'draw' else 'attacker_won' end)
   or result is distinct from public.chaotic_get_preview_1x1_bomb_205(r)
  then raise exception 'Reconnected player lost poison-free combat result';end if;
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_get_preview_1x1_bomb_205(%L)',r),'restrito aos participantes');
  perform pg_temp.expect_bomb_205_error(format(
   'select public.chaotic_respond_preview_1x1_bomb_205(%L,3,%L,%L)',r,'target',h),'restrito aos participantes');
 end loop;
end;
$test$;

do $guard$
declare
 s record;
 r uuid;
 reply jsonb;
begin
 for s in select * from (values
  (false,'pass',30,'attacker_won'),
  (true,'duardin_proteger',30,null),
  (true,'duardin_refletir',30,'draw')
 ) v(reveal,choice,hp,outcome)
 loop
  r:=gen_random_uuid();
  reply:=pg_temp.seed_bomb_205_defender(r,gen_random_uuid(),gen_random_uuid(),
   p_reveal=>s.reveal,p_choice=>s.choice,p_attacker_hp=>s.hp,
   p_attacker_tokens=>case when s.choice='duardin_refletir' then 0 else 2 end);
  if reply->>'training_outcome' is distinct from s.outcome
   or exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events where lobby_id=r)
  then raise exception 'An unrevealed bomb, protected champion or two simultaneous KOs produced a target: %, %',s,reply;end if;
 end loop;
end;
$guard$;

do $reflected_source$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 answer jsonb;
begin
 perform pg_temp.seed_viper_1x1(r,h,g,'Duardin','Duardin',p_bomb_on=>'host');
 update public.chaotic_preview_hp_wallets set hp_remaining=25 where lobby_id=r and actor_id=h;
 perform public.chaotic_pass_turn(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 update public.chaotic_game_nodes set data=data||'{"ataques":["viper-one","viper-two","vento-one"]}'::jsonb
 where user_id=g and node_path='decks/1x1_1';
 update public.chaotic_game_nodes set data=data||
  '[{"id":"viper-one","tipoCarta":"Ataque","nome":"Armadilha de Víbora"},
    {"id":"viper-two","tipoCarta":"Ataque","nome":"Armadilha de Víbora"},
    {"id":"vento-one","tipoCarta":"Ataque","nome":"Vento Forte"}]'::jsonb
 where user_id=g and node_path='album';
 perform public.chaotic_prepare_preview_hand(r,4);
 perform pg_temp.prepare_bomb_205_hit(r,g,h,4,true,3);
 perform public.chaotic_apply_preview_hp_projection(r,4);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_respond_preview_duardin_1x1(r,4,'pass');
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_pass_turn(r,4);
 perform pg_temp.prepare_bomb_205_hit(r,h,g,5,false);
 perform public.chaotic_apply_preview_hp_projection(r,5);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_respond_preview_duardin_1x1(r,5,'duardin_refletir');
 perform set_config('request.jwt.claim.sub',h::text,true);
 answer:=public.chaotic_respond_preview_duardin_1x1_reflection(r,5,'pass');
 if answer->>'status' is distinct from 'awaiting_bomb_target'
  or not public.chaotic_get_preview_1x1_bomb_205(r) @> jsonb_build_object(
      'owner_id',h,'target_id',g,'hp_before',55,'source','combat')
 then raise exception 'Reflection did not arm the defeated attacker bomb: %',answer;end if;
 answer:=public.chaotic_respond_preview_1x1_bomb_205(r,5,'target',g);
 if answer->>'hp_after' is distinct from '30' or answer->>'winner_id' is distinct from g::text
  or (select count(*) from chaotic_internal.duardin_1x1_reflections where lobby_id=r and hp_after=0)<>1
 then raise exception 'Wrong bomb after a reflected knockout: %',answer;end if;
end;
$reflected_source$;

do $viper$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 m public.chaotic_match_turns;
 answer jsonb;
begin
 perform pg_temp.seed_bomb_205_defender(r,h,g,p_defender_hp=>15,p_attacker_tokens=>0);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_pass_turn(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 m:=public.chaotic_pass_turn_with_duardin_106(r,4,'{"6":"pass"}');
 answer:=public.chaotic_get_preview_1x1_bomb_205(r);
 if m.status<>'active' or m.turn_no<>4 or answer->>'status' is distinct from 'awaiting_target'
  or answer->>'source' is distinct from 'viper' or public.chaotic_get_preview_1x1_viper_result(r) is not null
 then raise exception 'Poison finished before the equipped bomb: %',answer;end if;
 answer:=public.chaotic_respond_preview_1x1_bomb_205(r,4,'target',h);
 m:=public.chaotic_pass_turn_with_duardin_106(r,4,'{"6":"pass"}');
 if m.status<>'finished' or answer->>'draw' is distinct from 'true'
  or public.chaotic_get_preview_1x1_viper_result(r) is not null
 then raise exception 'Poison reported an early winner after a bomb draw: %',answer;end if;
end;
$viper$;

select 'PASS: 12 Bomb 205 cases for ownership, targeting, Duardin protection, lethal outcomes and rollback' as result;
\endif
\endif
\if :{?bomb_205_concurrency}
\else
rollback;
\endif
