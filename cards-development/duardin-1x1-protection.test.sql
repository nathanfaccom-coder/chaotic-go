-- Run with psql -v ON_ERROR_STOP=1 against an isolated training database.
-- Run duardin-1x1-combined.test.sql for the integrated hand and Burst schema.
-- The only synthetic writes in this file are rolled back.
begin;

-- These fixtures also run against earlier combat pilots.
create function pg_temp.begin_duardin_1x1(r uuid,t integer)
returns jsonb language plpgsql as $fixture$
begin
 if to_regprocedure('public.chaotic_begin_preview_duardin_1x1(uuid,integer)') is not null then
  return public.chaotic_begin_preview_duardin_1x1(r,t);
 end if;
 return public.chaotic_apply_preview_hp_projection(r,t);
end;
$fixture$;

create function pg_temp.seed_duardin_1x1(p_id uuid,p_host uuid,p_guest uuid,
 p_defender_name text default 'Duardin',p_tribe text default 'Azul',
 p_stats jsonb default '{"c":85,"p":50,"s":65,"v":40,"e":60}',
 p_album_id text default 'guest-unit',p_host_duardin boolean default false)
returns void language plpgsql as $seed$
declare
 first_attack_turn integer:=1;
begin
 insert into auth.users(id) values(p_host),(p_guest) on conflict do nothing;
 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
 values(p_id,upper(right(p_id::text,12)),p_host,p_guest,'1x1','ready');
 insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player)
 values(p_id,p_host,p_guest,p_guest);
 insert into public.chaotic_combat_declarations(lobby_id,turn_no,actor_id,kind,deck_slot,card_slot,card_id)
 values(p_id,1,p_guest,'creature',1,6,'guest-unit');
 insert into public.chaotic_preview_board(lobby_id,actor_id,card_id,position)
 values(p_id,p_guest,'guest-unit',6);
 insert into public.chaotic_game_nodes(user_id,node_path,data) values
 (p_guest,'album',jsonb_build_array(jsonb_build_object('id',p_album_id,'tipoCarta','Criatura',
  'nome',p_defender_name,'tribo',p_tribe,'tipoClasse','Líder','stats',p_stats))),
 (p_guest,'decks/1x1_1','{"criaturas":[null,null,null,null,null,"guest-unit"]}');
 perform set_config('request.jwt.claim.sub',p_guest::text,true);
 perform public.chaotic_capture_preview_loadout(p_id,1);
 if p_host_duardin then
  perform public.chaotic_pass_turn(p_id,1);
  first_attack_turn:=2;
  insert into public.chaotic_combat_declarations(lobby_id,turn_no,actor_id,kind,deck_slot,card_slot,card_id)
  values(p_id,2,p_host,'creature',1,6,'host-unit');
  insert into public.chaotic_preview_board(lobby_id,actor_id,card_id,position)
  values(p_id,p_host,'host-unit',6);
  insert into public.chaotic_game_nodes(user_id,node_path,data) values
  (p_host,'album','[{"id":"host-unit","nome":"Duardin","tipoCarta":"Criatura","tribo":"Azul","tipo":"Líder",
    "stats":{"c":85,"p":50,"s":65,"v":40,"e":60}}]'),
  (p_host,'decks/1x1_1','{"criaturas":[null,null,null,null,null,"host-unit"]}');
  perform set_config('request.jwt.claim.sub',p_host::text,true);
  perform public.chaotic_capture_preview_loadout(p_id,2);
 else
  update public.chaotic_match_turns set current_player=p_host where lobby_id=p_id;
  insert into public.chaotic_preview_loadouts(lobby_id,actor_id,card_instance_id,creature_name,tribe,position,deck_slot,stats)
  values(p_id,p_host,'host-unit','Kiru','Azul',6,1,'{"c":50,"p":50,"s":50,"v":50,"e":60}');
 end if;
 insert into public.chaotic_preview_room_locations(lobby_id,selected_by,selected_turn,source_deck_slot,
  source_card_slot,location_instance_id,catalog_location_id,location_name,attribute_code)
 values(p_id,p_host,1,1,1,'test-location',501,'Cidade de Kiru','s');
 perform set_config('request.jwt.claim.sub',p_host::text,true);
 perform public.chaotic_prepare_preview_hp(p_id,first_attack_turn);
 insert into public.chaotic_preview_attack_wallets(lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn)
 values(p_id,p_host,1,first_attack_turn,first_attack_turn);
