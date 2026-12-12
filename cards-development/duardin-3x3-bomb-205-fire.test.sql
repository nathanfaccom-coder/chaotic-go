-- Run on a disposable training database only.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

create function pg_temp.seed_fire_bomb_die(face integer)
returns void language plpgsql as $die$
begin
 for seed in -99..99 loop
  perform setseed(seed/100.0);
  if floor(random()*6)::integer+1=face then
   perform setseed(seed/100.0);
   return;
  end if;
 end loop;
 raise exception 'Could not select the fixture die face %',face;
end;
$die$;

create function pg_temp.choose_fire_bomb_reaction(
 r uuid,h uuid,g uuid,face integer,decision text,reflection_response text default null
) returns void language plpgsql as $choices$
declare offer jsonb;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform pg_temp.seed_fire_bomb_die(face);
 offer:=public.chaotic_preview_duardin_104_protection(r,7);
 if not offer @> jsonb_build_object('status','awaiting_choice','fire_die_roll',face,'raw_damage',5*face)
 then raise exception 'The Fire Bomb fixture did not reserve the requested server die: %',offer;end if;
 perform pg_temp.seed_fire_bomb_die(7-face);
 if offer is distinct from public.chaotic_preview_duardin_104_protection(r,7)
 then raise exception 'Reading the offer again changed the stored die';end if;
 perform public.chaotic_preview_duardin_104_protection(r,7,decision);
 perform set_config('request.jwt.claim.sub',h::text,true);
 if reflection_response is not null then
  offer:=public.chaotic_preview_duardin_104_reflection(r,7);
  if not offer @> jsonb_build_object('status','awaiting_choice','fire_die_roll',face,'raw_damage',10*face)
  then raise exception 'The reflection did not use the reserved die: %',offer;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_preview_duardin_104_reflection(%L,7,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform public.chaotic_preview_duardin_104_reflection(r,7,reflection_response);
 end if;
 perform pg_temp.seed_fire_bomb_die(7-face);
end;
$choices$;

\if :{?bomb_fire_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,attack_id=>'104',hold_defense=>true);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_preview_duardin_104_protection(%L,7)',r),'somente defensor SEM equipamento');
 perform public.chaotic_pass_preview_3x3_defense(r,7);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_fire_104(%L,7)',r),
  'somente defensor SEM equipamento');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id='104'
   and training_points_paid and training_card_spent and training_attack_cost=2 and points_after=1 and not training_damage_applied)
  or exists(select 1 from chaotic_internal.duardin_104_intents where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
 then raise exception 'A reprodução não encontrou o Fogo Primordial pago e a Bomba já revelada';end if;
 raise exception 'RED: o Fogo Primordial pago recusou a Bomba revelada na escolha e na liquidação, antes de rolar o dado';
end;
$red$;
\else
\if :{?bomb_fire_concurrency}
select pg_temp.prepare_3x3_paid_attack_with_bombs(:'lobby',:'host',:'guest',guest_hp=>5,attack_id=>'104',hold_defense=>true);
commit;
\else
do $direct$
declare
 r uuid; h uuid; g uuid; face integer;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for face in 1..6 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,attack_id=>'104',hold_defense=>true);
  perform pg_temp.choose_fire_bomb_reaction(r,h,g,face,'pass');
  hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
  if hit.fire_die_roll<>face or hit.base_damage<>5*face or hit.hp_before<>5 or hit.hp_after<>0
   or hit is distinct from public.chaotic_apply_preview_3x3_training_fire_104(r,7)
   or not exists(select 1 from chaotic_internal.duardin_104_intents where lobby_id=r
    and turn_no=7 and fire_die_roll=face and choice='pass' and settled)
   or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r
    and turn_no=7 and catalog_attack_id='104' and defender_id=g and hp_before=5)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r
    and turn_no=7 and owner_id=g and revealed_turn=1 and evidence_damage_turn=7 and not reflection_origin)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  then raise exception 'Rolagem, recusa ou origem da Bomba direta divergente: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'Conclua o efeito');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_fire_104(%L,7)',r),'Apenas o atacante');
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'draw' is distinct from 'true'
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
   or hit is distinct from public.chaotic_apply_preview_3x3_training_fire_104(r,7)
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>5
  then raise exception 'A Bomba e o reenvio não preservaram a rolagem ou o desfecho: %',blast;end if;
 end loop;
