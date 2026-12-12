-- Run only with the isolated 3x3 schema and synthetic training data.
\set duardin_seed_only 1
\ir duardin-113-114-integration.test.sql

create function pg_temp.seed_3x3_bomb_205(
 r uuid,h uuid,g uuid,gear_name text default 'Bomba de Fogo',slot integer default 4,
 attack_id text default '105',hp integer default 5,source_energy integer default 25,
 terminal boolean default true,other_team_terminal boolean default false,host_leader_slot integer default null,
 target_creature text default null,host_fallen integer default 0,host_creature text default null
) returns void language plpgsql as $setup$
begin
 perform pg_temp.seed_duardin_fallen_allies(r,h,g,slot=>slot,target_hp=>hp,
  source_hp=>source_energy,defender_terminal=>terminal,attacker_terminal=>other_team_terminal,
  host_protector_slot=>host_leader_slot,p_catalog_id=>attack_id,target_creature=>target_creature,p_fallen=>host_fallen,
  host_creature=>host_creature);
 delete from public.chaotic_preview_3x3_private_equipment_checks where lobby_id=r;
 if gear_name is not null then
  update public.chaotic_game_nodes set data=jsonb_set(
   data||'{"equipamentos":[null,null,null,null,null,null]}',
   array['equipamentos',(slot-1)::text],'"gear-205"'::jsonb)
  where user_id=g and node_path='decks/3x3_slot_1';
  update public.chaotic_game_nodes set data=data||jsonb_build_array(
   jsonb_build_object('id','gear-205','tipoCarta','Equipamento','nome',gear_name))
  where user_id=g and node_path='album';
 end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
end;
$setup$;

create function pg_temp.expect_3x3_bomb_error(statement text,message text)
returns void language plpgsql as $assert$
begin
 begin execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',message,statement;
end;
$assert$;

\if :{?bomb_205_3x3_seed_only}
\else
\if :{?bomb_205_3x3_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 gear public.chaotic_preview_3x3_private_equipment_checks;
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g);
 gear:=public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
 if gear.catalog_equipment_id is distinct from '205' or gear.equipment_instance_id is distinct from 'gear-205'
 then raise exception 'The original inspection did not recognize the equipped Bomb';end if;
 perform public.chaotic_pass_preview_3x3_defense(r,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_apply_preview_3x3_training_base_105(%L,1)',r),'somente defensor SEM equipamento');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
     where lobby_id=r and actor_id=g and position=4)<>5
  or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r)
 then raise exception 'The refused hit changed HP or recorded a knockout';end if;
 raise exception 'RED: a Bomba 205 está no deck e no álbum, mas a conferência privada só reconhece o equipamento; o Vento Forte pago para antes do nocaute';
end;
$red$;
\else
\if :{?bomb_205_3x3_concurrency}
select pg_temp.seed_3x3_bomb_205(:'lobby',:'host',:'guest');
commit;
\else
do $reserve$
declare
 r uuid;
 h uuid;
 g uuid;
 receipt jsonb;
 slot integer;
begin
 for slot in 4..5 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_3x3_bomb_205(r,h,g,slot=>slot);
  if slot=5 then perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);end if;
  receipt:=public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
  if not receipt @> jsonb_build_object('status','reserved','turn_no',1,'defender_slot',slot,
   'catalog_equipment_id','205','hp_before',5,'hp_bonus',5,'projected_hp',10,'training_only',true)
   or (receipt->>'projected_hp_max')::integer<>(receipt->>'hp_max_before')::integer+5
   or receipt is distinct from public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205')
  then raise exception 'Incorrect reservation or replay: %',receipt;end if;
  if (select count(*) from chaotic_internal.duardin_3x3_bomb_205_reservations where lobby_id=r)<>1
   or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
       where lobby_id=r and actor_id=g and position=slot)<>5
   or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=r and actor_id=h)<>1
   or exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks where lobby_id=r
       and (equipment_effect_applied or equipment_publicly_revealed))
   or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=r)
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
  then raise exception 'Reservation changed the official or training combat ledgers';end if;
  perform public.chaotic_pass_preview_3x3_defense(r,1);
  if receipt is distinct from public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205')
  then raise exception 'The defender lost the reservation on reconnect';end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_reserve_preview_3x3_bomb_205(%L,1,%L)',r,'another-gear'),'outra escolha');
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_reserve_preview_3x3_bomb_205(%L,1,%L)',r,'gear-205'),'Somente o defensor');
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_apply_preview_3x3_training_base_105(%L,1)',r),'somente defensor SEM equipamento');
 end loop;
