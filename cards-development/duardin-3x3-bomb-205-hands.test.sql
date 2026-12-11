-- Run only in an isolated 3x3 training database.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

\if :{?bomb_hands_red}
do $red$
declare r uuid; h uuid; g uuid; attack_id text; cost integer;
begin
 foreach attack_id in array array['111','112'] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  cost:=case when attack_id='111' then 3 else 1 end;
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,attack_id=>attack_id,hold_defense=>true);
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_attack_lock_protection(%L,7)',r),
   'somente defensor SEM equipamento');
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_attack_lock(%L,7)',r),
   'somente defensor SEM equipamento');
  if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id=attack_id
    and training_points_paid and training_card_spent and training_attack_cost=cost and points_after=3-cost and not training_damage_applied)
   or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  then raise exception 'O teste não encontrou a Bomba revelada e o pagamento original do ataque %',attack_id;end if;
 end loop;
 raise exception 'RED: 111 e 112 pagos recusaram a Bomba revelada antes do dano e do bloqueio';
end;
$red$;
\else
\if :{?bomb_hands_concurrency}
select pg_temp.prepare_3x3_paid_attack_with_bombs(:'lobby',:'host',:'guest',guest_hp=>5,
 attack_id=>:'attack_id',hold_defense=>true);
commit;
\else
create function pg_temp.choose_hands_bomb_reaction(
 r uuid,h uuid,g uuid,damage integer,decision text,reflection_response text default null
) returns void language plpgsql as $choice$
declare offer jsonb;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 offer:=public.chaotic_preview_duardin_attack_lock_protection(r,7);
 if not offer @> jsonb_build_object('status','awaiting_choice','raw_damage',damage,'target_slot',4)
 then raise exception 'A oferta perdeu o dano-base do ataque: %',offer;end if;
 perform public.chaotic_preview_duardin_attack_lock_protection(r,7,decision);
 perform set_config('request.jwt.claim.sub',h::text,true);
 if reflection_response is not null then
  offer:=public.chaotic_preview_duardin_attack_lock_reflection(r,7);
  if not offer @> jsonb_build_object('status','awaiting_choice','raw_damage',2*damage,'target_slot',4)
  then raise exception 'A quantidade de dano refletido mudou: %',offer;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_preview_duardin_attack_lock_reflection(%L,7,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform public.chaotic_preview_duardin_attack_lock_reflection(r,7,reflection_response);
 end if;
end;
$choice$;

create function pg_temp.assert_hands_lock_timeline(r uuid,h uuid,g uuid,blocked_turns integer)
returns void language plpgsql as $timeline$
declare turn_no integer; actor uuid; contact text;
begin
 -- Both front slots are knocked out. The surviving reserves can draw even
 -- when the original attack restriction prevents them from attacking.
 for turn_no in 8..8+2*blocked_turns loop
  actor:=case when turn_no%2=0 then g else h end;
  perform set_config('request.jwt.claim.sub',actor::text,true);
  if turn_no%2=0 then
   insert into public.chaotic_preview_3x3_hand_draw_events
    (lobby_id,turn_no,actor_id,drew_card,drawn_card_slot,recycle_cycle,recycled_count,hand_count_after,available_points)
   values(r,turn_no,g,true,1,0,0,1,3);
   contact:=format('insert into public.chaotic_preview_3x3_contact_intents
    (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
     attacker_creature_instance_id,defender_creature_instance_id,attacker_hex,defender_hex,
     attacker_hp_at_contact,defender_hp_at_contact)
    values(%L,%L,%L,%L,5,5,%L,%L,5,5,15,15)',r,turn_no,g,h,'G5','H5');
   if turn_no=8+2*blocked_turns then
    execute contact;
    return;
   end if;
   perform pg_temp.expect_3x3_bomb_error(contact,'impedida de atacar');
  end if;
  if (public.chaotic_pass_turn(r,turn_no)).turn_no<>turn_no+1
  then raise exception 'O bloqueio interrompeu o avanço normal no turno %',turn_no;end if;
 end loop;
end;
$timeline$;

do $direct$
declare r uuid; h uuid; g uuid; host_hp integer; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for s in select * from (values ('111',10,3),('112',5,1)) v(attack_id,damage,cost) loop
  foreach host_hp in array array[25,40] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>host_hp,guest_hp=>s.damage,
    attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_hands_bomb_reaction(r,h,g,s.damage,'pass');
   hit:=public.chaotic_apply_preview_3x3_training_attack_lock(r,7);
   if hit.catalog_attack_id<>s.attack_id or hit.base_damage<>s.damage or hit.hp_before<>s.damage or hit.hp_after<>0
    or hit is distinct from public.chaotic_apply_preview_3x3_training_attack_lock(r,7)
    or not chaotic_internal.duardin_attack_lock_has_effect(hit)
    or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7
     and catalog_attack_id=s.attack_id and defender_id=g)
    or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
     and owner_id=g and revealed_turn=1 and evidence_damage_turn=7 and not reflection_origin)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   then raise exception 'Dano, bloqueio ou nocaute direto divergente: %',hit;end if;
   perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'Conclua o efeito');
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_apply_preview_3x3_training_attack_lock(%L,7)',r),'Apenas o atacante');
   perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
   perform set_config('request.jwt.claim.sub',h::text,true);
   blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
   if blast->>'draw' is distinct from (host_hp=25)::text
    or blast->>'winner_id' is distinct from (case when host_hp>25 then h::text end)
    or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
    or hit is distinct from public.chaotic_apply_preview_3x3_training_attack_lock(r,7)
    or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3+s.cost
   then raise exception 'Explosão, vencedor ou reenvio de % divergente: %',s.attack_id,blast;end if;
  end loop;
 end loop;
