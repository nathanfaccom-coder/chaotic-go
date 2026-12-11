-- Run in the isolated training database only.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

create function pg_temp.prepare_vento_on_revealed_bomb(
 r uuid,h uuid,g uuid,bomb_hp integer default 5,attacker_hp integer default 25,
 host_last boolean default true,guest_last boolean default true,defender_choice text default null,
 holder_equipment text default 'gear-205'
) returns void language plpgsql as $setup$
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>bomb_hp+15,hp_att=>attacker_hp,
  terminal=>guest_last,attacker_terminal=>host_last);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform public.chaotic_pass_turn(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}');
 if holder_equipment is distinct from 'gear-205' then
  update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}',to_jsonb(holder_equipment))
  where user_id=g and node_path='decks/3x3_slot_1';
  update public.chaotic_game_nodes set data=data||jsonb_build_array(
   jsonb_build_object('id',holder_equipment,'tipoCarta','Equipamento','nome','Bomba de Fogo'))
  where user_id=g and node_path='album';
 end if;
 perform pg_temp.prepare_3x3_second_bomb_attack(r,g,h,bomb_hp,'105',false,defender_choice,t=>3);
end;
$setup$;

\if :{?bomb_vento_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,3)',r),'somente defensor SEM equipamento');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
 then raise exception 'The fixture did not reproduce a previously activated Bomb at 5 HP';end if;
 raise exception 'RED: o Vento Forte pago recusou o defensor de 5 HP com a Bomba revelada no primeiro turno';
end;
$red$;
\else
\if :{?bomb_vento_concurrency}
select pg_temp.prepare_vento_on_revealed_bomb(:'lobby',:'host',:'guest');
commit;
\else
do $terminal$
declare
 r uuid;
 h uuid;
 g uuid;
 attacker_hp integer;
 hit public.chaotic_preview_3x3_training_damage_events;
 receipt jsonb;
begin
 foreach attacker_hp in array array[25,40] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g,attacker_hp=>attacker_hp);
  hit:=public.chaotic_apply_preview_3x3_training_base_105(r,3);
  if hit.hp_before<>5 or hit.hp_after<>0 or hit.damage_dealt<>5 or hit.optional_reveal_pending or not hit.effects_fully_resolved
   or hit is distinct from public.chaotic_apply_preview_3x3_training_base_105(r,3)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts
     where lobby_id=r and turn_no=3 and defender_id=g and catalog_attack_id='105')
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=3
     and owner_id=g and revealed_turn=1 and not reflection_origin and poison_source_turn is null)
   or (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r)<>1
   or (select hp_max from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>25
  then raise exception 'The paid 105 lost a knockout, deferred result, or original HP bonus';end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_pass_turn(%L,3)',r),'Conclua o efeito');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
  if receipt->>'draw' is distinct from (attacker_hp=25)::text
   or receipt->>'winner_id' is distinct from (case when attacker_hp>25 then h::text end)
   or receipt->>'hp_after' is distinct from (attacker_hp-25)::text
   or hit is distinct from public.chaotic_apply_preview_3x3_training_base_105(r,3)
   or receipt is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass')
  then raise exception 'The postponed result or original hit was lost on replay: %',receipt;end if;
 end loop;
end;
$terminal$;

do $reactions$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  ('protected',5,25,'duardin_proteger',5,1,false),
  ('survives',10,25,null,5,2,false),
  ('empty-board',5,10,'duardin_refletir',0,0,true)
 ) v(scenario,holder_hp,attacker_hp,choice,remaining,tokens,draw)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g,s.holder_hp,s.attacker_hp,defender_choice=>s.choice);
  hit:=public.chaotic_apply_preview_3x3_training_base_105(r,3);
  if hit.hp_before is distinct from s.holder_hp or hit.hp_after is distinct from s.remaining
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)
     is distinct from s.tokens
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or s.draw is distinct from exists(select 1 from public.chaotic_preview_3x3_training_outcomes
    where lobby_id=r and winner_id is null and duardin_reflection)
  then raise exception 'A protected or surviving holder, or a no-target draw, changed: %',s;end if;
 end loop;
end;
$reactions$;

do $guards$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g,holder_equipment=>'another-205');
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,3)',r),'somente defensor SEM equipamento');
 r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
 perform pg_temp.seed_3x3_bomb_205(r,h,g);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
 perform public.chaotic_pass_preview_3x3_defense(r,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,1)',r),'somente defensor SEM equipamento');
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r)
 then raise exception 'A reservation became a reveal during Vento Forte';end if;
end;
$guards$;

do $continuation$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g,host_last=>false,guest_last=>false);
 hit:=public.chaotic_apply_preview_3x3_training_base_105(r,3);
 if not hit.optional_reveal_pending then raise exception 'A surviving team lost the original optional reveal';end if;
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_resolve_preview_3x3_vento_reveal(%L,3,null,true)',r),'Conclua a Bomba');
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_target_preview_3x3_bomb_205(r,3,h,5,1);
 perform public.chaotic_respond_preview_3x3_bomb_205(r,3,1,'pass');
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_resolve_preview_3x3_vento_reveal(r,3,p_skip=>true);
 if (public.chaotic_pass_turn(r,3)).turn_no<>4
  or (public.chaotic_apply_preview_3x3_training_base_105(r,3)).hp_after<>0
 then raise exception 'The continuing match cannot recover the hit after resolving the reveal';end if;
end;
$continuation$;

create function pg_temp.reject_vento_bomb() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética após o nocaute do Vento Forte';
end;
$trigger$;
create trigger test_reject_vento_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_vento_bomb();
do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_vento_on_revealed_bomb(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,3)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=3)
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'The failed Bomb left Vento Forte settled';end if;
end;
$rollback$;
set constraints all immediate;
select 'PASS: 9 cases for a revealed Bomb hit by Vento Forte, including guard, choices, knockouts, replay and rollback' as result;
\endif
\endif
\if :{?bomb_vento_concurrency}
\else
rollback;
\endif
