-- Run only in an isolated 3x3 training database.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

create function pg_temp.prepare_sonar_with_bombs(
 r uuid,h uuid,g uuid,host_hp integer default 25,guest_hp integer default 10,
 host_bomb boolean default false,guest_bomb boolean default true,
 host_last boolean default true,guest_last boolean default true,host_leader_slot integer default null,
 target_rex boolean default false,defender_equipment text default 'gear-205',attacker_equipment text default 'gear-host-205'
) returns void language plpgsql as $setup$
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>host_hp,guest_hp=>guest_hp,host_bomb=>host_bomb,
  guest_bomb=>guest_bomb,host_last=>host_last,guest_last=>guest_last,host_leader_slot=>host_leader_slot,
  attack_id=>'110',hold_defense=>true,target_creature=>case when target_rex then 'Rex' end,
  defender_equipment=>defender_equipment,attacker_equipment=>attacker_equipment);
 insert into public.chaotic_preview_3x3_attack_hand(
  lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state
 ) values(r,h,3,'sonar-bomb-fixture-105',3,'deck');
 update public.chaotic_game_nodes set data=data||
  '{"ataques":["duardin-fallen-allies","owned-fixture-7","sonar-bomb-fixture-105"]}'::jsonb
 where user_id=h and node_path='decks/3x3_slot_1';
 update public.chaotic_game_nodes set data=data||'[
  {"id":"duardin-fallen-allies","tipoCarta":"Ataque","nome":"Armadilha de Víbora"},
  {"id":"owned-fixture-7","tipoCarta":"Ataque","nome":"SONAR"},
  {"id":"sonar-bomb-fixture-105","tipoCarta":"Ataque","nome":"Vento Forte"}
 ]'::jsonb where user_id=h and node_path='album';
end;
$setup$;

\if :{?bomb_sonar_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_sonar_with_bombs(r,h,g);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_110_protection(%L,7)',r),
  'somente defensor SEM equipamento');
 perform public.chaotic_pass_preview_3x3_defense(r,7);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_sonar_110(%L,7)',r),
  'somente defensor SEM equipamento');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id='110'
   and training_points_paid and training_card_spent and training_attack_cost=2 and points_after=1 and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
 then raise exception 'O fixture não encontrou o SONAR pago e a Bomba já revelada';end if;
 raise exception 'RED: o SONAR pago recusou a Bomba revelada antes de liquidar o dano ou permitir a busca';
end;
$red$;
\else
\if :{?bomb_sonar_concurrency}
select pg_temp.prepare_sonar_with_bombs(:'lobby',:'host',:'guest',host_last=>false,guest_last=>false);
commit;
\else
create function pg_temp.choose_sonar_bomb_reaction(
 r uuid,h uuid,g uuid,decision text,reflection_response text default null
) returns void language plpgsql as $choice$
declare offer jsonb;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 offer:=public.chaotic_preview_duardin_110_protection(r,7);
 if not offer @> '{"status":"awaiting_choice","raw_damage":10,"target_slot":4}'::jsonb
 then raise exception 'A oferta perdeu o dano original do SONAR: %',offer;end if;
 perform public.chaotic_preview_duardin_110_protection(r,7,decision);
 perform set_config('request.jwt.claim.sub',h::text,true);
 if reflection_response is not null then
  offer:=public.chaotic_preview_duardin_110_reflection(r,7);
  if not offer @> '{"status":"awaiting_choice","raw_damage":20,"target_slot":4}'::jsonb
  then raise exception 'A oferta do reflexo perdeu o dano do SONAR: %',offer;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_preview_duardin_110_reflection(%L,7,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform public.chaotic_preview_duardin_110_reflection(r,7,reflection_response);
 end if;
end;
$choice$;

do $terminal$
declare r uuid; h uuid; g uuid; host_hp integer;
 hit public.chaotic_preview_3x3_training_damage_events;
 replay public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 foreach host_hp in array array[25,40] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_hp=>host_hp);
  perform pg_temp.choose_sonar_bomb_reaction(r,h,g,'pass');
  hit:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
  if hit.base_damage<>0 or hit.elemental_bonus_damage<>10 or hit.immunity_prevented_damage<>0
   or hit.hp_before<>10 or hit.hp_after<>0 or hit.effects_fully_resolved
   or hit is distinct from public.chaotic_apply_preview_3x3_training_sonar_110(r,7)
   or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7
    and catalog_attack_id='110' and defender_id=g)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
    and owner_id=g and revealed_turn=1 and evidence_damage_turn=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'SONAR direto perdeu dano, nocaute, explosão ou recibo: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,null,true)',r),'Conclua a Bomba');
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,3,false)',r),'Conclua a Bomba');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,null,true)',r),'Somente o atacante');
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  replay:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
  if blast->>'draw' is distinct from (host_hp=25)::text
   or blast->>'winner_id' is distinct from (case when host_hp>25 then h::text end)
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
   or not replay.effects_fully_resolved or replay.hp_after<>hit.hp_after or replay.elemental_bonus_damage<>hit.elemental_bonus_damage
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
    and resolution_status='training_elemental_sonar_110_search_closed_terminal')
   or exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=r)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=h and card_slot=3 and card_state='deck')
  then raise exception 'A explosão terminal concluiu a busca indevidamente ou perdeu o resultado: %',blast;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,3,false)',r),'Somente o atacante');
 end loop;