end;
$direct$;

do $reflected$
declare r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for s in select * from (values ('111',10),('112',5)) v(attack_id,damage) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>25+s.damage,host_bomb=>true,
   guest_bomb=>false,attack_id=>s.attack_id,hold_defense=>true);
  perform pg_temp.choose_hands_bomb_reaction(r,h,g,s.damage,'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_attack_lock(r,7);
  if hit.hp_after<>25 or not chaotic_internal.duardin_attack_lock_has_effect(hit)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
    and catalog_attack_id=s.attack_id and raw_damage=s.damage and hp_before=2*s.damage and owner_id=h
    and revealed_turn=2 and native_damage_turn=7)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
    and owner_id=h and reflection_origin)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O reflexo perdeu o dano original, o bloqueio ou a Bomba: %',hit;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,4,1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'draw' is distinct from 'true' or blast->>'hp_before' is distinct from '25'
  then raise exception 'O reflexo letal de % perdeu o desfecho: %',s.attack_id,blast;end if;
 end loop;
end;
$reflected$;

do $choices$
declare r uuid; h uuid; g uuid; s record; reflect_choice boolean;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values ('111',10),('112',5)) v(attack_id,damage) loop
  foreach reflect_choice in array array[false,true] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.damage+10,host_bomb=>reflect_choice,
    host_last=>not reflect_choice,host_leader_slot=>case when reflect_choice then 5 end,
    attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_hands_bomb_reaction(r,h,g,s.damage,
    case when reflect_choice then 'duardin_refletir' else 'duardin_proteger' end,
    case when reflect_choice then 'duardin_proteger' end);
   hit:=public.chaotic_apply_preview_3x3_training_attack_lock(r,7);
   if hit.hp_after<>(case when reflect_choice then 10 else s.damage+10 end)
    or chaotic_internal.duardin_attack_lock_has_effect(hit) is distinct from reflect_choice
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>2*s.damage
    or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)
     <>(case when reflect_choice then 0 else 1 end)
    or (reflect_choice and (select remaining_tokens from public.chaotic_preview_3x3_allies
     where lobby_id=r and actor_id=h and position=5)<>1)
    or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   then raise exception 'Proteção da origem ou do reflexo mudou o bloqueio ou abriu uma Bomba: %',hit;end if;
  end loop;
 end loop;
end;
$choices$;

