-- Run on a disposable 3x3 training database only.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

create function pg_temp.prepare_borrowed_vento_on_revealed_bomb(
 r uuid,h uuid,g uuid,attacker_hp integer default 25,
 bomb_hp integer default 5,guest_last boolean default true,choice text default 'pass',
 equipment text default 'gear-205',host_leader_slot integer default null,
 reveal_bomb boolean default true,arm_borrower boolean default false,host_last boolean default null,
 hold_defense boolean default false
) returns uuid language plpgsql as $setup$
declare loan uuid:=gen_random_uuid();
begin
 if reveal_bomb then
  perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>bomb_hp+15,hp_att=>attacker_hp,
   terminal=>guest_last,attacker_terminal=>coalesce(host_last,host_leader_slot is null),host_leader_slot=>host_leader_slot);
  perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 else
  perform pg_temp.seed_3x3_bomb_205(r,h,g,gear_name=>null,attack_id=>'106',hp=>bomb_hp+20,
   source_energy=>attacker_hp,terminal=>guest_last,other_team_terminal=>coalesce(host_last,host_leader_slot is null),
   host_leader_slot=>host_leader_slot);
  perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
  perform pg_temp.decline_viper_if_offered(r,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 end if;

 insert into public.chaotic_preview_3x3_attack_wallets(
  lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards
 ) values(r,g,1,2,2,3);
 insert into public.chaotic_preview_3x3_attack_hand(
  lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state
 ) values(r,g,1,'borrowed-vento-105',1,'loaned');
 update public.chaotic_game_nodes set data=data||
  '[{"id":"borrowed-vento-105","tipoCarta":"Ataque","nome":"Vento Forte","quantidade":1}]'::jsonb
 where user_id=g and node_path='album';
 insert into public.chaotic_preview_3x3_temporary_card_custody(
  id,lobby_id,source_actor_id,borrower_id,source_card_slot,
  source_attack_instance_id,catalog_attack_id,granted_turn,custody_state
 ) values(loan,r,g,h,1,'borrowed-vento-105','105',1,'held');
 perform public.chaotic_pass_turn(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
 if arm_borrower then
  perform pg_temp.prepare_3x3_second_bomb_attack(r,h,g,attacker_hp,'106',true);
  perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
 end if;
 perform public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}');
 if equipment is null then
  update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}','null'::jsonb)
  where user_id=g and node_path='decks/3x3_slot_1';
 elsif equipment is distinct from 'gear-205' or not reveal_bomb then
  update public.chaotic_game_nodes set data=jsonb_set(
   data||'{"equipamentos":[null,null,null,null,null,null]}'::jsonb,'{equipamentos,3}',to_jsonb(equipment))
  where user_id=g and node_path='decks/3x3_slot_1';
  update public.chaotic_game_nodes set data=data||jsonb_build_array(
   jsonb_build_object('id',equipment,'tipoCarta','Equipamento','nome','Bomba de Fogo'))
  where user_id=g and node_path='album';
 end if;

 update public.chaotic_preview_3x3_attack_wallets set last_draw_turn=3 where lobby_id=r and actor_id=h;
 insert into public.chaotic_preview_3x3_contact_intents(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attacker_creature_instance_id,defender_creature_instance_id,
  attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact
 )
 select r,3,h,g,4,4,a.creature_instance_id,d.creature_instance_id,4,4,a.hp_remaining,d.hp_remaining
 from public.chaotic_preview_3x3_hp_wallets a join public.chaotic_preview_3x3_hp_wallets d using(lobby_id)
 where a.lobby_id=r and a.actor_id=h and d.actor_id=g and a.position=4 and d.position=4;
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_prepare_preview_3x3_borrowed_105(r,loan,3);
 perform public.chaotic_open_preview_3x3_borrowed_105_priority(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 if hold_defense then return loan;end if;
 if choice is null then
  perform public.chaotic_pass_preview_3x3_borrowed_105_priority(r,3);
 else
  perform public.chaotic_preview_duardin_borrowed_105_protection(r,3,choice);
 end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 return loan;
end;
$setup$;

\if :{?bomb_borrowed_seed_only}
\else
\if :{?bomb_borrowed_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); loan uuid;
begin
 loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),
  'Equipamento ainda precisa de resposta defensiva completa');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_plans where lobby_id=r and turn_no=3
   and custody_id=loan and points_available=1 and state='defender_passed_preview')
 then raise exception 'O fixture não preparou a Bomba revelada e o empréstimo de um ponto';end if;
 raise exception 'RED: o 105 emprestado parou na guarda de equipamento com a Bomba já revelada';