end;
$seed$;

create function pg_temp.seed_duardin_1x1_hit(p_id uuid,p_turn integer,p_damage integer,
 p_burst_ready boolean default true)
returns void language plpgsql as $hit$
declare
 m public.chaotic_match_turns;
 a public.chaotic_preview_loadouts;
 l public.chaotic_preview_loadouts;
 hit_id text:='test-attack-'||p_turn;
begin
 select * into strict m from public.chaotic_match_turns where lobby_id=p_id;
 select * into strict a from public.chaotic_preview_loadouts where lobby_id=p_id and actor_id=m.host_id;
 select * into strict l from public.chaotic_preview_loadouts where lobby_id=p_id and actor_id=m.guest_id;
 insert into public.chaotic_preview_clashes(lobby_id,turn_no,attacker_id,defender_id,
  attacker_card,defender_card,attack_card,attacker_position,defender_position)
 values(p_id,p_turn,m.host_id,m.guest_id,'host-unit','guest-unit',hit_id,6,6);
 insert into public.chaotic_preview_attack_instances(lobby_id,turn_no,actor_id,deck_slot,card_slot,
  attack_instance_id,catalog_attack_id,attack_name,base_damage,attack_cost)
 values(p_id,p_turn,m.host_id,1,p_turn,hit_id,'105','Vento Forte',5,1);
 insert into public.chaotic_preview_attack_hand(lobby_id,actor_id,card_slot,attack_instance_id,
  card_state,spent_turn,spent_reason) values(p_id,m.host_id,p_turn,hit_id,'spent',p_turn,'attack');
 insert into public.chaotic_preview_individual_damage(lobby_id,turn_no,attacker_id,defender_id,
  attack_instance_id,catalog_attack_id,attack_name,attacker_instance_id,defender_instance_id,
  attacker_name,defender_name,defender_energy_initial,base_damage,elemental_bonus,attribute_bonus,
  preview_subtotal,preview_energy_remaining,calculation_status,notes,cost_status,location_id)
 values(p_id,p_turn,m.host_id,m.guest_id,hit_id,'105','Vento Forte','host-unit','guest-unit',
  a.creature_name,l.creature_name,70,5,0,0,p_damage,greatest(0,70-p_damage),'partial_estimate','fixture','test_spent',501);
 insert into public.chaotic_preview_burst_windows(lobby_id,turn_no,attacker_id,defender_id,
  attack_instance_id,status,defender_response,defender_responded_at)
 values(p_id,p_turn,m.host_id,m.guest_id,hit_id,
  case when p_burst_ready then 'defender_passed' else 'awaiting_defender' end,
  case when p_burst_ready then 'pass' end,
  case when p_burst_ready then now() end);
 if p_burst_ready then
  insert into public.chaotic_preview_burst_order_plans(lobby_id,turn_no,attacker_id,defender_id,
   attack_instance_id,defender_response,inspection_steps)
  values(p_id,p_turn,m.host_id,m.guest_id,hit_id,'pass','[{"stage":"inspect_attack"}]');
 end if;
end;
$hit$;

