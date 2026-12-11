-- Only for the isolated training database.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

create function pg_temp.prepare_3x3_bomb_poison(
 r uuid,h uuid,g uuid,guest_terminal boolean default true,host_terminal boolean default true,
 leader_slots integer default null,holder_hp integer default 15,source_energy integer default 25
) returns void language plpgsql as $setup$
declare
 hit public.chaotic_preview_3x3_training_damage_events;
begin
 perform pg_temp.prepare_3x3_bomb_viper(r,h,g,hp=>holder_hp,hp_att=>source_energy,
  terminal=>guest_terminal,attacker_terminal=>host_terminal,host_leader_slot=>leader_slots);
 hit:=public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 if hit.hp_after is distinct from holder_hp-10 or not exists(
  select 1 from public.chaotic_preview_3x3_poison_statuses where lobby_id=r and actor_id=g and source_turn=1
 ) then raise exception 'The paid Viper must arm the Bomb and leave a verified poison origin';end if;
 perform public.chaotic_pass_turn(r,1);
 perform set_config('request.jwt.claim.sub',g::text,true);
end;
$setup$;

\if :{?bomb_poison_red}
do $red$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 response public.chaotic_match_turns;
begin
 perform pg_temp.prepare_3x3_bomb_poison(r,h,g);
 response:=public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}');
 if response.status='finished'
  and exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r and viper_source_turn=1)
  and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
 then raise exception 'RED: o veneno pago nocauteou o portador da Bomba revelada, mas registrou vitória antes da explosão';end if;
 if response.status is distinct from 'active' or response.turn_no is distinct from 2
  or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r and owner_id=g)
 then raise exception 'Unexpected mismatch before the poison Bomb window: %',row_to_json(response);end if;
end;
$red$;
\else
\if :{?bomb_poison_concurrency}
select pg_temp.prepare_3x3_bomb_poison(:'lobby',:'host',:'guest',guest_terminal=>false,host_terminal=>false);
commit;
\else
do $cases$
declare
 r uuid;
 h uuid;
 g uuid;
 s record;
 response public.chaotic_match_turns;
 result public.chaotic_preview_3x3_training_outcomes;
 receipt jsonb;
begin
 for s in select * from (values
  ('draw',true,true,null::integer,15,'pass','pass'),
  ('protected-blast',true,true,4,15,'pass','duardin_proteger'),
  ('resume',false,false,null,15,'pass','pass'),
  ('protected-tick',true,true,null,15,'duardin_proteger',null),
  ('survived-tick',true,true,null,20,'pass',null)
 ) v(scenario,guest_terminal,host_terminal,leader_slots,holder_hp,tick_choice,blast_choice)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.prepare_3x3_bomb_poison(r,h,g,s.guest_terminal,s.host_terminal,s.leader_slots,s.holder_hp);
  response:=public.chaotic_pass_turn_with_duardin_106(r,2,jsonb_build_object('4',s.tick_choice));
  if response is distinct from public.chaotic_pass_turn_with_duardin_106(r,2,jsonb_build_object('4',s.tick_choice))
  then raise exception 'A retry changed the poison receipt: %',s.scenario;end if;
  if s.blast_choice is null then
   if response.turn_no<>3 or response.status<>'active'
    or exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending where lobby_id=r)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
      where lobby_id=r and actor_id=g and position=4)<>5
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
      where lobby_id=r and actor_id=g and position=4)<>2-(s.tick_choice='duardin_proteger')::integer
   then raise exception 'A protected or nonlethal tick triggered the Bomb or changed the token balance: %',s;end if;
   continue;
  end if;
  if response.status<>'active' or response.turn_no<>2 or response.current_player<>g
   or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
   or exists(select 1 from public.chaotic_match_events where lobby_id=r and turn_no=3 and event_type='pass')
   or exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=r and turn_no=2)
   or not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending
     where lobby_id=r and turn_no=2 and owner_id=g and poison_source_turn=1 and poison_tick_position=4)
   or not exists(select 1 from chaotic_internal.duardin_106_poison_ticks
     where lobby_id=r and turn_no=2 and position=4 and hp_before=5 and hp_after=0 and source_attacker_id=h)
  then raise exception 'The original paid-tick evidence must pause the result and pass: %',s;end if;
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_continue_preview_3x3_bomb_205_turn(%L,2)',r),'Conclua o efeito');
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,'{"4":"duardin_proteger"}'),'já liquidada');
  perform public.chaotic_target_preview_3x3_bomb_205(r,2,h,4,1);
  perform set_config('request.jwt.claim.sub',h::text,true);
  perform pg_temp.expect_3x3_bomb_error(format(
   'select public.chaotic_continue_preview_3x3_bomb_205_turn(%L,2)',r),'Nenhuma passagem suspensa');
  receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,s.blast_choice);
  if receipt is distinct from public.chaotic_respond_preview_3x3_bomb_205(r,2,1,s.blast_choice)
  then raise exception 'Duplicate explosion changed its result';end if;
  perform set_config('request.jwt.claim.sub',g::text,true);
  if s.scenario='resume' then
   if not public.chaotic_get_preview_3x3_bomb_205(r) @> '{"status":"settled","resume_pass":true}'
    or response is distinct from public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}')
   then raise exception 'A reconnected victim lost the paused end-of-turn action';end if;
   response:=public.chaotic_continue_preview_3x3_bomb_205_turn(r,2);
   if response.turn_no<>3 or response.current_player<>h or response.status<>'active'
    or response is distinct from public.chaotic_continue_preview_3x3_bomb_205_turn(r,2)
    or response is distinct from public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}')
    or (select count(*) from chaotic_internal.duardin_106_poison_ticks where lobby_id=r and turn_no=2)<>1
    or (select count(*) from public.chaotic_match_events where lobby_id=r and turn_no=3 and event_type='pass')<>1
   then raise exception 'The resumed pass repeated ticks or did not advance exactly once';end if;
  else
   select * into result from public.chaotic_preview_3x3_training_outcomes where lobby_id=r;
   response:=public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}');
   if result.decided_turn is distinct from 2 or result.evidence_contact_turn is distinct from 1
    or result.bomb_205_source_turn is distinct from 1 or result.bomb_205_blast_no is distinct from 1::smallint
    or result.viper_source_turn is not null or result.duardin_reflection or response.status<>'finished'
    or receipt->>'draw' is distinct from (s.scenario='draw')::text
    or result.winner_id is distinct from (case when s.scenario='protected-blast' then h end)
   then raise exception 'Terminal poison Bomb outcome lost its provenance or replay: % / %',row_to_json(result),receipt;end if;
  end if;
 end loop;
