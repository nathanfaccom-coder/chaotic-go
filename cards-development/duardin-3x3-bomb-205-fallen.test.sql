-- Run only in an isolated 3x3 training database.
\set bomb_acid_seed_only 1
\ir duardin-3x3-bomb-205-acid.test.sql

\if :{?bomb_fallen_red}
do $red$
declare
 r uuid; h uuid; g uuid; attack_id text; cost integer;
begin
 foreach attack_id in array array['113','114'] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  cost:=case when attack_id='113' then 0 else 2 end;
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,attack_id=>attack_id,
   hold_defense=>true,host_last=>false,host_fallen=>1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_fallen_allies_protection(%L,7)',r),
   'somente defensor SEM equipamento');
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,7)',r),
   'somente defensor SEM equipamento');
  if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id=attack_id
    and training_points_paid and training_card_spent and training_attack_cost=cost and points_after=3-cost and not training_damage_applied)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  then raise exception 'O teste não encontrou a Bomba revelada e o pagamento original do ataque %',attack_id;end if;
 end loop;
 raise exception 'RED: 113 e 114 pagos recusaram a Bomba já revelada antes de registrar o dano por aliados caídos';
end;
$red$;
\else
\if :{?bomb_fallen_bomb_concurrency}
select pg_temp.prepare_3x3_paid_attack_with_bombs(:'lobby',:'host',:'guest',guest_hp=>5,
 attack_id=>:'attack_id',hold_defense=>true);
commit;
\else
create function pg_temp.choose_fallen_bomb_reaction(
 r uuid,h uuid,g uuid,damage integer,decision text,reflection_response text default null
) returns void language plpgsql as $choice$
declare offer jsonb;
begin
 perform set_config('request.jwt.claim.sub',g::text,true);
 offer:=public.chaotic_preview_duardin_fallen_allies_protection(r,7);
 if not offer @> jsonb_build_object('status','awaiting_choice','raw_damage',damage,'target_slot',4)
 then raise exception 'A oferta não usou o dano e os aliados caídos do servidor: %',offer;end if;
 perform public.chaotic_preview_duardin_fallen_allies_protection(r,7,decision);
 perform set_config('request.jwt.claim.sub',h::text,true);
 if reflection_response is not null then
  offer:=public.chaotic_preview_duardin_fallen_allies_reflection(r,7);
  if not offer @> jsonb_build_object('status','awaiting_choice','raw_damage',2*damage,'target_slot',4)
  then raise exception 'A oferta de reflexo perdeu o dano original: %',offer;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_preview_duardin_fallen_allies_reflection(%L,7,%L)',r,'duardin_refletir'),'Escolha inválida');
  perform public.chaotic_preview_duardin_fallen_allies_reflection(r,7,reflection_response);
 end if;
end;
$choice$;

do $zero$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid(); hits_before integer;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,host_last=>false,
  attack_id=>'113',hold_defense=>true);
 select damage_events into hits_before from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=r and actor_id=g and position=4;
 perform set_config('request.jwt.claim.sub',g::text,true);
 if public.chaotic_preview_duardin_fallen_allies_protection(r,7)->>'status' is distinct from 'unavailable'
 then raise exception 'PURGATÓRIO sem aliados caídos abriu uma reação';end if;
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_preview_duardin_fallen_allies_protection(%L,7,%L)',r,'duardin_proteger'),'sem dano');
 perform public.chaotic_pass_preview_3x3_defense(r,7);
 perform set_config('request.jwt.claim.sub',h::text,true);
 hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
 if hit.base_damage<>0 or hit.bonus_damage<>0 or hit.defeated_allies_count<>0 or hit.damage_dealt<>0
  or hit.hp_after<>5 or hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,7)
  or (select damage_events from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>hits_before
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or exists(select 1 from chaotic_internal.duardin_fallen_allies_intents where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
 then raise exception 'O dano zero alterou o HP, as fichas ou a Bomba revelada: %',hit;end if;
end;
$zero$;

do $direct$
declare r uuid; h uuid; g uuid; host_hp integer; s record;
 hit public.chaotic_preview_3x3_training_damage_events; blast jsonb;
begin
 for s in select * from (values ('113',0,0),('114',10,2)) v(attack_id,base_damage,cost) loop
  foreach host_hp in array array[25,40] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>host_hp,guest_hp=>s.base_damage+10,
    attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_fallen_bomb_reaction(r,h,g,s.base_damage+10,'pass');
   hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
   if hit.catalog_attack_id<>s.attack_id or hit.base_damage<>s.base_damage or hit.bonus_damage<>10
    or hit.defeated_allies_count<>2 or hit.hp_before<>s.base_damage+10 or hit.hp_after<>0
    or hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,7)
    or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7
     and catalog_attack_id=s.attack_id and defender_id=g)
    or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
     and owner_id=g and revealed_turn=1 and evidence_damage_turn=7 and not reflection_origin)
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   then raise exception 'Dano, aliados caídos ou origem da Bomba direta divergente: %',hit;end if;
   perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'Conclua o efeito');
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform pg_temp.expect_3x3_bomb_error(format(
    'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,7)',r),'Apenas o atacante');
   perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
   perform set_config('request.jwt.claim.sub',h::text,true);
   blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
   if blast->>'draw' is distinct from (host_hp=25)::text
    or blast->>'winner_id' is distinct from (case when host_hp>25 then h::text end)
    or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
    or hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,7)
    or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>3+s.cost
   then raise exception 'A explosão ou o reenvio mudou o resultado ou o custo: %',blast;end if;
  end loop;
 end loop;
