-- Run on a disposable 3x3 training database with the original borrowed 105 RPCs.
\set duardin_seed_only 1
\ir duardin-113-114-integration.test.sql

create function pg_temp.seed_duardin_borrowed_105(
 room uuid,borrower uuid,owner uuid,
 target_slot integer default 4,target_hp integer default 20,source_hp integer default 20,
 defender_tokens integer default 2,borrower_protector integer default null,
 last_defender boolean default false,last_borrower boolean default false,
 defender_has_duardin boolean default true
) returns uuid language plpgsql
as $seed$
declare
 custody uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_duardin_fallen_allies(room,borrower,owner,target_slot,target_hp,source_hp,
  defender_tokens,borrower_protector,last_defender,last_borrower,defender_has_duardin);
 -- The shared fixture prepares authentic formation snapshots. Replace its
 -- synthetic owned-card data with the original custody path from turn 1.
 delete from public.chaotic_preview_3x3_attack_spends where lobby_id=room;
 delete from public.chaotic_preview_3x3_attack_projections where lobby_id=room;
 insert into public.chaotic_preview_3x3_attack_wallets(
  lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards
 ) values(room,owner,1,1,1,3);
 insert into public.chaotic_preview_3x3_attack_hand(
  lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state
 ) values(room,owner,1,'original-105',1,'loaned');
 update public.chaotic_game_nodes set data=data||
  '[{"id":"original-105","tipoCarta":"Ataque","nome":"Vento Forte","quantidade":1}]'::jsonb
 where user_id=owner and node_path='album';
 insert into public.chaotic_preview_3x3_temporary_card_custody(
  id,lobby_id,source_actor_id,borrower_id,source_card_slot,
  source_attack_instance_id,catalog_attack_id,granted_turn,custody_state
 ) values(custody,room,owner,borrower,1,'original-105','105',1,'held');
 update public.chaotic_match_turns set turn_no=2,current_player=owner,last_player=borrower where lobby_id=room;
 update public.chaotic_match_turns set turn_no=3,current_player=borrower,last_player=owner where lobby_id=room;
 update public.chaotic_preview_3x3_attack_wallets set last_draw_turn=3 where lobby_id=room and actor_id=borrower;
 insert into public.chaotic_preview_3x3_contact_intents(
  lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
  attacker_creature_instance_id,defender_creature_instance_id,
  attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact
 ) values(room,3,borrower,owner,4,target_slot,'H4','G'||target_slot,4,4,source_hp,target_hp);
 perform set_config('request.jwt.claim.sub',borrower::text,true);
 perform public.chaotic_prepare_preview_3x3_borrowed_105(room,custody,3);
 perform public.chaotic_open_preview_3x3_borrowed_105_priority(room,3);
 perform set_config('request.jwt.claim.sub',owner::text,true);
 return custody;
end;
$seed$;

