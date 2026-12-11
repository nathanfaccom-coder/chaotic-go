-- Run only in a disposable PostgreSQL database with the original 108/109/115 RPCs.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

insert into public.chaotic_preview_card_reference(kind,card_id,card_name,base_damage,attack_cost,effect_text) values
 ('attack','108','SPEED',0,0,'Compre mais 1 carta do monte de cartas de ataque.'),
 ('attack','109','TORNADO',0,0,'Seu oponente embaralha a mão de cartas de ataque dele no monte e depois compra 2 cartas. Só pode ser usado se o seu campeão ativo tiver o elemento Ar.'),
 ('attack','115','SOPRO',0,0,'Pegue uma carta aleatória de ataque da mão do seu oponente e descarte.')
on conflict do nothing;
insert into public.chaotic_preview_3x3_element_catalog(attack_id,attack_name,element_fire,element_water,
 element_earth,element_air,element_data_shape,special_resolution)
 values ('108','SPEED',0,0,0,0,'danoElemental','none'),('109','TORNADO',0,0,0,0,'danoElemental','none'),
 ('115','SOPRO',0,0,0,0,'danoElemental','none') on conflict do nothing;

create function pg_temp.prepare_bomb_hand_effect(
 r uuid,h uuid,g uuid,attack_id text,host_hand integer default 2,host_deck integer default 1,
 guest_hand integer default 2,guest_deck integer default 1,defender_gear text default 'gear-205',
 natural_air boolean default true,guest_prepared boolean default true,guest_bomb boolean default true,
 hold_defense boolean default false
) returns void language plpgsql as $seed$
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>15,guest_bomb=>guest_bomb,
  defender_equipment=>defender_gear,host_creature=>case when attack_id='109' and natural_air then 'Guru' end,
  finish_attack=>false);
 update public.chaotic_preview_3x3_attack_wallets set total_cards=2+host_hand+host_deck
  where lobby_id=r and actor_id=h;
 insert into public.chaotic_preview_3x3_attack_hand(lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
  select r,h,n+1,'fixture-host-private-'||n,n+1,case when n<=least(host_hand,4) then 'hand' else 'deck' end
  from generate_series(1,host_hand+host_deck) n;
 if guest_prepared then
  insert into public.chaotic_preview_3x3_attack_wallets(lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards)
   values(r,g,1,2,6,guest_hand+guest_deck);
  insert into public.chaotic_preview_3x3_attack_hand(lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state)
   select r,g,n,'fixture-guest-private-'||n,n,case when n<=guest_hand then 'hand' else 'deck' end
   from generate_series(1,guest_hand+guest_deck) n;
 end if;
 perform pg_temp.prepare_3x3_second_bomb_attack(r,g,h,15,attack_id,false,t=>7,hold_defense=>hold_defense);
 if host_hand=5 then
  update public.chaotic_preview_3x3_attack_hand set card_state='hand' where lobby_id=r and actor_id=h and card_slot=6;
 end if;
end;
$seed$;

create function pg_temp.bomb_hand_effect_rpc(attack_id text) returns text language sql immutable as $rpc$
 select case attack_id when '108' then 'chaotic_apply_preview_3x3_training_speed_108'
  when '109' then 'chaotic_apply_preview_3x3_training_tornado_109'
  when '115' then 'chaotic_apply_preview_3x3_training_sopro_115' end
$rpc$;

\if :{?bomb_hand_effect_red}
do $red$
declare r uuid; h uuid; g uuid; id text;
begin
 foreach id in array array['108','109','115'] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_bomb_hand_effect(r,h,g,id);
  if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
    and catalog_attack_id=id and training_points_paid and training_card_spent and training_attack_cost=0
    and not training_damage_applied)
  then raise exception 'Fixture sem a revelação ou o pagamento original de %',id;end if;
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',pg_temp.bomb_hand_effect_rpc(id),r),
   'somente defensor SEM equipamento');
 end loop;
 raise exception 'RED: SPEED, TORNADO e SOPRO pagos recusaram a Bomba já revelada';