end;
$direct$;

do $reflected$
declare r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for s in select * from (values ('113',10,25),('114',20,20)) v(attack_id,damage,surviving_hp) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.surviving_hp+s.damage,host_bomb=>true,
   guest_bomb=>false,attack_id=>s.attack_id,hold_defense=>true);
  perform pg_temp.choose_fallen_bomb_reaction(r,h,g,s.damage,'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
  if hit.hp_after<>s.surviving_hp or hit.defeated_allies_count<>2
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
    and catalog_attack_id=s.attack_id and raw_damage=s.damage and hp_before=2*s.damage and owner_id=h
    and revealed_turn=2 and native_damage_turn=7)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
    and owner_id=h and reflection_origin)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O reflexo do ataque % perdeu o bônus registrado ou a Bomba: %',s.attack_id,hit;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,4,1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'draw' is distinct from 'true' or blast->>'hp_before' is distinct from s.surviving_hp::text
  then raise exception 'O reflexo letal de % perdeu o desfecho: %',s.attack_id,blast;end if;
 end loop;
end;
$reflected$;

do $choices$
declare r uuid; h uuid; g uuid; s record; protect_reflection boolean;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values ('113',5),('114',15)) v(attack_id,damage) loop
  foreach protect_reflection in array array[false,true] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.damage+10,host_bomb=>protect_reflection,
    host_last=>false,host_fallen=>1,host_leader_slot=>case when protect_reflection then 5 end,
    attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_fallen_bomb_reaction(r,h,g,s.damage,
    case when protect_reflection then 'duardin_refletir' else 'duardin_proteger' end,
    case when protect_reflection then 'duardin_proteger' end);
   hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
   if hit.hp_after<>(case when protect_reflection then 10 else s.damage+10 end)
    or hit.defeated_allies_count<>1 or hit.bonus_damage<>5
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>2*s.damage
    or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)
     <>(case when protect_reflection then 0 else 1 end)
    or (protect_reflection and (select remaining_tokens from public.chaotic_preview_3x3_allies
     where lobby_id=r and actor_id=h and position=5)<>1)
    or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   then raise exception 'Proteção original ou do reflexo perdeu os aliados caídos ou acionou uma Bomba: %',hit;end if;
  end loop;
 end loop;
end;
$choices$;