end;
$red$;
\else
\if :{?bomb_borrowed_concurrency}
select pg_temp.prepare_borrowed_vento_on_revealed_bomb(:'lobby',:'host',:'guest',hold_defense=>true);
commit;
\else
do $terminal$
declare
 r uuid; h uuid; g uuid; loan uuid;
 attacker_hp integer;
 hit jsonb;
 blast jsonb;
begin
 foreach attacker_hp in array array[25,40] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>attacker_hp);
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Somente atacante');
  perform set_config('request.jwt.claim.sub',h::text,true);
  hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if not hit @> '{"points_before":1,"points_after":0,"hp_before":5,"hp_after":0,
    "borrowed_card_returned":true,"training_outcome_recorded":false,"optional_reveal_pending":false}'::jsonb
   or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody where id=loan
    and source_actor_id=g and borrower_id=h and custody_state='released' and released_turn=3)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g
    and attack_instance_id='borrowed-vento-105' and card_state='deck' and not original_card_consumed and spent_turn is null)
   or exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=h
    and attack_instance_id='borrowed-vento-105')
   or not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r
    and turn_no=3 and custody_id=loan and defender_id=g and defender_slot=4 and hp_before=5)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=3
    and owner_id=g and revealed_turn=1 and borrowed_custody_id=loan and evidence_damage_turn is null)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=3)
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=3)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or public.chaotic_get_preview_3x3_borrowed_105_priority(r)->>'optional_reveal_pending' is distinct from 'false'
   or public.chaotic_get_preview_3x3_bomb_205(r)->>'status' is distinct from 'awaiting_target'
  then raise exception 'Custo, devolução, recibo emprestado ou origem da Bomba inválidos: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_borrowed_105_reveal(%L,3,null,true)',r),'Conclua a Bomba');
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_pass_turn(%L,3)',r),'Conclua o efeito');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
  if blast->>'draw' is distinct from (attacker_hp=25)::text
   or blast->>'hp_after' is distinct from (attacker_hp-25)::text
   or blast->>'winner_id' is distinct from (case when attacker_hp>25 then h::text end)
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass')
   or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or public.chaotic_get_preview_3x3_borrowed_attacks(r)->'borrowed_attacks' is distinct from '[]'::jsonb
   or public.chaotic_get_preview_3x3_borrowed_105_priority(r)->>'state' is distinct from 'none'
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>4
  then raise exception 'A explosão perdeu o resultado ou repetiu pagamento ou dano: %',blast;end if;
  perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_get_preview_3x3_borrowed_attacks(%L)',r),'Somente participantes');
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_get_preview_3x3_borrowed_105_priority(%L)',r),'Acesso à reação');
 end loop;
end;
$terminal$;

do $choices$
declare r uuid; h uuid; g uuid; s record; hit jsonb; blast jsonb;
begin
 for s in select * from (values
  ('duardin_proteger',5,25,5,25,1,false),
  ('duardin_refletir',5,25,0,15,0,true),
  ('duardin_refletir',5,10,0,0,0,false),
  ('pass',10,25,5,25,2,false)
 ) v(choice,hp,attacker_hp,defender_after,attacker_after,tokens,explodes) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>s.attacker_hp,
   bomb_hp=>s.hp,choice=>s.choice);
  hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if (hit->>'hp_after')::integer<>s.defender_after
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.attacker_after
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)<>s.explodes
  then raise exception 'A escolha de Duardin ou o dano original da carta emprestada mudou: % %',s,hit;end if;
  if s.attacker_after=0 and not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
   and winner_id is null and defeated_id is null and duardin_reflection)
  then raise exception 'O tabuleiro sem alvos perdeu o empate da reflexão';end if;
  if s.explodes then
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,4,1);
   perform set_config('request.jwt.claim.sub',h::text,true);
   blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
   if blast->>'draw' is distinct from 'true' or blast->>'hp_before' is distinct from '15'
   then raise exception 'Explosão e reflexão do empréstimo não foram contabilizadas separadamente: %',blast;end if;
  end if;
 end loop;