end;
$red$;
\else
\if :{?bomb_hand_effect_concurrency}
select pg_temp.prepare_bomb_hand_effect(:'lobby',:'host',:'guest',:'attack_id',hold_defense=>:hold_defense);
commit;
\else
-- The effect can change training hand rows exactly once. Keep the whole hand
-- snapshot to catch extra draws, rerolls, ownership changes and receipt leaks.
do $cases$
declare
 r uuid; h uuid; g uuid; s record; rpc text; e public.chaotic_preview_3x3_training_damage_events;
 hands jsonb; nodes jsonb; hp jsonb; tokens integer;
begin
 for s in select * from (values
  ('108',2,1,2,1,3,2,0,0,true),('108',5,1,2,1,5,2,0,0,true),('108',1,0,2,1,2,2,0,1,true),
  ('109',2,1,2,1,2,2,0,0,true),('109',2,1,0,3,2,2,0,0,true),('109',2,1,5,0,2,2,0,0,true),
  ('115',2,1,2,1,2,1,1,0,true),('115',2,1,0,3,2,0,0,0,true),
  ('108',2,1,2,1,3,2,0,0,false),('109',2,1,2,1,2,2,0,0,false),('115',2,1,2,1,2,1,1,0,false)
 ) v(id,h_hand,h_deck,g_hand,g_deck,h_after,g_after,discards,recycles,bomb) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();rpc:=pg_temp.bomb_hand_effect_rpc(s.id);
  perform pg_temp.prepare_bomb_hand_effect(r,h,g,s.id,s.h_hand,s.h_deck,s.g_hand,s.g_deck,
   guest_bomb=>s.bomb,hold_defense=>true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',rpc,r),'defensor precisa passar');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',rpc,r),'Apenas o atacante');
  perform set_config('request.jwt.claim.sub',h::text,true);
  select jsonb_agg(to_jsonb(w) order by actor_id,position) into hp from public.chaotic_preview_3x3_hp_wallets w where lobby_id=r;
  select jsonb_agg(to_jsonb(n) order by user_id,node_path) into nodes from public.chaotic_game_nodes n where user_id in(h,g);
  select remaining_tokens into tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4;
  execute format('select * from public.%I($1,7)',rpc) into e using r;
  if e.catalog_attack_id is distinct from s.id or e.damage_dealt<>0 or e.hp_before<>15 or e.hp_after<>15
   or e.duardin_prevented_damage<>0 or not e.effects_fully_resolved or e.optional_reveal_pending
   or to_jsonb(e)::text like '%fixture-%-private-%'
   or (s.id='108' and e.speed_drew_card is distinct from (s.h_after>s.h_hand))
   or (s.id='109' and (e.tornado_shuffled_count is distinct from s.g_hand or e.tornado_drawn_count is distinct from 2))
   or (s.id='115' and e.sopro_discarded_card is distinct from (s.discards=1))
   or (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=h and card_state='hand')<>s.h_after
   or (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g and card_state='hand')<>s.g_after
   or (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g and spent_reason='discard')<>s.discards
   or (select recycle_cycles from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>s.recycles
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3
   or hp is distinct from (select jsonb_agg(to_jsonb(w) order by actor_id,position) from public.chaotic_preview_3x3_hp_wallets w where lobby_id=r)
   or nodes is distinct from (select jsonb_agg(to_jsonb(n) order by user_id,node_path) from public.chaotic_game_nodes n where user_id in(h,g))
   or tokens is distinct from (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)
   or exists(select 1 from chaotic_internal.duardin_fallen_allies_intents where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
  then raise exception 'O efeito de mão do ataque % mudou dano, fichas, posse ou quantidade de cartas: %',s.id,e;end if;
  set local role authenticated;
  if (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=r)<>2+s.h_hand+s.h_deck
   or exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=g)
  then raise exception 'O atacante recebeu cartas privadas do defensor';end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  if (select count(*) from public.chaotic_preview_3x3_attack_hand where lobby_id=r)<>s.g_hand+s.g_deck
   or exists(select 1 from public.chaotic_preview_3x3_attack_hand where lobby_id=r and actor_id=h)
  then raise exception 'O defensor recebeu cartas privadas do atacante';end if;
  reset role;
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',
   pg_temp.bomb_hand_effect_rpc(case when s.id='108' then '115' else '108' end),r),'antirreplay');
  select jsonb_agg(to_jsonb(a) order by actor_id,card_slot) into hands from public.chaotic_preview_3x3_attack_hand a where lobby_id=r;
  -- Save the result before advancing, then request it with a new turn active.
  if (public.chaotic_pass_turn(r,7)).turn_no<>8 then raise exception 'O efeito de mão bloqueou o próximo turno';end if;
  if not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and training_points_paid and training_card_spent and training_damage_applied and not official_match_modified)
  then raise exception 'O gasto original não foi concluído';end if;
  declare replay public.chaotic_preview_3x3_training_damage_events;
  begin
   execute format('select * from public.%I($1,7)',rpc) into replay using r;
   if e is distinct from replay or hands is distinct from (select jsonb_agg(to_jsonb(a) order by actor_id,card_slot)
    from public.chaotic_preview_3x3_attack_hand a where lobby_id=r)
   then raise exception 'Reenvio alterou o efeito privado do ataque %',s.id;end if;
  end;
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',rpc,r),'Apenas o atacante');
 end loop;