end;
$direct$;

do $plain$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,attack_id=>'104',hold_defense=>true);
 update public.chaotic_preview_3x3_allies set remaining_tokens=0 where lobby_id=r and actor_id=g;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_pass_preview_3x3_defense(r,7);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.seed_fire_bomb_die(5);
 hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
 perform pg_temp.seed_fire_bomb_die(1);
 if hit.fire_die_roll<>5 or hit.base_damage<>25 or hit.hp_after<>0
  or hit is distinct from public.chaotic_apply_preview_3x3_training_fire_104(r,7)
  or exists(select 1 from chaotic_internal.duardin_104_intents where lobby_id=r)
  or public.chaotic_get_preview_3x3_bomb_205(r)->>'status' is distinct from 'awaiting_target'
 then raise exception 'O passe direto perdeu a rolagem ou a Bomba: %',hit;end if;
end;
$plain$;

do $choices$
declare r uuid; h uuid; g uuid; s record; hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  (6,'duardin_proteger',null,20,5,false,null,5,20,1),
  (3,'duardin_refletir','duardin_proteger',20,35,true,5,20,20,0),
  (1,'duardin_refletir',null,15,40,true,null,35,5,0)
 ) v(face,decision,response,host_hp,guest_hp,host_bomb,leader,guest_after,host_after,tokens) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_bomb=>s.host_bomb,
   host_last=>(s.leader is distinct from 5),host_leader_slot=>s.leader,attack_id=>'104',hold_defense=>true);
  perform pg_temp.choose_fire_bomb_reaction(r,h,g,s.face,s.decision,s.response);
  hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
  if hit.hp_after<>s.guest_after or hit.fire_die_roll<>s.face or hit.base_damage<>5*s.face
   or hit.duardin_prevented_damage<>(case when s.decision='duardin_proteger' then 5*s.face else 0 end)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.host_after
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
   or (s.response is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=5)<>1)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Proteção ou reflexo sem nocaute acionou Bomba ou mudou o dado: % %',s,hit;end if;
 end loop;
end;
$choices$;

do $reflected$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,guest_hp=>40,host_bomb=>true,
  guest_bomb=>false,attack_id=>'104',hold_defense=>true);
 perform pg_temp.choose_fire_bomb_reaction(r,h,g,3,'duardin_refletir');
 hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
 if hit.fire_die_roll<>3 or hit.hp_after<>25 or hit.base_damage<>15
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
   and catalog_attack_id='104' and raw_damage=15 and hp_before=20 and owner_id=h and revealed_turn=2 and native_damage_turn=7)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
   and owner_id=h and reflection_origin)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'O Fogo Primordial perdeu a rolagem ou a origem do nocaute refletido: %',hit;end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,4,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
 blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
 if blast->>'draw' is distinct from 'true' or blast->>'hp_before' is distinct from '25'
 then raise exception 'O reflexo letal ou a Bomba mudou o desfecho: %',blast;end if;
end;
$reflected$;

do $two_bombs$
declare r uuid; h uuid; g uuid; last_team boolean;
 hit public.chaotic_preview_3x3_training_damage_events;
 first_blast jsonb; second_blast jsonb;