\if :{?duardin_1x1_concurrency}
\if :{?duardin_1x1_reflection_concurrency}
select pg_temp.seed_duardin_1x1(:'lobby',:'host',:'guest',p_host_duardin=>true);
select pg_temp.seed_duardin_1x1_hit(:'lobby',2,75);
select pg_temp.begin_duardin_1x1(:'lobby',2);
select set_config('request.jwt.claim.sub',:'guest',true);
select public.chaotic_respond_preview_duardin_1x1(:'lobby',2,'duardin_refletir');
\else
select pg_temp.seed_duardin_1x1(:'lobby',:'host',:'guest');
select pg_temp.seed_duardin_1x1_hit(:'lobby',1,75);
select pg_temp.begin_duardin_1x1(:'lobby',1);
\endif
commit;
\else

create function pg_temp.expect_duardin_1x1_error(p_sql text,p_message text)
returns void language plpgsql as $check$
begin
 begin
  execute p_sql;
 exception when raise_exception then
  if position(p_message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',p_message,p_sql;
end;
$check$;

create function pg_temp.reject_duardin_1x1_hp_event()
returns trigger language plpgsql as $fail$
begin
 if current_setting('duardin_test.reject_ledger',true)='on' then
  raise exception 'Falha sintética ao gravar o evento de HP';
 end if;
 return new;
end;
$fail$;
create trigger test_reject_duardin_1x1_hp_event
 before insert on public.chaotic_preview_hp_events
 for each row execute function pg_temp.reject_duardin_1x1_hp_event();

do $test$
declare
 lobby constant uuid:='d1700000-0000-4000-8000-000000000001';
 host constant uuid:='d1700000-0000-4000-8000-000000000011';
 guest constant uuid:='d1700000-0000-4000-8000-000000000012';
 outsider constant uuid:='d1700000-0000-4000-8000-000000000013';
 apply_sql constant text:=format('select pg_temp.begin_duardin_1x1(%L,1)',lobby);
 react_sql constant text:=format(
  'select public.chaotic_respond_preview_duardin_1x1(%L,1,%L)',lobby,'duardin_proteger');
 offered jsonb;
 receipt jsonb;
begin
 perform pg_temp.seed_duardin_1x1(lobby,host,guest);
 perform pg_temp.seed_duardin_1x1_hit(lobby,1,75);
 offered:=pg_temp.begin_duardin_1x1(lobby,1);
 if offered->>'status' is distinct from 'awaiting_choice'
  or offered->>'raw_damage' is distinct from '75'
  or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=lobby)
 then raise exception 'Expected optional Duardin protection before damage, got %',offered;end if;
 if pg_temp.begin_duardin_1x1(lobby,1) is distinct from offered
  or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
      where lobby_id=lobby and actor_id=guest) is distinct from 2
 then raise exception 'Opening/reopening the reaction spent tokens';end if;
 perform pg_temp.expect_duardin_1x1_error(react_sql,'sem prioridade');
 perform pg_temp.expect_duardin_1x1_error(
  format('select public.chaotic_pass_turn(%L,1)',lobby),'Aguarde a escolha');
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform pg_temp.expect_duardin_1x1_error(apply_sql,'não autorizado');
 perform pg_temp.expect_duardin_1x1_error(react_sql,'não autorizado');

 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform pg_temp.expect_duardin_1x1_error(apply_sql,'sem prioridade');
 perform pg_temp.expect_duardin_1x1_error(
  format('select public.chaotic_respond_preview_duardin_1x1_reflection(%L,1,%L)',lobby,'duardin_refletir'),
  'inválida');
 perform set_config('duardin_test.reject_ledger','on',true);
 perform pg_temp.expect_duardin_1x1_error(react_sql,'Falha sintética');
 perform set_config('duardin_test.reject_ledger','off',true);
 if (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
      where lobby_id=lobby and actor_id=guest) is distinct from 2
  or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=lobby)
  or exists(select 1 from public.chaotic_preview_duardin_1x1_reactions r where r.lobby_id=lobby and r.receipt is not null)
 then raise exception 'Failed HP write did not roll back the choice and token';end if;
 receipt:=public.chaotic_respond_preview_duardin_1x1(lobby,1,'duardin_proteger');
 if receipt->>'hp_after' is distinct from '70' or receipt->>'duardin_prevented_damage' is distinct from '75'
  or receipt->>'official_hp_changed' is distinct from 'false'
  or receipt->>'final_damage_verified' is distinct from 'false'
  or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
      where lobby_id=lobby and actor_id=guest) is distinct from 1
  or (select count(*) from public.chaotic_preview_hp_events
      where lobby_id=lobby and turn_no=1 and hp_before=70 and hp_after=70)<>1
 then raise exception 'Protection failed to settle once: %',receipt;end if;
 if public.chaotic_respond_preview_duardin_1x1(lobby,1,'duardin_proteger') is distinct from receipt
  or (public.chaotic_prepare_preview_mugic_token_wallet(lobby,1)).remaining_tokens is distinct from 1
 then raise exception 'Replay changed the shared wallet or result';end if;
 perform pg_temp.expect_duardin_1x1_error(
  format('select public.chaotic_respond_preview_duardin_1x1(%L,1,%L)',lobby,'pass'),
  'já liquidada');

 perform set_config('request.jwt.claim.sub',host::text,true);
 perform public.chaotic_pass_turn(lobby,1);
 if pg_temp.begin_duardin_1x1(lobby,1) is distinct from receipt then
  raise exception 'Attacker lost receipt after turn advanced';
 end if;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 if public.chaotic_respond_preview_duardin_1x1(lobby,1,'duardin_proteger') is distinct from receipt then
  raise exception 'Defender lost receipt after turn advanced';
 end if;
 perform public.chaotic_pass_turn(lobby,2);
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform pg_temp.seed_duardin_1x1_hit(lobby,3,15);
 if pg_temp.begin_duardin_1x1(lobby,3)->>'status' is distinct from 'awaiting_choice'
 then raise exception 'Expected new reaction on the next attack';end if;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 receipt:=public.chaotic_respond_preview_duardin_1x1(lobby,3,'pass');
 if receipt->>'hp_after' is distinct from '55' or receipt->>'duardin_prevented_damage' is distinct from '0'
  or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets
      where lobby_id=lobby and actor_id=guest) is distinct from 1
 then raise exception 'Pass spent tokens or prevented damage: %',receipt;end if;