do $two_bombs$
declare r uuid; h uuid; g uuid; last_team boolean; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 first_blast jsonb; second_blast jsonb;
begin
 for s in select * from (values ('111',10,2),('112',5,1)) v(attack_id,damage,duration) loop
  foreach last_team in array array[false,true] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.damage,
    host_bomb=>true,host_last=>last_team,guest_last=>last_team,attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_hands_bomb_reaction(r,h,g,s.damage,'duardin_refletir');
   hit:=public.chaotic_apply_preview_3x3_training_attack_lock(r,7);
   if hit.hp_after<>0 or not chaotic_internal.duardin_attack_lock_has_effect(hit)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>0
   then raise exception 'O nocaute duplo perdeu o dano, o reflexo ou o bloqueio: %',hit;end if;
   if last_team then
    if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
     or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
      and winner_id is null and defeated_id is null and duardin_reflection)
    then raise exception 'Empate sem alvos abriu uma Bomba';end if;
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
   then raise exception 'A segunda Bomba perdeu a origem da reflexão: %',first_blast;end if;
   perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
   perform set_config('request.jwt.claim.sub',g::text,true);
   second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
   if second_blast->>'hp_after' is distinct from '15'
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   then raise exception 'O nocaute duplo encerrou o treino com reservas vivas: %',second_blast;end if;
   perform set_config('request.jwt.claim.sub',h::text,true);
   if (public.chaotic_pass_turn(r,7)).turn_no<>8
    or hit is distinct from public.chaotic_apply_preview_3x3_training_attack_lock(r,7)
   then raise exception 'O treino não retomou o turno ou perdeu o recibo do ataque';end if;
   perform pg_temp.assert_hands_lock_timeline(r,h,g,s.duration);
  end loop;
 end loop;
end;
$two_bombs$;

do $guards$
declare r uuid; h uuid; g uuid; s record;
begin
 for s in select * from (values
  ('111',false,'outra-bomba','gear-host-205',false,'somente defensor'),
  ('111',false,'gear-205','gear-host-205',true,'somente defensor'),
  ('112',false,null,'gear-host-205',false,'somente defensor'),
  ('112',true,'gear-205','outra-bomba',false,'Bomba de Fogo do atacante diverge')
 ) v(attack_id,host_bomb,defender_gear,attacker_gear,stale,message) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,host_bomb=>s.host_bomb,
   defender_equipment=>s.defender_gear,attacker_equipment=>s.attacker_gear,attack_id=>s.attack_id,hold_defense=>true);
  if s.stale then
   update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}','null')
   where user_id=g and node_path='decks/3x3_slot_1';
  end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_attack_lock_protection(%L,7)',r),s.message);
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_attack_lock(%L,7)',r),s.message);
  if exists(select 1 from chaotic_internal.duardin_attack_lock_intents where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Equipamento divergente criou recibo, bloqueio ou Bomba';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_hands_bomb() returns trigger language plpgsql as $trigger$
begin
 if current_setting('chaotic.test_reject_hands_bomb',true)='on' then
  raise exception 'Falha sintética na Bomba dos ataques 111/112';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_hands_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_hands_bomb();

do $rollback$
declare r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values ('111',10),('112',5)) v(attack_id,damage) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.damage,host_bomb=>true,
   host_last=>false,guest_last=>false,attack_id=>s.attack_id,hold_defense=>true);
  perform pg_temp.choose_hands_bomb_reaction(r,h,g,s.damage,'duardin_refletir');
  perform set_config('chaotic.test_reject_hands_bomb','on',true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_attack_lock(%L,7)',r),'Falha sintética');
  if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>2*s.damage
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>s.damage
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
    and training_points_paid and not training_damage_applied)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_attack_lock_reflections where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O erro deixou dano, fichas, nocaute ou bloqueio parcialmente aplicados';end if;
  perform set_config('chaotic.test_reject_hands_bomb','off',true);
  hit:=public.chaotic_apply_preview_3x3_training_attack_lock(r,7);
  if hit.hp_after<>0 or not chaotic_internal.duardin_attack_lock_has_effect(hit)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
  then raise exception 'A nova tentativa perdeu o bloqueio ou a Bomba: %',hit;end if;
 end loop;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 20 cases for 111/112 and a revealed Bomb, including both lock durations, reflection and rollback' as result;
rollback;
\endif
\endif