\if :{?borrowed_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 result jsonb;
begin
 perform pg_temp.seed_duardin_borrowed_105(r,h,g);
 perform public.chaotic_pass_preview_3x3_borrowed_105_priority(r,3);
 perform set_config('request.jwt.claim.sub',h::text,true);
 result:=public.chaotic_settle_preview_3x3_borrowed_105_base(r,3);
 if result->>'hp_after' is distinct from '15' or result->>'borrowed_card_returned' is distinct from 'true'
 then raise exception 'Unexpected original borrowed settlement: %',result;end if;
 raise exception 'RED: the only defender response passed priority and Duardin took 5 damage, with both tokens intact';
end;
$red$;
\else
\if :{?borrowed_concurrency}
select pg_temp.seed_duardin_borrowed_105(:'lobby',:'host',:'guest',target_hp=>5,source_hp=>10,
 last_defender=>true,last_borrower=>true);
commit;
\else

create function pg_temp.expect_borrowed_error(statement text,message text)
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

create function pg_temp.reject_borrowed_archive() returns trigger language plpgsql
as $check$
begin
 if current_setting('duardin.test_reject_borrowed_archive',true)='on' then
  raise exception 'Falha sintética no histórico do empréstimo';
 end if;
 return new;
end;
$check$;
create trigger test_reject_borrowed_archive before insert on public.chaotic_training_match_history
 for each row execute function pg_temp.reject_borrowed_archive();

do $test$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
 loan uuid;
 offer jsonb;
 result jsonb;
 target_hp integer;
 source_hp integer;
 spent integer;
 protected boolean;
 reflected boolean;
 terminal boolean;
 winner uuid;
 defeated uuid;
 crystal boolean;
begin
 for s in select * from (values
  (4,20,30,2,true,'duardin_proteger',null,null,false,false),
  (5,20,30,2,true,'duardin_proteger',null,null,false,false),
  (4,5,30,1,true,'duardin_proteger',null,null,true,false),
  (4,20,30,1,true,'pass',null,null,false,false),
  (4,20,30,0,true,null,null,null,false,false),
  (4,20,30,2,false,null,null,null,false,false),
  (4,20,30,2,true,'duardin_refletir',null,null,false,false),
  (4,20,30,2,true,'duardin_refletir',5,'duardin_proteger',false,false),
  (4,20,10,2,true,'duardin_refletir',4,'pass',false,true),
  (4,5,30,2,true,'duardin_refletir',4,'duardin_proteger',true,false),
  (4,5,10,2,true,'duardin_refletir',null,null,true,true),
  (4,5,30,2,true,'pass',null,null,true,false),
  (4,5,10,2,true,'duardin_refletir',null,null,false,false)
 ) v(slot,hp,att_hp,tokens,duardin,choice,host_duardin,response,last_d,last_a)
 loop
  r:=gen_random_uuid(); h:=gen_random_uuid(); g:=gen_random_uuid();
  loan:=pg_temp.seed_duardin_borrowed_105(r,h,g,s.slot,s.hp,s.att_hp,s.tokens,s.host_duardin,s.last_d,s.last_a,s.duardin);
  protected:=s.choice is not distinct from 'duardin_proteger';
  reflected:=s.choice is not distinct from 'duardin_refletir';
  spent:=case when protected then 1 when reflected then 2 else 0 end;
  target_hp:=case when protected then s.hp else greatest(0,s.hp-5) end;
  source_hp:=case when reflected and s.response is distinct from 'duardin_proteger' then greatest(0,s.att_hp-10) else s.att_hp end;
  terminal:=(target_hp=0 and s.last_d) or (source_hp=0 and s.last_a);
  winner:=case when target_hp=0 and s.last_d and not (source_hp=0 and s.last_a) then h
   when source_hp=0 and s.last_a and not (target_hp=0 and s.last_d) then g end;
  defeated:=case when winner=h then g when winner=g then h end;
  crystal:=protected and s.slot=4 and s.hp=20;
  if crystal then
   update public.chaotic_game_nodes set data=data||
    '{"equipamentos":[null,null,null,"E206",null,null]}'::jsonb
   where user_id=g and node_path='decks/3x3_slot_1';
   update public.chaotic_game_nodes set data=data||
    '[{"id":"E206","nome":"Bracelete de cristal","tipoCarta":"Equipamento"}]'::jsonb
   where user_id=g and node_path='album';
  end if;
  if terminal and reflected then
   insert into public.chaotic_preview_3x3_attack_hand(
    lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state
   ) values(r,g,2,'original-extra',2,'loaned');
   update public.chaotic_game_nodes set data=data||
    '[{"id":"original-extra","nome":"Ácido Gástrico","tipoCarta":"Ataque"}]'::jsonb
   where user_id=g and node_path='album';
   insert into public.chaotic_preview_3x3_temporary_card_custody(
    id,lobby_id,source_actor_id,borrower_id,source_card_slot,
    source_attack_instance_id,catalog_attack_id,granted_turn,custody_state
   ) values(gen_random_uuid(),r,g,h,2,'original-extra','101',1,'held');
  end if;

  offer:=public.chaotic_preview_duardin_borrowed_105_protection(r,3);
  if s.choice is null then
   if offer->>'status' is distinct from 'unavailable' then raise exception 'Unexpected borrowed choice: %',offer;end if;
   perform public.chaotic_pass_preview_3x3_borrowed_105_priority(r,3);
  else
   if offer is distinct from jsonb_build_object('turn_no',3,'status','awaiting_choice','tokens',s.tokens,
      'target_slot',s.slot,'raw_damage',5,'reflect_available',s.slot=4 and s.tokens>=2)
   then raise exception 'Incorrect borrowed quote for %: %',s,offer;end if;
   if s.slot<>4 or s.tokens<2 then
    perform pg_temp.expect_borrowed_error(format(
     'select public.chaotic_preview_duardin_borrowed_105_protection(%L,3,%L)',r,'duardin_refletir'),
     'Contra-ataque emprestado indisponível');
   end if;
   perform public.chaotic_preview_duardin_borrowed_105_protection(r,3,s.choice);
   if public.chaotic_preview_duardin_borrowed_105_protection(r,3,s.choice)->>'choice' is distinct from s.choice
    or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
   then raise exception 'Choice changed the wallet or failed to replay';end if;
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_preview_duardin_borrowed_105_protection(%L,3,%L)',r,
    case when s.choice='pass' then 'duardin_proteger' else 'pass' end),'já registrada');
  end if;
  perform pg_temp.expect_borrowed_error(format(
   'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Somente atacante');
  perform set_config('request.jwt.claim.sub',h::text,true);
  if s.choice is not null then
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_settle_preview_3x3_borrowed_105_base(%L,3)',r),'Reação Duardin reservada');
  end if;
  if s.host_duardin is not null then
   offer:=public.chaotic_preview_duardin_borrowed_105_reflection(r,3);
   if offer->>'status' is distinct from 'awaiting_choice' or offer->>'raw_damage' is distinct from '10'
    or offer->>'reflect_available' is distinct from 'false'
   then raise exception 'Reflected damage quote invalid: %',offer;end if;
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Escolha a reação do atacante');
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_preview_duardin_borrowed_105_reflection(%L,3,%L)',r,'duardin_refletir'),'Escolha inválida');
   perform public.chaotic_preview_duardin_borrowed_105_reflection(r,3,s.response);
  end if;
  if terminal and winner is not null then
   perform set_config('duardin.test_reject_borrowed_archive','on',true);
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(%L,3)',r),'Falha sintética');
   perform set_config('duardin.test_reject_borrowed_archive','off',true);
   if exists(select 1 from public.chaotic_preview_3x3_borrowed_105_base_events where lobby_id=r)
    or exists(select 1 from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody where id=loan and custody_state='held')
    or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>0
    or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.att_hp
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=s.slot)<>s.hp
   then raise exception 'Archive failure left partial borrowed damage, tokens or custody';end if;
  end if;
  result:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if result is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or result->>'hp_after' is distinct from target_hp::text or result->>'points_after' is distinct from '3'
   or result->>'duardin_prevented_damage' is distinct from (case when protected then 5 else 0 end)::text
   or result->>'reflected_damage' is distinct from (case when reflected then 10 else 0 end)::text
   or result->>'optional_reveal_pending' is distinct from (not (protected or terminal))::text
   or result->>'training_outcome_recorded' is distinct from terminal::text
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>source_hp
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens-spent
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>1
   or (select count(*) from public.chaotic_preview_3x3_borrowed_105_base_events
       where lobby_id=r and custody_id=loan and hp_after=target_hp)<>1
   or not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody where id=loan and custody_state='released' and released_turn=3)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g
    and card_slot=1 and attack_instance_id='original-105' and card_state='deck' and not original_card_consumed)
  then raise exception 'Wrong damage, receipt or custody for %: %',s,result;end if;
  if crystal and not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_equipment_audits
   where lobby_id=r and catalog_equipment_id='206' and original_owner_verified and not equipment_effect_applied)
  then raise exception 'The original neutral equipment audit was bypassed';end if;
  if terminal and reflected and not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody
   where lobby_id=r and source_card_slot=2 and custody_state='released' and released_turn=3)
  then raise exception 'Terminal reflection left another loan held';end if;
  if s.host_duardin is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=s.host_duardin)<>(case when s.response='duardin_proteger' then 1 else 2 end)
  then raise exception 'Wrong cost against reflection';end if;
  if (select count(*) from public.chaotic_preview_3x3_borrowed_105_knockouts where lobby_id=r and custody_id=loan)<>(target_hp=0)::integer
    or (select count(*) from public.chaotic_preview_duardin_105_knockouts(r)
        where duardin_reflection and catalog_attack_id='105' and defender_id=h)<>(source_hp=0)::integer
  then raise exception 'Wrong borrowed knockouts for %',s;end if;
  if terminal then
   if not exists(select 1 from public.chaotic_preview_3x3_training_outcomes
    where lobby_id=r and decided_turn=3 and winner_id is not distinct from winner and defeated_id is not distinct from defeated
     and duardin_reflection=reflected)
    or (select status from public.chaotic_match_turns where lobby_id=r) is distinct from 'finished'
   then raise exception 'Wrong terminal borrowed outcome for %',s;end if;
  elsif protected then
   if public.chaotic_get_preview_3x3_resume_status(r)->>'phase' is distinct from 'damage_settled'
    or public.chaotic_get_preview_3x3_borrowed_105_priority(r)->>'optional_reveal_pending' is distinct from 'false'
   then raise exception 'Protected borrowed attack cannot resume without revealing';end if;
   perform pg_temp.expect_borrowed_error(format(
    'select public.chaotic_resolve_preview_3x3_borrowed_105_reveal(%L,3,null,true)',r),'exige pagamento e dano-base');
   perform public.chaotic_pass_turn(r,3);
  else
   if public.chaotic_get_preview_3x3_resume_status(r)->>'phase' is distinct from 'awaiting_optional_reveal'
   then raise exception 'Positive borrowed damage lost its reveal phase';end if;
   perform pg_temp.expect_borrowed_error(format('select public.chaotic_pass_turn(%L,3)',r),'Decida ou dispense');
   perform public.chaotic_resolve_preview_3x3_borrowed_105_reveal(r,3,null,true);
   if public.chaotic_get_preview_3x3_resume_status(r)->>'phase' is distinct from 'damage_settled'
   then raise exception 'Borrowed reveal could not resume the settled turn';end if;
   perform public.chaotic_pass_turn(r,3);
  end if;
  if result is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
  then raise exception 'Borrower could not recover original receipt after turn advance or outcome';end if;
 end loop;
end;
$test$;
select 'PASS: 13 borrowed 105 cases covering choices, reflection, reveal, custody, knockout and replay' as result;
\endif
\endif
\if :{?borrowed_concurrency}
\else
rollback;
\endif
