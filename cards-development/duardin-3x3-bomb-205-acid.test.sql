-- Run only in a disposable PostgreSQL training database.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

create function pg_temp.prepare_3x3_paid_attack_with_bombs(
 r uuid,h uuid,g uuid,host_hp integer default 25,guest_hp integer default 10,
 host_bomb boolean default false,guest_bomb boolean default true,
 host_last boolean default true,guest_last boolean default true,host_leader_slot integer default null,
 reaction text default null,reflection_response text default null,
 defender_equipment text default 'gear-205',attacker_equipment text default 'gear-host-205',
 attack_id text default '101',hold_defense boolean default false,target_creature text default null,host_fallen integer default 0,
 host_creature text default null,finish_attack boolean default true
) returns void language plpgsql as $setup$
declare
 turn integer;
 offer jsonb;
 host_initial integer:=host_hp+case when host_bomb then 20 else 0 end;
 guest_initial integer:=guest_hp+case when guest_bomb then 25 else 30 end;
begin
 if guest_bomb then
  perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>guest_initial,hp_att=>host_initial,
   terminal=>guest_last,attacker_terminal=>host_last,host_leader_slot=>host_leader_slot,target_creature=>target_creature,
   choice=>case when target_creature='Rex' then null else 'pass' end,host_fallen=>host_fallen,host_creature=>host_creature);
 else
  perform pg_temp.seed_3x3_bomb_205(r,h,g,gear_name=>null,attack_id=>'106',hp=>guest_initial,
   source_energy=>host_initial,terminal=>guest_last,other_team_terminal=>host_last,host_leader_slot=>host_leader_slot,
   target_creature=>target_creature,host_fallen=>host_fallen,host_creature=>host_creature);
  perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
  perform public.chaotic_pass_preview_3x3_defense(r,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
 end if;
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 perform public.chaotic_pass_turn(r,1);
 if host_bomb then
  perform pg_temp.prepare_3x3_second_bomb_attack(r,h,g,host_initial,'106',true);
  perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,2);
 end if;
 -- Three natural regenerations after turn 1 make the next 3-point payment possible.
 for turn in 2..6 loop
  perform set_config('request.jwt.claim.sub',(case when turn%2=0 then g else h end)::text,true);
  if turn%2=0 or host_bomb then
   offer:=public.chaotic_preview_duardin_106_poison(r,turn);
   perform public.chaotic_pass_turn_with_duardin_106(r,turn,
    case when (offer->>'tokens')::integer>0 then '{"4":"pass"}'::jsonb else '{}'::jsonb end);
  else
   perform public.chaotic_pass_turn(r,turn);
  end if;
 end loop;
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>host_hp
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>guest_hp
 then raise exception 'Os HPs do contato não vieram dos ataques e tiques originais';end if;
 if guest_bomb and defender_equipment is distinct from 'gear-205' then
  update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}',coalesce(to_jsonb(defender_equipment),'null'))
  where user_id=g and node_path='decks/3x3_slot_1';
  if defender_equipment is not null then
   update public.chaotic_game_nodes set data=data||jsonb_build_array(
    jsonb_build_object('id',defender_equipment,'tipoCarta','Equipamento','nome','Bomba de Fogo'))
   where user_id=g and node_path='album';
  end if;
 end if;
 if host_bomb and attacker_equipment is distinct from 'gear-host-205' then
  update public.chaotic_game_nodes set data=jsonb_set(data,'{equipamentos,3}',coalesce(to_jsonb(attacker_equipment),'null'))
  where user_id=h and node_path='decks/3x3_slot_1';
 end if;
 if finish_attack then
  perform pg_temp.prepare_3x3_second_bomb_attack(r,g,h,guest_hp,attack_id,false,reaction,reflection_response,t=>7,hold_defense=>hold_defense);
 end if;
end;
$setup$;

\if :{?bomb_acid_seed_only}
\else
\if :{?bomb_acid_red}
do $red$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_acid_101(%L,7)',r),'somente defensor SEM equipamento');
 if not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals where lobby_id=r and owner_id=g and turn_no=1)
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7 and catalog_attack_id='101'
   and training_points_paid and training_card_spent and training_attack_cost=3 and points_after=0 and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
 then raise exception 'O fixture não encontrou o Ácido Gástrico pago e a Bomba já revelada';end if;
 raise exception 'RED: a guarda do Ácido Gástrico pago recusou a mesma Bomba que já estava revelada';