end;
$test$;

do $test$
declare
 lobby constant uuid:='d1700000-0000-4000-8000-000000000002';
 host constant uuid:='d1700000-0000-4000-8000-000000000021';
 guest constant uuid:='d1700000-0000-4000-8000-000000000022';
 receipt jsonb;
begin
 perform pg_temp.seed_duardin_1x1(lobby,host,guest);
 perform pg_temp.seed_duardin_1x1_hit(lobby,1,5,false);
 perform pg_temp.expect_duardin_1x1_error(
  format('select pg_temp.begin_duardin_1x1(%L,1)',lobby),
  'inspeção Burst incompleta');
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=lobby)
 then raise exception 'Opened priority before the original Burst guard';end if;

 update public.chaotic_preview_burst_windows
  set status='defender_passed',defender_response='pass',defender_responded_at=now()
  where lobby_id=lobby;
 insert into public.chaotic_preview_burst_order_plans(lobby_id,turn_no,attacker_id,defender_id,
  attack_instance_id,defender_response,inspection_steps)
 values(lobby,1,host,guest,'test-attack-1','pass','[{"stage":"inspect_attack"}]');
 if pg_temp.begin_duardin_1x1(lobby,1)->>'status' is distinct from 'awaiting_choice'
 then raise exception 'Priority did not open after verified Burst';end if;

 -- Another supported effect consumes the remaining shared tokens before the choice.
 update public.chaotic_preview_mugic_token_wallets set remaining_tokens=0
  where lobby_id=lobby and actor_id=guest;
 if pg_temp.begin_duardin_1x1(lobby,1)->>'status' is distinct from 'awaiting_choice'
 then raise exception 'Retransmission implicitly declined an open reaction';end if;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform pg_temp.expect_duardin_1x1_error(
  format('select public.chaotic_respond_preview_duardin_1x1(%L,1,%L)',lobby,'duardin_proteger'),
  'sem fichas');
 receipt:=public.chaotic_respond_preview_duardin_1x1(lobby,1,'pass');
 if receipt->>'hp_after' is distinct from '65' then raise exception 'Pass after spend: %',receipt;end if;
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform public.chaotic_pass_turn(lobby,1);
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform public.chaotic_pass_turn(lobby,2);
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform pg_temp.seed_duardin_1x1_hit(lobby,3,5);
 receipt:=pg_temp.begin_duardin_1x1(lobby,3);
 if receipt->>'hp_after' is distinct from '60'
  or pg_temp.begin_duardin_1x1(lobby,3) is distinct from receipt
 then raise exception 'Zero-token Duardin should take ordinary damage once: %',receipt;end if;
