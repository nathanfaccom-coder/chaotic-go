-- Only for a disposable training database.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

create function pg_temp.prepare_3x3_bomb_reflection(
 r uuid,h uuid,g uuid,attack_id text default '105',host_hp integer default 15,
 source_hp integer default 5,host_last boolean default true,guest_last boolean default true,
 arm_host boolean default false,response text default 'pass'
) returns void language plpgsql as $setup$
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>source_hp+10,hp_att=>25,
  terminal=>guest_last,attacker_terminal=>host_last,host_leader_slot=>4);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform public.chaotic_pass_turn(r,1);
 perform pg_temp.prepare_3x3_second_bomb_attack(r,h,g,host_hp,attack_id,arm_host,'duardin_refletir',response);
end;
$setup$;

\if :{?bomb_reflection_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_bomb_reflection(r,h,g);
 perform public.chaotic_apply_preview_3x3_training_base_105(r,2);
 if exists(select 1 from chaotic_internal.duardin_3x3_reflection_events
  where lobby_id=r and turn_no=2 and attacker_id=g and hp_before=5 and hp_after=0 and settled)
  and exists(select 1 from public.chaotic_preview_3x3_training_outcomes
   where lobby_id=r and winner_id=h and duardin_reflection)
  and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
 then raise exception 'RED: o Vento Forte pago e refletido derrubou o atacante com a Bomba revelada e registrou vitória antes da explosão';end if;
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
 then raise exception 'Unexpected absence of the reflected Bomb trigger';end if;
end;
$red$;
\else
\if :{?bomb_reflection_concurrency}
\if :{?bomb_reflection_browser}
select pg_temp.prepare_3x3_bomb_reflection(:'lobby',:'host',:'guest',response=>null);
\else
select pg_temp.prepare_3x3_bomb_reflection(:'lobby',:'host',:'guest');
\endif
commit;
\else
do $lethal$
declare
 r uuid;
 h uuid;
 g uuid;
 attack_id text;
 hit public.chaotic_preview_3x3_training_damage_events;
 receipt jsonb;
begin
 foreach attack_id in array array['105','106'] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_bomb_reflection(r,h,g,attack_id,case attack_id when '105' then 15 else 25 end);
  if attack_id='105' then
   hit:=public.chaotic_apply_preview_3x3_training_base_105(r,2);
   if hit is distinct from public.chaotic_apply_preview_3x3_training_base_105(r,2) then raise exception '105 replay changed';end if;
  else
   hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
   if hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,2) then raise exception '106 replay changed';end if;
  end if;
  if hit.hp_after<>10 or public.chaotic_get_preview_3x3_bomb_205(r)->>'status' is distinct from 'awaiting_target'
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=h and position=4)<>0
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins
    where lobby_id=r and turn_no=2 and owner_id=g and owner_instance_id='G4' and revealed_turn=1
     and catalog_attack_id=attack_id and hp_before=5
     and raw_damage=case attack_id when '105' then 5 else 15 end)
   or (attack_id='106') is distinct from exists(select 1 from public.chaotic_preview_3x3_poison_statuses
     where lobby_id=r and actor_id=h and source_turn=2)
  then raise exception 'The original damage, reflection, Bomb or surviving poison is incomplete: %',attack_id;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_pass_turn(%L,2)',r),'Conclua o efeito');
  perform public.chaotic_target_preview_3x3_bomb_205(r,2,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass');
  if receipt->>'draw' is distinct from 'true'
   or receipt is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass')
   or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r and decided_turn=2
    and winner_id is null and defeated_id is null and bomb_205_blast_no=1)
  then raise exception 'The reflected carrier did not get its final Bomb or its draw: %',receipt;end if;
 end loop;
end;
$lethal$;

do $guards$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  ('protected',15,5,'duardin_proteger',5,1,false),
  ('nonlethal',15,15,'pass',5,2,false),
  ('empty-board',5,5,'pass',0,2,true)
 ) v(scenario,host_hp,source_hp,response,remaining,tokens,draw)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_bomb_reflection(r,h,g,host_hp=>s.host_hp,source_hp=>s.source_hp,response=>s.response);
  hit:=public.chaotic_apply_preview_3x3_training_base_105(r,2);
  if hit.hp_after is distinct from s.host_hp-5
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)
    is distinct from s.remaining
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)
    is distinct from s.tokens
   or s.draw is distinct from exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
    and winner_id is null and duardin_reflection)
  then raise exception 'Original protected, nonlethal or no-target reflection changed: %',s;end if;
 end loop;
end;
$guards$;

do $double_ko$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
 receipt jsonb;
begin
 perform pg_temp.prepare_3x3_bomb_reflection(r,h,g,host_hp=>5,host_last=>false,guest_last=>false);
 hit:=public.chaotic_apply_preview_3x3_training_base_105(r,2);
 if hit.hp_after<>0 or not hit.optional_reveal_pending
  or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=2 and defender_id=h)
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g and reflection_origin)
 then raise exception 'A double knockout with living reserves did not retain both combat effects';end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,h,5,1);
 receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass');
 if receipt->>'hp_after' is distinct from '15' or receipt->>'winner_id' is not null
 then raise exception 'The double knockout with surviving reserves closed the match early';end if;
 perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,2)',r),'revelação');
 perform public.chaotic_resolve_preview_3x3_vento_reveal(r,2,p_skip=>true);
 if (public.chaotic_pass_turn(r,2)).turn_no<>3 then raise exception 'The finished Bomb and reveal did not release the turn';end if;
end;
$double_ko$;

do $two_bombs$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 first_receipt jsonb;
 second_receipt jsonb;
begin
 perform pg_temp.prepare_3x3_bomb_reflection(r,h,g,'106',5,5,false,false,true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending
  where lobby_id=r and blast_no=1 and owner_id=h and not reflection_origin)
 then raise exception 'The original defender Bomb must lead the double knockout chain';end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,g,5,1);
 first_receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass');
 if first_receipt->>'next_blast_no' is distinct from '2' or not exists(
  select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=2 and owner_id=g and reflection_origin
 ) then raise exception 'The reflected KO was lost after the first Bomb: %',first_receipt;end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,h,5,2);
 second_receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,2,'pass');
 if second_receipt->>'hp_after' is distinct from '15'
  or (select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and resolution_choice is not null)<>2
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'The simultaneous authentic reveals did not resolve once each: %',second_receipt;end if;
end;
$two_bombs$;

create function pg_temp.reject_reflected_bomb() returns trigger language plpgsql as $trigger$
begin
 if new.reflection_origin then raise exception 'Falha sintética ao abrir Bomba por reflexão';end if;
 return new;
end;
$trigger$;
create trigger test_reject_reflected_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_reflected_bomb();
do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_bomb_reflection(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,2)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>15
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=h and position=4)<>2
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r)
  or exists(select 1 from chaotic_internal.duardin_3x3_reflection_events where lobby_id=r and turn_no=2)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A failed reflected Bomb opening persisted damage, coins or outcome';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 8 Bomb reflection cases for paid 105/106, protection, surviving reserves, two Bombs, draw and rollback' as result;
\endif
\endif
\if :{?bomb_reflection_concurrency}
\else
rollback;
\endif