end;
$cases$;

do $chained_poison_bomb$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 receipt jsonb;
begin
 perform pg_temp.prepare_3x3_bomb_poison(r,h,g,guest_terminal=>false);
 perform pg_temp.prepare_3x3_second_viper(r,h,g,host_hp=>15);
 perform public.chaotic_pass_turn_with_duardin_106(r,2,'{"4":"pass"}');
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,h,4,1);
 perform set_config('request.jwt.claim.sub',h::text,true);
 receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,1,'pass');
 if receipt->>'next_blast_no' is distinct from '2' or receipt->>'hp_after' is distinct from '0'
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'A second revealed Bomb was not opened after lethal poison and blast';end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,2,g,5,2);
 receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,2,2,'pass');
 if receipt->>'winner_id' is distinct from g::text or receipt->>'hp_after' is distinct from '15'
  or not exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r
     and decided_turn=2 and bomb_205_blast_no=2 and bomb_205_source_turn=1 and evidence_contact_turn=1)
 then raise exception 'The second genuine Bomb lost its original poison evidence';end if;
end;
$chained_poison_bomb$;

create function pg_temp.reject_poison_bomb_pending() returns trigger language plpgsql as $trigger$
begin
 if new.poison_tick_position is not null then raise exception 'Falha sintética ao abrir a Bomba após o veneno';end if;
 return new;
end;
$trigger$;
create trigger test_reject_poison_bomb_pending before insert on chaotic_internal.duardin_3x3_bomb_205_pending
 for each row execute function pg_temp.reject_poison_bomb_pending();
do $rollback$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
begin
 perform pg_temp.prepare_3x3_bomb_poison(r,h,g);
 perform pg_temp.expect_3x3_bomb_error(format(
  'select public.chaotic_pass_turn_with_duardin_106(%L,2,%L)',r,'{"4":"pass"}'),'Falha sintética');
 if (select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=r and actor_id=g and position=4)<>5
  or exists(select 1 from chaotic_internal.duardin_106_poison_turns where lobby_id=r)
  or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=r)
 then raise exception 'Failed Bomb opening left poisoned HP, a receipt or a result committed';end if;
end;
$rollback$;
set constraints all immediate;
select 'PASS: 7 cases for a poison-triggered Bomb, chained reveal, protected ticks, original provenance, rollback and resume' as result;
\endif
\endif
\if :{?bomb_poison_concurrency}
\else
rollback;
\endif