end;
$test$;

do $test$
declare
 lobby constant uuid:='d1700000-0000-4000-8000-000000000003';
 host constant uuid:='d1700000-0000-4000-8000-000000000031';
 guest constant uuid:='d1700000-0000-4000-8000-000000000032';
 receipt jsonb;
begin
 perform pg_temp.expect_duardin_1x1_error(
  format('select pg_temp.seed_duardin_1x1(%L,%L,%L,%L,%L)',lobby,host,guest,'Duardin','Vermelho'),
  'líder Azul');
 perform pg_temp.expect_duardin_1x1_error(
  format('select pg_temp.seed_duardin_1x1(%L,%L,%L,%L,%L,%L)',lobby,host,guest,
    'Duardin','Azul','{"c":95,"p":50,"s":65,"v":40,"e":60}'),
  'DNA do Duardin');
 perform pg_temp.expect_duardin_1x1_error(
  format('select pg_temp.seed_duardin_1x1(%L,%L,%L,%L,%L,%L,%L)',lobby,host,guest,
    'Duardin','Azul','{"c":85,"p":50,"s":65,"v":40,"e":60}','different-instance'),
  'seu álbum');

 perform pg_temp.seed_duardin_1x1(lobby,host,guest,'Johnes');
 perform pg_temp.seed_duardin_1x1_hit(lobby,1,15);
 receipt:=pg_temp.begin_duardin_1x1(lobby,1);
 if receipt->>'hp_after' is distinct from '55'
  or exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=lobby)
  or exists(select 1 from public.chaotic_preview_mugic_token_wallets where lobby_id=lobby)
 then raise exception 'Legacy HP behavior changed: %',receipt;end if;
 perform pg_temp.expect_duardin_1x1_error(
  format('select pg_temp.begin_duardin_1x1(%L,1)',lobby),'já acumulado');
 if has_function_privilege('anon','public.chaotic_respond_preview_duardin_1x1(uuid,integer,text)','execute')
  or has_function_privilege('authenticated','chaotic_internal.settle_duardin_1x1(uuid,integer,text,boolean)','execute')
  or has_table_privilege('authenticated','public.chaotic_preview_duardin_1x1_reactions','insert,update')
 then raise exception 'Ineffective reaction write restrictions';end if;
end;
$test$;

create trigger test_reject_duardin_1x1_outcome
 before insert on chaotic_internal.duardin_1x1_outcomes
 for each row execute function pg_temp.reject_duardin_1x1_hp_event();

do $reflection$
declare
 scenario record;
 lobby uuid;
 host uuid;
 guest uuid;
 turn integer;
 stored jsonb;
 offered jsonb;
 reply jsonb;
 expected_winner uuid;