end;
$choices$;

do $guards$
declare r uuid; h uuid; g uuid; loan uuid; s record;
begin
 for s in select * from (values ('another-205',true),(null,true),('gear-205',false)) v(equipment,revealed) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,equipment=>s.equipment,reveal_bomb=>s.revealed,hold_defense=>true);
  update public.chaotic_preview_3x3_allies set remaining_tokens=0 where lobby_id=r and actor_id=g;
  perform public.chaotic_pass_preview_3x3_borrowed_105_priority(r,3);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Equipamento ainda precisa');
  if s.equipment is null then
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_settle_preview_3x3_borrowed_105_base(%L,3)',r),'Bomba de Fogo revelada exige');
  end if;
  if exists(select 1 from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=r)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or (select custody_state from public.chaotic_preview_3x3_temporary_card_custody where id=loan)<>'held'
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
  then raise exception 'A guarda alterou o empréstimo, os pontos ou os recibos';end if;
 end loop;
end;
$guards$;

do $continuation$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); hit jsonb; blast jsonb;
begin
 perform pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,guest_last=>false,host_leader_slot=>5);
 hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,4,1);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_respond_preview_3x3_bomb_205(%L,3,1,%L)',r,'pass'),'Somente o controlador');
 perform set_config('request.jwt.claim.sub',h::text,true);
 blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'duardin_proteger');
 if blast->>'hp_after' is distinct from '25' or blast->>'damage_prevented' is distinct from '25'
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=h and position=5)<>1
  or public.chaotic_get_preview_3x3_borrowed_105_priority(r)->>'optional_reveal_pending' is distinct from 'true'
  or public.chaotic_get_preview_3x3_resume_status(r)->>'phase' is distinct from 'awaiting_optional_reveal'
 then raise exception 'A proteção da Bomba ou a retomada do efeito emprestado falhou: %',blast;end if;
 perform public.chaotic_resolve_preview_3x3_borrowed_105_reveal(r,3,p_skip=>true);
 if (public.chaotic_pass_turn(r,3)).turn_no<>4
  or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
 then raise exception 'O empréstimo perdeu o recibo após o próximo turno';end if;
end;
$continuation$;

do $chain$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); loan uuid;
 first_blast jsonb; final_blast jsonb;
begin
 loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>35,guest_last=>false,arm_borrower=>true);
 perform public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,4,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 first_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
 if first_blast->>'next_blast_no' is distinct from '2'
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=3
   and blast_no=2 and owner_id=h and revealed_turn=2 and borrowed_custody_id=loan and evidence_damage_turn is null)
 then raise exception 'A segunda Bomba perdeu a custódia ou antecipou o desfecho: %',first_blast;end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,g,5,2);
 perform set_config('request.jwt.claim.sub',g::text,true);
 final_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,2,'pass');
 if final_blast->>'winner_id' is distinct from g::text
  or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r and bomb_205_blast_no=2)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=3)
 then raise exception 'Resultado da cadeia com Vento Forte emprestado inválido: %',final_blast;end if;
end;
$chain$;

create function pg_temp.reject_borrowed_bomb() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética na origem emprestada da Bomba';
end;
$trigger$;
create trigger test_reject_borrowed_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_borrowed_bomb();

do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); loan uuid;
begin
 loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,choice=>'duardin_refletir');
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>25
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
  or (select custody_state from public.chaotic_preview_3x3_temporary_card_custody where id=loan)<>'held'
  or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g and card_state='loaned')
  or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'Falha da Bomba deixou o empréstimo parcialmente liquidado';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 12 scenarios for a borrowed Vento Forte against a revealed Bomb' as result;
rollback;
\endif
\endif
\endif
