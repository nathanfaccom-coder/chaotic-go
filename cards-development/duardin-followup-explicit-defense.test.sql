-- Run on an isolated database with all combat pilots, before capture provenance.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

do $viper$
declare
 r uuid;
 h uuid;
 g uuid;
 tokens integer;
 receipt jsonb;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 foreach tokens in array array[0,2] loop
  r:=gen_random_uuid(); h:=gen_random_uuid(); g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>20,attack_id=>'106',hold_defense=>true);
  update public.chaotic_preview_3x3_allies set remaining_tokens=tokens where lobby_id=r and actor_id=g and position=4;
  perform set_config('request.jwt.claim.sub',g::text,true);
  if tokens=0 then
   if public.chaotic_preview_duardin_fallen_allies_protection(r,7)->>'status' is distinct from 'unavailable'
   then raise exception 'Viper offered a reaction without tokens';end if;
   perform public.chaotic_pass_preview_3x3_defense(r,7);
  else
   perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_preview_3x3_defense(%L,7)',r),'Atualize o Chaotic GO');
   if not exists(select 1 from public.chaotic_preview_3x3_defense_windows where lobby_id=r and turn_no=7
      and status='awaiting_defender' and defender_passed_at is null)
    or not exists(select 1 from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4
      and hp_remaining=20 and bomb_205_revealed_turn=1)
    or exists(select 1 from chaotic_internal.duardin_fallen_allies_intents where lobby_id=r and turn_no=7)
   then raise exception 'Rejected Viper pass changed HP, equipment or choice';end if;
   receipt:=public.chaotic_preview_duardin_fallen_allies_protection(r,7,'pass');
   if not receipt @> '{"status":"chosen","choice":"pass"}'
    or receipt is distinct from public.chaotic_preview_duardin_fallen_allies_protection(r,7,'pass')
   then raise exception 'Viper decline receipt changed on replay: %',receipt;end if;
  end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
  if hit.hp_before<>20 or hit.hp_after<>5 or hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,7)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>tokens
  then raise exception 'Viper charged a token or repeated damage after decline: %',hit;end if;
 end loop;
end;
$viper$;

do $fresh_viper$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,attack_id=>'106',hp=>20);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_preview_3x3_defense(%L,1)',r),'Atualize o Chaotic GO');
 perform public.chaotic_preview_duardin_fallen_allies_protection(r,1,'duardin_proteger');
 perform set_config('request.jwt.claim.sub',h::text,true);
 if (public.chaotic_apply_preview_3x3_training_fallen_allies(r,1)).duardin_prevented_damage<>15
 then raise exception 'Viper did not honor the choice with a newly reserved Bomb';end if;
end;
$fresh_viper$;
rollback;

\set bomb_borrowed_seed_only 1
\ir duardin-3x3-bomb-205-borrowed.test.sql

do $borrowed$
declare
 r uuid;
 h uuid;
 g uuid;
 loan uuid;
 tokens integer;
 receipt jsonb;
 hit jsonb;
begin
 foreach tokens in array array[0,2] loop
  r:=gen_random_uuid(); h:=gen_random_uuid(); g:=gen_random_uuid();
  loan:=pg_temp.prepare_borrowed_vento_on_revealed_bomb(r,h,g,bomb_hp=>10,hold_defense=>true);
  update public.chaotic_preview_3x3_allies set remaining_tokens=tokens where lobby_id=r and actor_id=g and position=4;
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_preview_3x3_borrowed_105_priority(%L,3)',r),'Somente o defensor');
  perform set_config('request.jwt.claim.sub',g::text,true);
  if tokens=0 then
   if public.chaotic_preview_duardin_borrowed_105_protection(r,3)->>'status' is distinct from 'unavailable'
   then raise exception 'Borrowed Vento Forte offered a reaction without tokens';end if;
   perform public.chaotic_pass_preview_3x3_borrowed_105_priority(r,3);
  else
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_pass_preview_3x3_borrowed_105_priority(%L,3)',r),'Atualize o Chaotic GO');
   if not exists(select 1 from public.chaotic_preview_3x3_borrowed_105_plans where lobby_id=r and turn_no=3
      and state='awaiting_defender' and defender_passed_at is null and not payment_applied and not damage_applied)
    or not exists(select 1 from public.chaotic_preview_3x3_temporary_card_custody where id=loan and custody_state='held')
    or exists(select 1 from chaotic_internal.duardin_borrowed_105_reactions where lobby_id=r and turn_no=3)
   then raise exception 'Rejected borrowed pass changed priority, custody or choice';end if;
   receipt:=public.chaotic_preview_duardin_borrowed_105_protection(r,3,'pass');
   if not receipt @> '{"status":"chosen","choice":"pass"}'
    or receipt is distinct from public.chaotic_preview_duardin_borrowed_105_protection(r,3,'pass')
   then raise exception 'Borrowed decline receipt changed on replay: %',receipt;end if;
  end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  hit:=public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3);
  if not hit @> '{"hp_before":10,"hp_after":5,"borrowed_card_returned":true}'
   or hit is distinct from public.chaotic_settle_preview_3x3_duardin_borrowed_105_base(r,3)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>tokens
  then raise exception 'Borrowed Vento Forte changed the decline or settlement on replay: %',hit;end if;
 end loop;
end;
$borrowed$;
select 'PASS: Viper and borrowed Vento Forte kept eligible windows open, replayed declines and preserved native passes without tokens' as result;
rollback;