begin
 foreach last_team in array array[false,true] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>last_team,
   guest_last=>last_team,attack_id=>'104',hold_defense=>true);
  perform pg_temp.choose_fire_bomb_reaction(r,h,g,2,'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
  if hit.hp_after<>0 or hit.fire_die_roll<>2 or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=r and actor_id=h and position=4)<>0
  then raise exception 'O Fogo Primordial e o reflexo não derrubaram ambos: %',hit;end if;
  if last_team then
   if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
     and winner_id is null and defeated_id is null and duardin_reflection)
   then raise exception 'O empate sem alvos abriu uma Bomba';end if;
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
  then raise exception 'A segunda Bomba perdeu a reflexão do 104: %',first_blast;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
  perform set_config('request.jwt.claim.sub',g::text,true);
  second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
  if second_blast->>'hp_after' is distinct from '15'
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O nocaute duplo encerrou um treino com reservas vivas: %',second_blast;end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  if (public.chaotic_pass_turn(r,7)).turn_no<>8
   or hit is distinct from public.chaotic_apply_preview_3x3_training_fire_104(r,7)
  then raise exception 'O treino não retomou o turno ou perdeu a rolagem original';end if;
 end loop;
end;
$two_bombs$;

do $guards$
declare r uuid; h uuid; g uuid; s record;
begin
 for s in select * from (values
  (false,'outra-bomba','gear-host-205',false,false,'somente defensor'),
  (false,null,'gear-host-205',false,false,'somente defensor'),
  (false,'gear-205','gear-host-205',true,false,'somente defensor'),
  (false,'gear-205','gear-host-205',false,true,'somente defensor'),
  (true,'gear-205','outra-bomba',false,false,'Bomba de Fogo do atacante diverge')
 ) v(host_bomb,defender_gear,attacker_gear,stale,duplicate,message) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_bomb=>s.host_bomb,defender_equipment=>s.defender_gear,
   attacker_equipment=>s.attacker_gear,attack_id=>'104',hold_defense=>true);
  if s.stale then
   update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}','null')
   where user_id=g and node_path='decks/3x3_slot_1';
  end if;
  if s.duplicate then
   update public.chaotic_game_nodes set data=data||
    '[{"id":"gear-205","tipoCarta":"Equipamento","nome":"Bomba de Fogo"}]'::jsonb
   where user_id=g and node_path='album';
  end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_104_protection(%L,7)',r),s.message);
  perform pg_temp.expect_3x3_invalid_equipment(r,7,h,format('select public.chaotic_apply_preview_3x3_training_fire_104(%L,7)',r),s.message);
  if exists(select 1 from chaotic_internal.duardin_104_intents where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Equipamento divergente criou rolagem ou produziu efeito';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_fire_bomb() returns trigger language plpgsql as $trigger$
begin
 if current_setting('chaotic.test_reject_fire_bomb',true)='on' then
  raise exception 'Falha sintética na Bomba do Fogo Primordial';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_fire_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_fire_bomb();

do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>false,guest_last=>false,
  attack_id=>'104',hold_defense=>true);
 perform pg_temp.choose_fire_bomb_reaction(r,h,g,2,'duardin_refletir');
 perform set_config('chaotic.test_reject_fire_bomb','on',true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_fire_104(%L,7)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>20
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>10
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or not exists(select 1 from chaotic_internal.duardin_104_intents where lobby_id=r and turn_no=7
   and fire_die_roll=2 and choice='duardin_refletir' and not settled)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and training_points_paid and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_104_reflections where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A falha deixou a liquidação parcial ou perdeu a rolagem';end if;
 perform set_config('chaotic.test_reject_fire_bomb','off',true);
 perform pg_temp.seed_fire_bomb_die(6);
 hit:=public.chaotic_apply_preview_3x3_training_fire_104(r,7);
 if hit.fire_die_roll<>2 or hit.hp_after<>0
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
 then raise exception 'A tentativa seguinte rolou de novo ou perdeu a Bomba: %',hit;end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 19 cases for Fire 104 and a revealed Bomb, including all six die faces, lethal reflection and rollback' as result;
rollback;
\endif
\endif