begin
 for scenario in select * from (values
  (20,false,null,50,30,null),
  (45,false,null,25,0,'defender_won'),
  (75,false,null,0,0,'draw'),
  (75,true,'duardin_proteger',0,70,'attacker_won'),
  (75,true,'pass',0,0,'draw')
 ) as cases(damage,both_duardin,counter_choice,defender_hp,attacker_hp,outcome)
 loop
  lobby:=gen_random_uuid(); host:=gen_random_uuid(); guest:=gen_random_uuid();
  turn:=case when scenario.both_duardin then 2 else 1 end;
  perform pg_temp.seed_duardin_1x1(lobby,host,guest,p_host_duardin=>scenario.both_duardin);
  perform pg_temp.seed_duardin_1x1_hit(lobby,turn,scenario.damage);
  offered:=pg_temp.begin_duardin_1x1(lobby,turn);
  if offered->>'reflect_available' is distinct from 'true' then
   raise exception 'Expected reflection for Duardin, got %',offered;
  end if;
  perform set_config('request.jwt.claim.sub',guest::text,true);
  if not scenario.both_duardin then
   update public.chaotic_preview_mugic_token_wallets set remaining_tokens=1
    where lobby_id=lobby and actor_id=guest;
   perform pg_temp.expect_duardin_1x1_error(format(
    'select public.chaotic_respond_preview_duardin_1x1(%L,%s,%L)',lobby,turn,'duardin_refletir'),
    'sem fichas para reflexão');
   update public.chaotic_preview_mugic_token_wallets set remaining_tokens=2
    where lobby_id=lobby and actor_id=guest;
  end if;
  reply:=public.chaotic_respond_preview_duardin_1x1(lobby,turn,'duardin_refletir');

  if scenario.both_duardin then
   if reply->>'status' is distinct from 'awaiting_reflection'
    or reply->>'raw_damage' is distinct from (2*scenario.damage)::text
    or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=lobby)
    or (select sum(remaining_tokens) from public.chaotic_preview_mugic_token_wallets
        where lobby_id=lobby) is distinct from 4
   then raise exception 'Reflection must wait without damage or token cost: %',reply;end if;
   if public.chaotic_respond_preview_duardin_1x1(lobby,turn,'duardin_refletir') is distinct from reply
   then raise exception 'Defender did not recover pending reflection';end if;
   perform pg_temp.expect_duardin_1x1_error(format(
    'update public.chaotic_preview_mugic_token_wallets set remaining_tokens=1 where lobby_id=%L and actor_id=%L',
     lobby,guest),'reservadas');
   perform pg_temp.expect_duardin_1x1_error(format(
    'select public.chaotic_respond_preview_duardin_1x1(%L,%s,%L)',lobby,turn,'pass'),'já foi escolhida');
   perform pg_temp.expect_duardin_1x1_error(format(
    'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,%s,%L)',lobby,turn,'pass'),'sem prioridade');
   perform set_config('request.jwt.claim.sub',host::text,true);
   if pg_temp.begin_duardin_1x1(lobby,turn) is distinct from reply then
    raise exception 'Attacker did not recover pending protection';
   end if;
   perform pg_temp.expect_duardin_1x1_error(format(
    'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,%s,%L)',lobby,turn,'duardin_refletir'),
    'inválida');

   perform set_config('duardin_test.reject_ledger','on',true);
   perform pg_temp.expect_duardin_1x1_error(format(
    'select public.chaotic_respond_preview_duardin_1x1_reflection(%L,%s,%L)',lobby,turn,scenario.counter_choice),
    'Falha sintética');
   perform set_config('duardin_test.reject_ledger','off',true);
   if (select sum(remaining_tokens) from public.chaotic_preview_mugic_token_wallets where lobby_id=lobby)<>4
    or (select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=lobby)<>140
    or exists(select 1 from chaotic_internal.duardin_1x1_reflections where lobby_id=lobby)
    or exists(select 1 from public.chaotic_preview_hp_events where lobby_id=lobby)
    or not exists(select 1 from public.chaotic_preview_duardin_1x1_reactions
                   where lobby_id=lobby and awaiting_reflection and receipt is null)
   then raise exception 'Terminal failure left partial writes';end if;

   reply:=public.chaotic_respond_preview_duardin_1x1_reflection(lobby,turn,scenario.counter_choice);
   if public.chaotic_respond_preview_duardin_1x1_reflection(lobby,turn,scenario.counter_choice) is distinct from reply
    or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=lobby and actor_id=host)
       is distinct from (case when scenario.counter_choice='duardin_proteger' then 1 else 2 end)
   then raise exception 'Reflected protection cost or replay mismatch: %',reply;end if;
   perform set_config('request.jwt.claim.sub',guest::text,true);
  end if;

  stored:=public.chaotic_respond_preview_duardin_1x1(lobby,turn,'duardin_refletir');
  if reply is distinct from stored then raise exception 'Defender lost the settled reflection';end if;
  perform set_config('request.jwt.claim.sub',host::text,true);
  if pg_temp.begin_duardin_1x1(lobby,turn) is distinct from reply then
   raise exception 'Attacker lost the settled reflection';
  end if;
  expected_winner:=case scenario.outcome when 'attacker_won' then host when 'defender_won' then guest end;
  if reply->>'status' is distinct from 'settled'
   or reply->>'hp_after' is distinct from scenario.defender_hp::text
   or reply->>'attacker_hp_after' is distinct from scenario.attacker_hp::text
   or reply->>'reflected_raw_damage' is distinct from (2*scenario.damage)::text
   or reply->>'training_outcome' is distinct from scenario.outcome
   or reply->>'training_winner_id' is distinct from expected_winner::text
   or reply->>'official_hp_changed' is distinct from 'false'
   or (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=lobby and actor_id=guest)
      is distinct from 0
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=lobby and actor_id=guest)
      is distinct from scenario.defender_hp
   or (select hp_remaining from public.chaotic_preview_hp_wallets where lobby_id=lobby and actor_id=host)
      is distinct from scenario.attacker_hp
   or (select count(*) from public.chaotic_preview_hp_events where lobby_id=lobby and indicative_damage=scenario.damage)<>1
   or (select count(*) from chaotic_internal.duardin_1x1_reflections
        where lobby_id=lobby and raw_damage=2*scenario.damage and target_instance_id='host-unit')<>1
   or (select status from public.chaotic_match_turns where lobby_id=lobby)
      is distinct from (case when scenario.outcome is null then 'active' else 'finished' end)
  then raise exception 'Reflection outcome mismatch: case %, receipt %',scenario,reply;end if;
  if scenario.outcome is not null and not exists(
   select 1 from chaotic_internal.duardin_1x1_outcomes
   where lobby_id=lobby and winner_id is not distinct from expected_winner
    and attacker_knocked_out=(scenario.attacker_hp=0) and defender_knocked_out=(scenario.defender_hp=0)
  ) then raise exception 'Terminal knockout evidence incomplete: %',reply;end if;
 end loop;
end;
$reflection$;

set local role authenticated;
do $test$
declare lobby constant uuid:='d1700000-0000-4000-8000-000000000001';
begin
 perform set_config('request.jwt.claim.sub','d1700000-0000-4000-8000-000000000013',true);
 if exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=lobby)
 then raise exception 'Third-party user can read reaction state';end if;
 perform set_config('request.jwt.claim.sub','d1700000-0000-4000-8000-000000000012',true);
 if not exists(select 1 from public.chaotic_preview_duardin_1x1_reactions where lobby_id=lobby and turn_no=1)
 then raise exception 'Defender cannot recover reaction state after reconnect';end if;
end;
$test$;
reset role;

rollback;
select 'PASS: 1x1 protection and reflection, all knockout outcomes, replay, Burst, ownership/DNA and legacy cards' as result;
\endif
