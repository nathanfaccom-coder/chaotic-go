-- Run only against an isolated 3x3 training database.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

\if :{?bomb_vine_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,attack_id=>'107',hold_defense=>true);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_107_protection(%L,7)',r),
  'somente defensor SEM equipamento');
 perform public.chaotic_pass_preview_3x3_defense(r,7);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_vine_107(%L,7)',r),
  'somente defensor SEM equipamento');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id='107'
   and training_points_paid and training_card_spent and training_attack_cost=1 and points_after=2 and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
 then raise exception 'A reprodução não encontrou a Armadilha de Vinha paga e a Bomba já revelada';end if;
 raise exception 'RED: a Vinha paga recusou a Bomba revelada na escolha e na liquidação';
end;
$red$;
\else
\if :{?bomb_vine_concurrency}
select pg_temp.prepare_3x3_paid_attack_with_bombs(:'lobby',:'host',:'guest',attack_id=>'107',hold_defense=>true);
commit;
\else
create function pg_temp.choose_vine_bomb_reaction(
 r uuid,h uuid,g uuid,decision text,reflection_response text default null
) returns void language plpgsql as $choice$
declare offer jsonb;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 offer:=public.chaotic_preview_duardin_107_protection(r,7);
 if not offer @> '{"status":"awaiting_choice","raw_damage":10,"target_slot":4}'::jsonb
 then raise exception 'A oferta perdeu o dano de Terra da Vinha: %',offer;end if;
 perform public.chaotic_preview_duardin_107_protection(r,7,decision);
 perform set_config('request.jwt.claim.sub',h::text,true);
 if reflection_response is not null then
  offer:=public.chaotic_preview_duardin_107_reflection(r,7);
  if not offer @> '{"status":"awaiting_choice","raw_damage":20,"target_slot":4}'::jsonb
  then raise exception 'A oferta do reflexo perdeu o bônus de Terra: %',offer;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_preview_duardin_107_reflection(%L,7,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform public.chaotic_preview_duardin_107_reflection(r,7,reflection_response);
 end if;
end;
$choice$;

create function pg_temp.try_vine_turn_actions(
 r uuid,h uuid,g uuid,expected_turn integer,source_slot integer,target_slot integer,blocked boolean
) returns void language plpgsql as $turn$
declare
 purchase text:=format('insert into public.chaotic_preview_3x3_hand_draw_events
  (lobby_id,turn_no,actor_id,drew_card,drawn_card_slot,recycle_cycle,recycled_count,hand_count_after,available_points)
  values(%L,%L,%L,true,1,0,0,1,3)',r,expected_turn,g);
 contact text;
begin
 select format('insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,attacker_hex,defender_hex,
   attacker_hp_at_contact,defender_hp_at_contact)
  values(%L,%L,%L,%L,%L,%L,%L,%L,%L,%L,%L,%L)',
   r,expected_turn,g,h,source_slot,target_slot,src.creature_instance_id,dst.creature_instance_id,
   source_slot,target_slot,src.hp_remaining,dst.hp_remaining)
 into strict contact
 from public.chaotic_preview_3x3_hp_wallets src join public.chaotic_preview_3x3_hp_wallets dst using(lobby_id)
 where (src.lobby_id,src.actor_id,src.position,dst.actor_id,dst.position)=(r,g,source_slot,h,target_slot);

 perform set_config('request.jwt.claim.sub',g::text,true);
 if blocked then
  perform pg_temp.expect_3x3_bomb_error(purchase,'impedida de comprar cartas');
  perform pg_temp.expect_3x3_bomb_error(contact,'impedida de atacar');
 else
  execute purchase;
  execute contact;
 end if;
end;
$turn$;

do $direct$
declare
 r uuid; h uuid; g uuid; host_hp integer;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 foreach host_hp in array array[25,40] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>host_hp,attack_id=>'107',hold_defense=>true);
  perform pg_temp.choose_vine_bomb_reaction(r,h,g,'pass');
  hit:=public.chaotic_apply_preview_3x3_training_vine_107(r,7);
  if hit.base_damage<>5 or hit.elemental_bonus_damage<>5 or hit.hp_before<>10 or hit.hp_after<>0
   or hit is distinct from public.chaotic_apply_preview_3x3_training_vine_107(r,7)
   or not chaotic_internal.duardin_107_has_attack_lock(hit)
   or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7
    and catalog_attack_id='107' and defender_id=g)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
    and owner_id=g and revealed_turn=1 and evidence_damage_turn=7 and not reflection_origin)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'Dano, restrição ou nocaute direto da Vinha divergente: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'Conclua o efeito');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_vine_107(%L,7)',r),'Apenas o atacante');
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'draw' is distinct from (host_hp=25)::text
   or blast->>'winner_id' is distinct from (case when host_hp>25 then h::text end)
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
   or hit is distinct from public.chaotic_apply_preview_3x3_training_vine_107(r,7)
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>4
  then raise exception 'Explosão direta, resultado ou reenvio da Vinha divergente: %',blast;end if;
 end loop;
end;
$direct$;