do $two_bombs$
declare r uuid; h uuid; g uuid; last_team boolean; damage integer; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 first_blast jsonb; second_blast jsonb;
begin
 for s in select * from (values ('113',0),('114',10)) v(attack_id,base_damage) loop
  foreach last_team in array array[false,true] loop
   r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
   damage:=s.base_damage+case when last_team then 10 else 5 end;
   perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*damage,guest_hp=>damage,host_bomb=>true,
    host_last=>last_team,guest_last=>last_team,host_fallen=>1,attack_id=>s.attack_id,hold_defense=>true);
   perform pg_temp.choose_fallen_bomb_reaction(r,h,g,damage,'duardin_refletir');
   hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
   if hit.hp_after<>0 or hit.base_damage+hit.bonus_damage<>damage
    or hit.defeated_allies_count<>(case when last_team then 2 else 1 end)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>0
   then raise exception 'O nocaute simultâneo alterou os aliados caídos que compõem o dano: %',hit;end if;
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
   then raise exception 'O nocaute simultâneo mudou a prioridade da Bomba do defensor';end if;
   perform set_config('request.jwt.claim.sub',g::text,true);
   perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,5,1);
   perform set_config('request.jwt.claim.sub',h::text,true);
   first_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
   if first_blast->>'next_blast_no' is distinct from '2'
    or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and blast_no=2
     and owner_id=h and reflection_origin and parent_blast_no=1)
    or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r
     and raw_damage=damage and catalog_attack_id=s.attack_id)
   then raise exception 'A segunda Bomba perdeu o dano original do reflexo: %',first_blast;end if;
   perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
   perform set_config('request.jwt.claim.sub',g::text,true);
   second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
   if second_blast->>'hp_after' is distinct from '15'
    or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   then raise exception 'O nocaute simultâneo encerrou o treino com reservas vivas: %',second_blast;end if;
   perform set_config('request.jwt.claim.sub',h::text,true);
   if (public.chaotic_pass_turn(r,7)).turn_no<>8
    or hit is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(r,7)
   then raise exception 'O treino não retomou o turno ou recontou os aliados caídos no reenvio';end if;
  end loop;
 end loop;
end;
$two_bombs$;

do $guards$
declare r uuid; h uuid; g uuid; s record;
begin
 for s in select * from (values
  ('113',false,'outra-bomba','gear-host-205',false,'somente defensor'),
  ('113',false,'gear-205','gear-host-205',true,'somente defensor'),
  ('114',false,null,'gear-host-205',false,'somente defensor'),
  ('114',true,'gear-205','outra-bomba',false,'Bomba de Fogo do atacante diverge')
 ) v(attack_id,host_bomb,defender_gear,attacker_gear,stale,message) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,guest_hp=>5,host_bomb=>s.host_bomb,
   defender_equipment=>s.defender_gear,attacker_equipment=>s.attacker_gear,attack_id=>s.attack_id,hold_defense=>true);
  if s.stale then
   update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}','null')
   where user_id=g and node_path='decks/3x3_slot_1';
  end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_preview_duardin_fallen_allies_protection(%L,7)',r),s.message);
  perform public.chaotic_pass_preview_3x3_defense(r,7);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,7)',r),s.message);
  if exists(select 1 from chaotic_internal.duardin_fallen_allies_intents where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Equipamento divergente gerou uma escolha, dano ou explosão';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_fallen_bomb() returns trigger language plpgsql as $trigger$
begin
 if current_setting('chaotic.test_reject_fallen_bomb',true)='on' then
  raise exception 'Falha sintética na Bomba dos ataques 113/114';
 end if;
 return new;
end;
$trigger$;
create trigger test_reject_fallen_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_fallen_bomb();

do $rollback$
declare r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values ('113',5),('114',15)) v(attack_id,damage) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>2*s.damage,guest_hp=>s.damage,host_bomb=>true,
   host_last=>false,guest_last=>false,host_fallen=>1,attack_id=>s.attack_id,hold_defense=>true);
  perform pg_temp.choose_fallen_bomb_reaction(r,h,g,s.damage,'duardin_refletir');
  perform set_config('chaotic.test_reject_fallen_bomb','on',true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,7)',r),'Falha sintética');
  if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>2*s.damage
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>s.damage
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
    and training_points_paid and not training_damage_applied)
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_fallen_allies_reflections where lobby_id=r and turn_no=7)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'Falha na Bomba deixou dano, fichas ou nocaute parcialmente aplicados';end if;
  perform set_config('chaotic.test_reject_fallen_bomb','off',true);
  hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,7);
  if hit.hp_after<>0 or hit.defeated_allies_count<>1
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
  then raise exception 'Nova tentativa mudou a contagem ou perdeu a Bomba: %',hit;end if;
 end loop;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 21 cases for 113/114 and a revealed Bomb, including zero damage, frozen fallen allies and rollback' as result;
rollback;
\endif
\endif