end;
$red$;
\else
\if :{?bomb_acid_concurrency}
select pg_temp.prepare_3x3_paid_attack_with_bombs(:'lobby',:'host',:'guest');
commit;
\else
do $direct$
declare
 r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for s in select * from (values(25,10,null,0),(40,15,4,5)) v(host_hp,guest_hp,leader,bonus) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_leader_slot=>s.leader);
  hit:=public.chaotic_apply_preview_3x3_training_acid_101(r,7);
  if hit.base_damage<>10 or hit.elemental_bonus_damage<>s.bonus or hit.hp_after<>0 or hit.hp_before<>s.guest_hp
   or hit.duardin_prevented_damage<>0 or hit is distinct from public.chaotic_apply_preview_3x3_training_acid_101(r,7)
   or not exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r
    and turn_no=7 and catalog_attack_id='101' and defender_id=g and hp_before=s.guest_hp)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r
    and turn_no=7 and owner_id=g and revealed_turn=1 and evidence_damage_turn=7 and not reflection_origin)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or (select hp_max from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>s.guest_hp+30
  then raise exception 'Dano original, bônus da Bomba ou recibo do nocaute direto divergente: %',hit;end if;
  perform pg_temp.expect_3x3_bomb_error(format('select public.chaotic_pass_turn(%L,7)',r),'Conclua o efeito');
  perform set_config('request.jwt.claim.sub',g::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_acid_101(%L,7)',r),'Apenas o atacante');
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'hp_after' is distinct from (s.host_hp-25)::text
   or blast->>'draw' is distinct from (s.host_hp=25)::text
   or blast->>'winner_id' is distinct from (case when s.host_hp>25 then h::text end)
   or blast is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass')
   or hit is distinct from public.chaotic_apply_preview_3x3_training_acid_101(r,7)
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>6
  then raise exception 'Explosão direta ou reenvio do 101 divergente: %',blast;end if;
 end loop;
end;
$direct$;

do $reflected$
declare
 r uuid; h uuid; g uuid; s record;
 hit public.chaotic_preview_3x3_training_damage_events;
 blast jsonb;
begin
 for s in select * from (values(20,40,null,10,null),(25,25,4,15,'pass')) v(host_hp,guest_hp,leader,raw_damage,response)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_bomb=>true,
   guest_bomb=>false,host_leader_slot=>s.leader,reaction=>'duardin_refletir',reflection_response=>s.response);
  hit:=public.chaotic_apply_preview_3x3_training_acid_101(r,7);
  if hit.hp_after<>s.guest_hp-s.raw_damage or hit.elemental_bonus_damage<>s.raw_damage-10
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reflected_origins where lobby_id=r and turn_no=7
    and catalog_attack_id='101' and raw_damage=s.raw_damage and owner_id=h and revealed_turn=2 and native_damage_turn=7)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and turn_no=7
    and owner_id=h and reflection_origin and borrowed_custody_id is null)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>0
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>0
  then raise exception 'Reflexo ou Bomba do atacante perdeu o recibo do Ácido Gástrico: %',hit;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,4,1);
  perform set_config('request.jwt.claim.sub',g::text,true);
  blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,1,'pass');
  if blast->>'hp_before' is distinct from (s.guest_hp-s.raw_damage)::text
   or blast->>'draw' is distinct from (s.guest_hp-s.raw_damage<=25)::text
   or blast->>'winner_id' is distinct from (case when s.guest_hp-s.raw_damage>25 then g::text end)
  then raise exception 'Resultado incorreto da Bomba refletida: %',blast;end if;
 end loop;
end;
$reflected$;

do $choices$
declare r uuid; h uuid; g uuid; s record; hit public.chaotic_preview_3x3_training_damage_events;
begin
 for s in select * from (values
  ('duardin_proteger',null,20,10,false,null,10,20,1),
  ('duardin_refletir','duardin_proteger',20,25,true,5,15,20,0),
  ('duardin_refletir',null,25,25,true,null,15,5,0),
  (null,null,25,20,false,4,5,25,2)
 ) v(choice,response,host_hp,guest_hp,host_bomb,leader,guest_after,host_after,tokens) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>s.host_hp,guest_hp=>s.guest_hp,host_bomb=>s.host_bomb,
   host_last=>(s.leader is distinct from 5),host_leader_slot=>s.leader,reaction=>s.choice,reflection_response=>s.response);
  hit:=public.chaotic_apply_preview_3x3_training_acid_101(r,7);
  if hit.hp_after<>s.guest_after or hit is distinct from public.chaotic_apply_preview_3x3_training_acid_101(r,7)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>s.host_after
   or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>s.tokens
   or (s.response is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
    where lobby_id=r and actor_id=h and position=5)<>1)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
  then raise exception 'Proteção, reflexo não letal ou ataque com Bomba divergente: % %',s,hit;end if;
 end loop;
