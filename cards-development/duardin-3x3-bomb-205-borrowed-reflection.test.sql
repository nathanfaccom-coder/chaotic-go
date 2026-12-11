-- Run only in a disposable PostgreSQL training database.
\set bomb_borrowed_seed_only 1
\ir duardin-3x3-bomb-205-borrowed.test.sql

\if :{?bomb_borrowed_reflection_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); hit jsonb;
begin
 perform pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>20,bomb_hp=>25,
  choice=>'duardin_refletir',equipment=>null,reveal_bomb=>false,arm_borrower=>true);
 hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
 if not hit @> '{"hp_before":25,"hp_after":20,"reflected_damage":10,"borrowed_card_returned":true,
    "training_outcome_recorded":true}'::jsonb
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=h and turn_no=2)
  or not exists(select 1 from chaotic_internal.duardin_3x3_reflection_events where lobby_id=r and turn_no=3
   and attacker_id=h and hp_before=10 and hp_after=0 and settled)
  or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r and winner_id=g)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
 then raise exception 'A reprodução não encontrou a vitória prematura no empréstimo refletido: %',hit;end if;
 raise exception 'RED: a reflexão letal do Vento Forte emprestado declarou vitória sem abrir a Bomba revelada do atacante';
end;
$red$;
\else
\if :{?bomb_borrowed_reflection_concurrency}
select pg_temp.prepare_borrowed_vento_on_revealed_bomb(:'lobby',:'host',:'guest',
 attacker_hp=>20,bomb_hp=>25,choice=>'duardin_refletir',equipment=>null,reveal_bomb=>false,arm_borrower=>true);
commit;
\else
do $lethal$
declare r uuid; h uuid; g uuid; loan uuid; defender_hp integer; hit jsonb; blast jsonb;
begin
 foreach defender_hp in array array[25,40] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>20,bomb_hp=>defender_hp,
   choice=>'duardin_refletir',equipment=>null,reveal_bomb=>false,arm_borrower=>true);
  hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if not hit @> jsonb_build_object('points_before',1,'points_after',0,'hp_before',defender_hp,
   'hp_after',defender_hp-5,'reflected_damage',10,'borrowed_card_returned',true,
   'training_outcome_recorded',false,'optional_reveal_pending',false)
   or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=3
    and owner_id=h and owner_instance_id='H4' and revealed_turn=2 and borrowed_custody_id=loan
    and hp_before=10 and raw_damage=5 and native_damage_turn is null)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=3
    and owner_id=h and borrowed_custody_id=loan and reflection_origin and borrowed_root_turn is null)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=3)
   or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r and turn_no=3)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>0
   or not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody where id=loan and released_turn=3 and custody_state='released')
   or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g
    and attack_instance_id='borrowed-vento-105' and card_state='deck' and not original_card_consumed)
  then raise exception 'O nocaute refletido, o empréstimo ou o desfecho provisório divergiu: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_resolve_preview_3x3_borrowed_105_reveal(%L,3,null,true)',r),'Conclua a Bomba');
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,3)',r),'Conclua o efeito');
  perform public.chaotic_target_preview_3x3_bomb_205(r,3,g,4,1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
  if blast->>'draw' is distinct from (defender_hp=25)::text
   or blast->>'winner_id' is distinct from (case when defender_hp=40 then g::text end)
   or blast->>'hp_after' is distinct from greatest(0,defender_hp-30)::text
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass')
  then raise exception 'Desfecho incorreto da Bomba após a reflexão: %',blast;end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  if hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>4
  then raise exception 'O reenvio da reflexão emprestada alterou o recibo ou o custo';end if;
 end loop;
end;
$lethal$;

do $guards$
declare r uuid; h uuid; g uuid; s record; hit jsonb; offer jsonb;
begin
 for s in select * from (values
  (20,25,5,'duardin_proteger',10,false),
  (25,25,null,null,5,false),
  (20,5,null,null,0,true)
 ) v(host_hp,guest_hp,protector,response,survivor_hp,draw) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>s.host_hp,bomb_hp=>s.guest_hp,
   choice=>'duardin_refletir',equipment=>null,host_leader_slot=>s.protector,reveal_bomb=>false,arm_borrower=>true);
  if s.response is not null then
   offer:=public.chaotic_preview_duardin_borrowed_105_reflection(r,3);
   if not offer @> '{"raw_damage":10,"reflect_available":false,"target_slot":4}'::jsonb
   then raise exception 'O reflexo deixou de ser protegível ou permitiu reflexão recursiva: %',offer;end if;
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_preview_duardin_borrowed_105_reflection(%L,3,%L)',r,'duardin_refletir'),'Escolha inválida');
   perform public.chaotic_preview_duardin_borrowed_105_reflection(r,3,s.response);
  end if;
  hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if (hit->>'hp_after')::integer<>s.guest_hp-5
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.survivor_hp
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r)
   or (s.protector is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=s.protector)<>1)
   or s.draw is distinct from exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
    and winner_id is null and defeated_id is null and duardin_reflection)
  then raise exception 'Bomba indevida ou reflexo incorreto no cenário %: %',s,hit;end if;
 end loop;