end;
$reserve$;

do $guards$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 command text;
begin
 for s in select * from (values
  ('substituted-instance','Bomba de Fogo','forged','205 original'),
  ('other-equipment','Anel Precioso','gear-205','205 original'),
  ('unequipped',null,'gear-205','205 original'),
  ('deck-change','Bomba de Fogo','gear-205','deck ou o álbum mudou'),
  ('album-change','Bomba de Fogo','gear-205','original única'),
  ('duplicate-album','Bomba de Fogo','gear-205','original única'),
  ('changed-hp','Bomba de Fogo','gear-205','não está vivo e revelado'),
  ('hidden-portador','Bomba de Fogo','gear-205','não está vivo e revelado'),
  ('attacker','Bomba de Fogo','gear-205','Somente o defensor'),
  ('outsider','Bomba de Fogo','gear-205','restrita aos participantes'),
  ('closed-window','Bomba de Fogo','gear-205','Somente o defensor'),
  ('wrong-turn','Bomba de Fogo','gear-205','turno ativo')
 ) v(scenario,gear_name,expected_instance,error_fragment)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_3x3_bomb_205(r,h,g,s.gear_name);
  if s.scenario in('deck-change','album-change','duplicate-album','changed-hp') then
   perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
  end if;
  case s.scenario
   when 'deck-change' then
    update public.chaotic_game_nodes set data=data-'equipamentos' where user_id=g and node_path='decks/3x3_slot_1';
   when 'album-change' then
    update public.chaotic_game_nodes set data=data-3 where user_id=g and node_path='album';
   when 'duplicate-album' then
    update public.chaotic_game_nodes set data=data||
     '[{"id":"gear-205","tipoCarta":"Equipamento","nome":"Bomba de Fogo"}]'::jsonb
    where user_id=g and node_path='album';
   when 'changed-hp' then
    update public.chaotic_preview_3x3_hp_wallets set hp_remaining=4,damage_events=damage_events+1
    where lobby_id=r and actor_id=g and position=4;
   when 'hidden-portador' then
    update public.chaotic_preview_3x3_face_states set face_up=false,revealed_turn=null,reveal_reason='face_down'
    where lobby_id=r and actor_id=g and position=4;
   when 'attacker' then perform set_config('request.jwt.claim.sub',h::text,true);
   when 'outsider' then perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
   when 'closed-window' then
    perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
    perform public.chaotic_pass_preview_3x3_defense(r,1);
   else null;
  end case;
  command:=format('select public.chaotic_reserve_preview_3x3_bomb_205(%L,%s,%L)',r,
   case when s.scenario='wrong-turn' then 2 else 1 end,s.expected_instance);
  perform pg_temp.expect_3x3_bomb_error(command,s.error_fragment);
  if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reservations where lobby_id=r)
  then raise exception 'Rejected request left a reservation: %',s.scenario;end if;
 end loop;
 if has_function_privilege('anon','public.chaotic_reserve_preview_3x3_bomb_205(uuid,integer,text)','EXECUTE')
  or has_table_privilege('authenticated','chaotic_internal.duardin_3x3_bomb_205_reservations','SELECT')
  or has_table_privilege('authenticated','chaotic_internal.duardin_3x3_bomb_205_reservations','INSERT')
 then raise exception 'The original equipment and its reservations must stay private';end if;
end;
$guards$;

create function pg_temp.reject_bomb_205_reservation() returns trigger language plpgsql as $trigger$
begin
 raise exception 'Falha sintética antes de gravar a reserva';
end;
$trigger$;
create trigger test_reject_bomb_205_reservation
 before insert on chaotic_internal.duardin_3x3_bomb_205_reservations
 for each row execute function pg_temp.reject_bomb_205_reservation();

do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_reserve_preview_3x3_bomb_205(%L,1,%L)',r,'gear-205'),'Falha sintética');
 if exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks where lobby_id=r)
  or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reservations where lobby_id=r)
 then raise exception 'Failed reservation left incomplete private equipment evidence';end if;
end;
$rollback$;

select 'PASS: 15 Bomb 205 3x3 reservation cases with authentic ownership, replay, defense guards and rollback' as result;
\endif
\endif
\if :{?bomb_205_3x3_concurrency}
\else
rollback;
\endif
\endif