do $choices$
declare r uuid; h uuid; g uuid; s record; hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  ('duardin_proteger',null,20,10,false,null,10,20,1,false),
  ('duardin_refletir','duardin_proteger',20,30,true,5,20,20,0,true),
  ('duardin_refletir',null,25,30,true,null,20,5,0,true),
  ('pass',null,25,25,false,null,15,25,2,true)
 ) v(choice,response,host_hp,guest_hp,host_bomb,leader,guest_after,host_after,tokens,blocked) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_bomb=>s.host_bomb,
   host_last=>(s.leader is distinct from 5),host_leader_slot=>s.leader,attack_id=>'107',hold_defense=>true);
  perform pg_temp.choose_vine_bomb_reaction(r,h,g,s.choice,s.response);
  hit:=public.chaotic_apply_preview_3x3_training_vine_107(r,7);
  if hit.hp_after<>s.guest_after or hit.elemental_bonus_damage<>5
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.host_after
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
   or (s.response is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=5)<>1)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or chaotic_internal.duardin_107_has_attack_lock(hit) is distinct from s.blocked
  then raise exception 'Proteção ou reflexo sem nocaute mudou a restrição ou ativou a Bomba: % %',s,hit;end if;
  if not s.blocked then
   if (public.chaotic_pass_turn(r,7)).turn_no<>8 then raise exception 'Recusa de avanço após proteção';end if;
   insert into public.chaotic_preview_3x3_attack_wallets(lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards)
   values(r,g,1,2,2,3);
   perform pg_temp.try_vine_turn_actions(r,h,g,8,4,4,false);
  end if;
 end loop;
end;
$choices$;

do $reflected$
declare
 r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,guest_hp=>35,host_bomb=>true,
  guest_bomb=>false,attack_id=>'107',hold_defense=>true);
 perform pg_temp.choose_vine_bomb_reaction(r,h,g,'duardin_refletir');
 hit:=public.chaotic_apply_preview_3x3_training_vine_107(r,7);
 if hit.base_damage<>5 or hit.elemental_bonus_damage<>5 or hit.hp_after<>25
  or not chaotic_internal.duardin_107_has_attack_lock(hit)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
   and catalog_attack_id='107' and raw_damage=10 and hp_before=20 and owner_id=h and revealed_turn=2 and native_damage_turn=7)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
   and owner_id=h and reflection_origin)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'O reflexo perdeu o bônus de Terra, a restrição ou a Bomba: %',hit;end if;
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
   guest_last=>last_team,attack_id=>'107',hold_defense=>true);
  perform pg_temp.choose_vine_bomb_reaction(r,h,g,'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_vine_107(r,7);
  if hit.hp_after<>0 or not chaotic_internal.duardin_107_has_attack_lock(hit)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>0
  then raise exception 'A Vinha ou seu reflexo não registrou o nocaute duplo com a restrição: %',hit;end if;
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
  then raise exception 'A segunda Bomba perdeu o recibo do reflexo da Vinha: %',first_blast;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
  perform set_config('request.jwt.claim.sub',g::text,true);
  second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
  if second_blast->>'hp_after' is distinct from '15'
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O nocaute duplo encerrou o treino com reservas vivas: %',second_blast;end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  if (public.chaotic_pass_turn(r,7)).turn_no<>8
   or hit is distinct from public.chaotic_apply_preview_3x3_training_vine_107(r,7)
  then raise exception 'O treino não retomou o turno ou perdeu o recibo inicial';end if;
  perform pg_temp.try_vine_turn_actions(r,h,g,8,5,5,true);
  perform public.chaotic_pass_turn(r,8);
  perform set_config('request.jwt.claim.sub',h::text,true);
  if (public.chaotic_pass_turn(r,9)).turn_no<>10 then raise exception 'O bloqueio avançou além de um turno rival';end if;
  perform pg_temp.try_vine_turn_actions(r,h,g,10,5,5,false);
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
  (true,'gear-205','outra-bomba',false,false,'atacante sem equipamento')
 ) v(host_bomb,defender_gear,attacker_gear,stale,duplicate,message) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_bomb=>s.host_bomb,defender_equipment=>s.defender_gear,
   attacker_equipment=>s.attacker_gear,attack_id=>'107',hold_defense=>true);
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
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_107_protection(%L,7)',r),s.message);
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_vine_107(%L,7)',r),s.message);
  if exists(select 1 from chaotic_internal.duardin_107_intents where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Equipamento divergente criou recibo, bloqueio ou Bomba';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_vine_bomb() returns trigger language plpgsql as $trigger$
begin
 if current_setting('chaotic.test_reject_vine_bomb',true)='on' then
  raise exception 'Falha sintética na Bomba da Armadilha de Vinha';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_vine_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_vine_bomb();

do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>false,guest_last=>false,
  attack_id=>'107',hold_defense=>true);
 perform pg_temp.choose_vine_bomb_reaction(r,h,g,'duardin_refletir');
 perform set_config('chaotic.test_reject_vine_bomb','on',true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_vine_107(%L,7)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>20
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>10
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and training_points_paid and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=r and inflicted_turn=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_107_reflections where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A falha deixou dano, fichas, nocaute ou bloqueio parcialmente aplicados';end if;
 perform set_config('chaotic.test_reject_vine_bomb','off',true);
 hit:=public.chaotic_apply_preview_3x3_training_vine_107(r,7);
 if hit.hp_after<>0 or not chaotic_internal.duardin_107_has_attack_lock(hit)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
 then raise exception 'A nova tentativa perdeu a Vinha, a restrição ou a Bomba: %',hit;end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 15 cases for Vine 107 and a revealed Bomb, including the rival turn lock, reflection and rollback' as result;
rollback;
\endif
\endif