end;
$choices$;

do $two_bombs$
declare r uuid; h uuid; g uuid; last_team boolean;
 hit public.chaotic_preview_3x3_training_damage_events;
 first_blast jsonb; second_blast jsonb;
begin
 foreach last_team in array array[false,true] loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>last_team,
   guest_last=>last_team,reaction=>'duardin_refletir');
  hit:=public.chaotic_apply_preview_3x3_training_acid_101(r,7);
  if hit.hp_after<>0 or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
   where lobby_id=r and actor_id=h and position=4)<>0
  then raise exception 'O Ácido Gástrico e o reflexo não derrubaram ambos: %',hit;end if;
  if last_team then
   if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
    or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
     and winner_id is null and defeated_id is null and duardin_reflection)
   then raise exception 'O empate sem alvos abriu uma Bomba';end if;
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
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r
    and blast_no=2 and owner_id=h and reflection_origin and parent_blast_no=1)
  then raise exception 'A segunda Bomba perdeu a reflexão do 101: %',first_blast;end if;
  perform public.chaotic_target_preview_3x3_bomb_205(r,7,g,5,2);
  perform set_config('request.jwt.claim.sub',g::text,true);
  second_blast:=public.chaotic_respond_preview_3x3_bomb_205(r,7,2,'pass');
  if second_blast->>'hp_after' is distinct from '15'
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'O nocaute duplo encerrou um treino com reservas vivas: %',second_blast;end if;
  perform set_config('request.jwt.claim.sub',h::text,true);
  if (public.chaotic_pass_turn(r,7)).turn_no<>8
   or hit is distinct from public.chaotic_apply_preview_3x3_training_acid_101(r,7)
  then raise exception 'O treino não retomou o turno ou perdeu o recibo original';end if;
 end loop;
end;
$two_bombs$;

do $guards$
declare r uuid; h uuid; g uuid; s record;
begin
 for s in select * from (values
  (false,'outra-bomba','gear-host-205',false,false,'somente defensor'),
  (false,null,'gear-host-205',false,false,'somente defensor'),
  (false,'gear-205','gear-host-205',true,false,'Bomba de Fogo do defensor diverge'),
  (false,'gear-205','gear-host-205',false,true,'original única no álbum'),
  (true,'gear-205','outra-bomba',false,false,'atacante sem equipamento'),
  (true,'gear-205',null,false,false,'atacante sem equipamento')
 ) v(host_bomb,defender_gear,attacker_gear,stale,duplicate,e) loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_bomb=>s.host_bomb,defender_equipment=>s.defender_gear,
   attacker_equipment=>s.attacker_gear,hold_defense=>true);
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
  perform pg_temp.expect_3x3_invalid_equipment(r,7,h,format('select public.chaotic_apply_preview_3x3_training_acid_101(%L,7)',r),s.e);
  if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
   or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>10
  then raise exception 'Equipamento divergente produziu um recibo ou efeito';end if;
 end loop;
end;
$guards$;

create function pg_temp.reject_acid_bomb() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética na Bomba do Ácido Gástrico';
end;
$trigger$;
create trigger test_reject_acid_bomb before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_acid_bomb();

do $rollback$
declare r uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_paid_attack_with_bombs(r,h,g,host_hp=>20,host_bomb=>true,host_last=>false,
  guest_last=>false,reaction=>'duardin_refletir');
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_acid_101(%L,7)',r),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=h and position=4)<>20
  or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>10
  or (select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=r and actor_id=g and position=4)<>2
  or not exists(select 1 from public.chaotic_preview_3x3_attack_spends where lobby_id=r and turn_no=7
   and training_points_paid and not training_damage_applied)
  or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=7)
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r and turn_no=7)
  or exists(select 1 from chaotic_internal.duardin_101_reflections where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A falha deixou dano, fichas ou nocaute parcialmente aplicados';end if;
end;
$rollback$;

set constraints all immediate;
select 'PASS: 17 cases for Acid 101 and a revealed Bomb, including elemental damage, reflection and rollback' as result;
rollback;
\endif
\endif
\endif