end;
$terminal$;

do $continue$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
 replay public.chaotic_preview_3x3_training_damage_events;
 choices jsonb; search_receipt jsonb; blast jsonb;
begin
 perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_last=>false,guest_last=>false);
 perform pg_temp.choose_sonar_bomb_reaction(r,h,g,'pass');
 hit:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,5,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,3,false)',r),'Conclua a Bomba');
 blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
 if blast->>'hp_after' is distinct from '15' or blast->>'winner_id' is not null
  or hit is distinct from public.chaotic_apply_preview_3x3_training_sonar_110(r,7)
 then raise exception 'A explosão não terminal alterou o recibo do golpe: %',blast;end if;
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'busca privada do SONAR');
 choices:=public.chaotic_resolve_preview_3x3_sonar_search(r,7,null,true);
 if choices->'choices' is distinct from '[{"card_slot":3,"catalog_attack_id":"105","attack_cost":1,"attack_name":"Vento Forte"}]'::jsonb
  or exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=r)
 then raise exception 'A retomada da busca perdeu a escolha privada ou comprou automaticamente: %',choices;end if;
 search_receipt:=public.chaotic_resolve_preview_3x3_sonar_search(r,7,3,false);
 if not search_receipt @> '{"search_succeeded":true,"searched_card_slot":3,"original_card_consumed":false}'::jsonb
  or search_receipt is distinct from public.chaotic_resolve_preview_3x3_sonar_search(r,7,3,false)
  or (select count(*) from public.chaotic_preview_3x3_sonar_search_events where lobby_id=r)<>1
  or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=h and card_slot=3
   and card_state='hand' and not original_card_consumed)
 then raise exception 'A busca do SONAR não devolveu o recibo ou moveu mais de uma carta: %',search_receipt;end if;
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,2,false)',r),'já escolheu outra resposta');
 replay:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
 if not replay.effects_fully_resolved or replay.hp_before<>hit.hp_before or replay.hp_after<>hit.hp_after
  or (public.chaotic_pass_turn(r,7)).turn_no<>8
  or search_receipt is distinct from public.chaotic_resolve_preview_3x3_sonar_search(r,7,3,false)
 then raise exception 'A busca mudou o dano ou perdeu o recibo após o avanço';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,3,false)',r),'Somente o atacante');
end;
$continue$;

do $reflected$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events; blast jsonb;
begin
 perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_hp=>20,guest_hp=>35,host_bomb=>true,guest_bomb=>false);
 perform pg_temp.choose_sonar_bomb_reaction(r,h,g,'duardin_refletir');
 hit:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
 if hit.hp_after<>25 or hit.effects_fully_resolved
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
   and catalog_attack_id='110' and raw_damage=10 and hp_before=20 and owner_id=h and revealed_turn=2 and native_damage_turn=7)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
   and owner_id=h and reflection_origin)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'O reflexo perdeu o dano do SONAR ou a Bomba: %',hit;end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,4,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
 blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
 if blast->>'draw' is distinct from 'true' or blast->>'hp_before' is distinct from '25'
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and resolution_status='training_elemental_sonar_110_search_closed_terminal')
  or exists(select 1 from public.chaotic_preview_3x3_sonar_search_events where lobby_id=r)
 then raise exception 'O reflexo letal perdeu o desfecho ou a busca terminal do SONAR: %',blast;end if;
end;
$reflected$;

do $two_bombs$
declare
 r uuid; h uuid; g uuid; last_team boolean;
 hit public.chaotic_preview_3x3_training_damage_events; first_blast jsonb; second_blast jsonb;
begin
 foreach last_team in array array[false,true] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>last_team,guest_last=>last_team);
  perform pg_temp.choose_sonar_bomb_reaction(r,h,g,'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
  if hit.hp_after<>0 or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=r and actor_id=h and position=4)<>0
  then raise exception 'O SONAR e o reflexo não derrubaram ambos: %',hit;end if;
  if last_team then
   if not hit.effects_fully_resolved
    or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
     and winner_id is null and defeated_id is null and duardin_reflection)
   then raise exception 'O empate sem alvos abriu Bomba ou busca';end if;
   continue;
  end if;
  if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=1
   and owner_id=g and not reflection_origin)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no>1)
  then raise exception 'O nocaute duplo perdeu a ordem da Bomba do defensor';end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,5,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  first_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if first_blast->>'next_blast_no' is distinct from '2'
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=2
    and owner_id=h and reflection_origin and parent_blast_no=1)
  then raise exception 'A segunda Bomba perdeu o recibo do reflexo do SONAR: %',first_blast;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_sonar_search(%L,7,null,true)',r),'Conclua a Bomba');
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
  perform set_config('request.jwt.claim.sub',g::text,true);
  second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
  perform set_config('request.jwt.claim.sub',h::text,true);
  if second_blast->>'hp_after' is distinct from '15'
   or not (public.chaotic_resolve_preview_3x3_sonar_search(r,7,null,true) @> '{"search_pending":true}'::jsonb)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'A cadeia encerrou o treino com reservas vivas ou não retomou a busca: %',second_blast;end if;
 end loop;