end;
$guards$;

do $two_bombs$
declare
 r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); loan uuid;
 hit jsonb; first_blast jsonb; second_blast jsonb;
begin
 loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>20,bomb_hp=>5,guest_last=>false,
  choice=>'duardin_refletir',arm_borrower=>true,host_last=>false);
 hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
 if not hit @> '{"hp_after":0,"reflected_damage":10,"training_outcome_recorded":false,"optional_reveal_pending":false}'::jsonb
  or not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r and turn_no=3
   and defender_id=g and custody_id=loan)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=1
   and owner_id=g and borrowed_custody_id=loan and not reflection_origin)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no>1)
 then raise exception 'O nocaute duplo perdeu a prioridade da Bomba do defensor: %',hit;end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,5,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 first_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
 if first_blast->>'next_blast_no' is distinct from '2'
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=2
   and owner_id=h and borrowed_custody_id=loan and reflection_origin and parent_blast_no=1)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'O recibo da primeira Bomba perdeu o atacante refletido: %',first_blast;end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,g,5,2);
 perform set_config('request.jwt.claim.sub',g::text,true);
 second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,3,2,'pass');
 if second_blast->>'hp_after' is distinct from '15'
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=3)
  or (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)<>2
 then raise exception 'O nocaute duplo encerrou o treino com reservas vivas: %',second_blast;end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 if public.chaotic_get_preview_3x3_borrowed_105_priority(r)->>'optional_reveal_pending' is distinct from 'true'
  or first_blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass')
 then raise exception 'Revelação ou reenvio não restaurado após a segunda Bomba';end if;
 perform public.chaotic_resolve_preview_3x3_borrowed_105_reveal(r,3,p_skip=>true);
 if (public.chaotic_pass_turn(r,3)).turn_no<>4
  or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
 then raise exception 'O turno não avançou após a cadeia e a revelação do empréstimo';end if;
end;
$two_bombs$;

create function pg_temp.reject_borrowed_reflected_origin() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética na origem da reflexão emprestada';
end;
$trigger$;
create trigger test_reject_borrowed_reflected_origin before insert on chaotic_internal.duardin_3x3_bomb_205_reflected_origins
 for each row execute function pg_temp.reject_borrowed_reflected_origin();
do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); loan uuid;
begin
 loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,attacker_hp=>20,bomb_hp=>5,guest_last=>false,
  choice=>'duardin_refletir',arm_borrower=>true,host_last=>false);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>10
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
  or (select custody_state from public.chaotic_preview_3x3_temporary_card_custody where id=loan)<>'held'
  or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A reflexão emprestada deixou o nocaute duplo parcialmente liquidado';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 7 cases for Bomb 205 after reflected borrowed Vento Forte, including both knockouts and rollback' as result;
rollback;
\endif
\endif