end;
$cases$;

do $guards$
declare r uuid; h uuid; g uuid; s record; id text;
begin
 foreach id in array array['108','109','115'] loop
  for s in select * from (values ('outra-bomba',false),(null,false),('gear-205',true)) v(gear,stale) loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_bomb_hand_effect(r,h,g,id,defender_gear=>s.gear);
   if s.stale then
    update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}','null')
    where user_id=g and node_path='decks/3x3_slot_1';
   end if;
   perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',pg_temp.bomb_hand_effect_rpc(id),r),'somente defensor');
   if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   then raise exception 'O equipamento divergente liquidou o efeito de %',id;end if;
  end loop;
 end loop;
 for s in select * from (values (false,true,'elemento Ar'),(true,false,'mão adversária inicializada')) v(air,prepared,message) loop
  begin
   perform pg_temp.prepare_bomb_hand_effect(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),
    '109',natural_air=>s.air,guest_prepared=>s.prepared);
   raise exception 'TORNADO ignorou o pré-requisito de pagamento';
  exception when raise_exception then
   if position(s.message in sqlerrm)=0 then raise;end if;
  end;
 end loop;
end;
$guards$;

create function pg_temp.reject_hand_effect() returns trigger language plpgsql as $trigger$
begin
 if new.catalog_attack_id in('108','109','115') and current_setting('chaotic.test_reject_hand_receipt',true)='on' then
  raise exception 'Falha sintética no recibo do efeito de mão';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_hand_effect before insert on public.chaotic_preview_3x3_training_damage_events
 for each row execute function pg_temp.reject_hand_effect();

do $rollback$
declare r uuid; h uuid; g uuid; id text; rpc text; hands jsonb;
begin
 foreach id in array array['108','109','115'] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();rpc:=pg_temp.bomb_hand_effect_rpc(id);
  perform pg_temp.prepare_bomb_hand_effect(r,h,g,id);
  select jsonb_agg(to_jsonb(a) order by actor_id,card_slot) into hands from public.chaotic_preview_3x3_attack_hand a where lobby_id=r;
  perform set_config('chaotic.test_reject_hand_receipt','on',true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.%I(%L,7)',rpc,r),'Falha sintética');
  if hands is distinct from (select jsonb_agg(to_jsonb(a) order by actor_id,card_slot) from public.chaotic_preview_3x3_attack_hand a where lobby_id=r)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
    and training_points_paid and training_card_spent and not training_damage_applied)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  then raise exception 'O efeito de mão % sobreviveu à falha do recibo',id;end if;
  perform set_config('chaotic.test_reject_hand_receipt','off',true);
  execute format('select public.%I($1,7)',rpc) using r;
  if not exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7
   and catalog_attack_id=id and damage_dealt=0 and effects_fully_resolved)
  then raise exception 'Repetição após falha perdeu o efeito de %',id;end if;
 end loop;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 25 scenarios for SPEED, TORNADO and SOPRO with zero damage, private hands, equipment, replay and rollback' as result;
rollback;
\endif
\endif