end;
$two_bombs$;

do $choices$
declare r uuid; h uuid; g uuid; s record; hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  ('duardin_proteger',null,25,10,false,null,10,25,10,0,false),
  ('duardin_refletir','duardin_proteger',20,30,true,5,20,20,0,0,false),
  (null,null,25,10,false,null,10,25,0,10,true)
 ) v(choice,response,host_hp,guest_hp,host_bomb,leader,guest_after,host_after,prevented,immune,rex) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_bomb=>s.host_bomb,
   host_leader_slot=>s.leader,host_last=>(s.leader is distinct from 5),target_rex=>s.rex);
  if s.rex then
   perform set_config('request.jwt.claim.sub',g::text,true);
   if public.chaotic_preview_duardin_110_protection(r,7)->>'status' is distinct from 'unavailable'
   then raise exception 'Rex abriu uma escolha para dano imune';end if;
   perform public.chaotic_pass_preview_3x3_defense(r,7);
   perform set_config('request.jwt.claim.sub',h::text,true);
  else
   perform pg_temp.choose_sonar_bomb_reaction(r,h,g,s.choice,s.response);
  end if;
  hit:=public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
  if hit.hp_after<>s.guest_after or hit.duardin_prevented_damage<>s.prevented or hit.immunity_prevented_damage<>s.immune
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.host_after
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or not (public.chaotic_resolve_preview_3x3_sonar_search(r,7,null,true) @> '{"search_pending":true}'::jsonb)
   or (s.response is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=5)<>1)
  then raise exception 'Proteção, imunidade de Rex ou busca base mudou: % %',s,hit;end if;
 end loop;
end;
$choices$;

do $guards$
declare r uuid; h uuid; g uuid; s record;
begin
 for s in select * from (values
  (false,'outra-bomba','gear-host-205','somente defensor'),
  (false,null,'gear-host-205','somente defensor'),
  (true,'gear-205','outra-bomba','atacante sem equipamento')
 ) v(host_bomb,defender_gear,attacker_gear,message) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_sonar_with_bombs(r,h,g,host_bomb=>s.host_bomb,defender_equipment=>s.defender_gear,
   attacker_equipment=>s.attacker_gear);
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_110_protection(%L,7)',r),s.message);
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_sonar_110(%L,7)',r),s.message);
  if exists(select 1 from chaotic_internal.duardin_110_intents where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Equipamento divergente produziu um recibo ou efeito';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_sonar_bomb() returns trigger language plpgsql as $trigger$
begin
 if current_setting('chaotic.test_reject_sonar_bomb',true)='on' then
  raise exception 'Falha sintética na Bomba do SONAR';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_sonar_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_sonar_bomb();
create trigger test_reject_sonar_outcome before insert on public.chaotic_preview_3x3_training_outcomes
 for each row execute function pg_temp.reject_sonar_bomb();

do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); blast jsonb;
begin
 perform pg_temp.prepare_sonar_with_bombs(r,h,g);
 perform pg_temp.choose_sonar_bomb_reaction(r,h,g,'pass');
 perform set_config('chaotic.test_reject_sonar_bomb','on',true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_sonar_110(%L,7)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>10
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and training_points_paid and not training_damage_applied)
 then raise exception 'A falha de abertura deixou dano, busca ou nocaute parcial';end if;
 perform set_config('chaotic.test_reject_sonar_bomb','off',true);
 perform public.chaotic_apply_preview_3x3_training_sonar_110(r,7);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform set_config('chaotic.test_reject_sonar_bomb','on',true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_respond_preview_3x3_bomb_205(%L,7,1,%L)',r,'pass'),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>25
  or (select effects_fully_resolved from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and resolution_choice is not null)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and resolution_status='training_elemental_sonar_110_rex_immunity_search_pending')
 then raise exception 'A falha de encerramento deixou a busca fechada ou a explosão parcialmente liquidada';end if;
 perform set_config('chaotic.test_reject_sonar_bomb','off',true);
 blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
 if blast->>'draw' is distinct from 'true' then raise exception 'A nova tentativa perdeu o empate';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 13 cases for SONAR 110 with a revealed Bomb, including Rex, private search, reflection and rollback' as result;
rollback;
\endif
\endif
