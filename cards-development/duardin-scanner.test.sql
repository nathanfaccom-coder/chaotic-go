-- Run only in a disposable PostgreSQL training database.
\if :{?duardin_scanner_red}
do $red$
begin
 if to_regprocedure('public.chaotic_scan_duardin_frame(uuid,uuid,integer)') is null
 then raise exception 'RED: nenhum RPC valida os acertos e o prazo do scanner de Duardin';end if;
end;
$red$;
\else
begin;

create function pg_temp.seek_duardin_scanner_frame(encounter uuid,frame integer)
returns void language sql as $seek$
 update chaotic_internal.duardin_scanner_encounters
 set started_at=clock_timestamp()-(frame*400+20)*interval '1 millisecond' where encounter_id=encounter
$seek$;

\if :{?duardin_scanner_race}
insert into auth.users(id) values(:'owner');
set local role service_role;
select public.chaotic_allow_duardin_scanner(:'encounter',:'owner',statement_timestamp()+interval '1 hour');
reset role;
select set_config('request.jwt.claim.sub',:'owner',true);
select public.chaotic_begin_duardin_scanner(:'encounter');
-- The race starts with three established hits and one remaining alignment.
update chaotic_internal.duardin_scanner_encounters e set hit_targets='{0,1,2}',
 frames=jsonb_set(e.frames,'{19}',e.targets->3) where e.encounter_id=:'encounter';
commit;
\else
create function pg_temp.expect_duardin_scanner_error(statement text,message text)
returns void language plpgsql as $check$
begin
 begin
  execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected error (%): %',message,statement;
end;
$check$;

create function pg_temp.fail_scanner_capture_receipt() returns trigger language plpgsql as $trigger$
begin
 if current_setting('duardin_test.fail_scanner_capture',true)='on'
 then raise exception 'Falha sintética no recibo do scanner';end if;
 return new;
end;
$trigger$;
create trigger test_fail_scanner_capture before insert on chaotic_internal.duardin_capture_receipts
 for each row execute function pg_temp.fail_scanner_capture_receipt();

do $scanner$
declare
 owner uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); encounter uuid:=gen_random_uuid();
 expiry timestamptz:=statement_timestamp()+interval '1 hour'; request_id uuid; seen jsonb; state jsonb;
 final_press uuid; result jsonb; dna jsonb; stored jsonb; frames integer[]:=array[2,7,13,19]; frame integer;
begin
 insert into auth.users(id) values(owner),(outsider);
 if has_function_privilege('authenticated','public.chaotic_allow_duardin_scanner(uuid,uuid,timestamptz)','execute')
  or has_function_privilege('anon','public.chaotic_begin_duardin_scanner(uuid)','execute')
  or has_function_privilege('anon','public.chaotic_scan_duardin_frame(uuid,uuid,integer)','execute')
  or has_table_privilege('authenticated','chaotic_internal.duardin_scanner_encounters','select,insert,update,delete')
  or has_table_privilege('authenticated','chaotic_internal.duardin_scanner_presses','select,insert,update,delete')
 then raise exception 'Unexpected scanner privileges';end if;

 set local role service_role;
 if public.chaotic_allow_duardin_scanner(encounter,owner,expiry) is distinct from encounter
  or public.chaotic_allow_duardin_scanner(encounter,owner,expiry) is distinct from encounter
 then raise exception 'Encounter authorization changed on replay';end if;
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_allow_duardin_scanner(%L,%L,%L)',
  encounter,outsider,expiry),'dados diferentes');
 reset role;

 set local role authenticated;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_begin_duardin_scanner(%L)',encounter),'não autorizado');
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,0)',
  encounter,gen_random_uuid()),'não autorizado');
 perform set_config('request.jwt.claim.sub',owner::text,true);
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,0)',
  encounter,gen_random_uuid()),'não iniciado');
 seen:=public.chaotic_begin_duardin_scanner(encounter);
 state:=public.chaotic_begin_duardin_scanner(encounter);
 if seen-'server_time' is distinct from state-'server_time'
  or not seen @> '{"status":"active","frame_ms":400,"duration_ms":10000,"hits":[]}'::jsonb
  or jsonb_array_length(seen->'targets')<>4 or jsonb_array_length(seen->'frames')<>25
 then raise exception 'Starting a second time changed the schedule or deadline: %',seen;end if;
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_claim_duardin_capture(%L)',encounter),'não autorizada');
 reset role;

 if exists(select 1 from jsonb_array_elements(seen->'targets') target
  where not exists(select 1 from unnest(frames) f where seen->'frames'->f=target.value and seen->'frames'->(f+1)=target.value))
 then raise exception 'The scanner omitted guaranteed alignment windows';end if;
 update chaotic_internal.duardin_scanner_encounters set frames=jsonb_set(chaotic_internal.duardin_scanner_encounters.frames,
  '{0}','{"x":10,"y":10}') where encounter_id=encounter;
 perform pg_temp.seek_duardin_scanner_frame(encounter,0);
 set local role authenticated;
 request_id:=gen_random_uuid();
 result:=public.chaotic_scan_duardin_frame(encounter,request_id,0);
 if not result @> '{"status":"active","hits":[]}'::jsonb
  or public.chaotic_scan_duardin_frame(encounter,request_id,0) is distinct from result
 then raise exception 'A miss or its replay changed target progress: %',result;end if;
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,1)',
  encounter,request_id),'outro quadro');
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,0)',
  encounter,gen_random_uuid()),'já registrado');
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,24)',
  encounter,gen_random_uuid()),'fora da janela');
 reset role;

 for step in 1..3 loop
  frame:=frames[step];
  perform pg_temp.seek_duardin_scanner_frame(encounter,frame);
  set local role authenticated;
  result:=public.chaotic_scan_duardin_frame(encounter,gen_random_uuid(),frame);
  if result->>'status'<>'active' or jsonb_array_length(result->'hits')<>step
  then raise exception 'Four different targets are required: %',result;end if;
  reset role;
 end loop;
 if exists(select 1 from chaotic_internal.duardin_capture_receipts where capture_id=encounter)
 then raise exception 'The scanner issued DNA before the fourth hit';end if;

 final_press:=gen_random_uuid();
 perform pg_temp.seek_duardin_scanner_frame(encounter,19);
 set local role authenticated;
 perform set_config('duardin_test.fail_scanner_capture','on',true);
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,19)',
  encounter,final_press),'Falha sintética');
 perform set_config('duardin_test.fail_scanner_capture','off',true);
 reset role;
 if exists(select 1 from chaotic_internal.duardin_scanner_presses p where p.encounter_id=encounter and p.frame=19)
  or exists(select 1 from chaotic_internal.duardin_scanner_encounters where encounter_id=encounter
   and (won_at is not null or cardinality(hit_targets)<>3))
 then raise exception 'A failed DNA receipt left the scanner partially settled';end if;

 perform pg_temp.seek_duardin_scanner_frame(encounter,19);
 set local role authenticated;
 result:=public.chaotic_scan_duardin_frame(encounter,final_press,19);
 if not result @> '{"status":"won","hits":[0,1,2,3]}'::jsonb
  or public.chaotic_scan_duardin_frame(encounter,final_press,19) is distinct from result
  or public.chaotic_begin_duardin_scanner(encounter)->>'status' is distinct from 'won'
 then raise exception 'Winning scan did not recover its state: %',result;end if;
 dna:=public.chaotic_preview_duardin_capture(encounter);
 if dna->>'claimed_at' is not null
  or exists(select 1 from public.chaotic_game_nodes where user_id=owner and node_path='album')
 then raise exception 'The scan stored the card before Guardar';end if;
 stored:=public.chaotic_claim_duardin_capture(encounter);
 if stored->'card' is distinct from dna->'card'
  or public.chaotic_claim_duardin_capture(encounter) is distinct from stored
  or (select data from public.chaotic_game_nodes where user_id=owner and node_path='album')
     is distinct from jsonb_build_array(stored->'card')
 then raise exception 'Guardar lost the emitted DNA or added duplicate cards';end if;
 reset role;
end;
$scanner$;

do $timeout$
declare owner uuid:=gen_random_uuid(); encounter uuid:=gen_random_uuid(); stale uuid:=gen_random_uuid();
begin
 insert into auth.users(id) values(owner);
 perform public.chaotic_allow_duardin_scanner(encounter,owner,statement_timestamp()+interval '1 hour');
 perform public.chaotic_allow_duardin_scanner(stale,owner,statement_timestamp()+interval '1 hour');
 update chaotic_internal.duardin_scanner_encounters set available_until=statement_timestamp()-interval '1 second'
  where encounter_id=stale;
 perform set_config('request.jwt.claim.sub',owner::text,true);
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_begin_duardin_scanner(%L)',stale),'expirado');
 perform public.chaotic_begin_duardin_scanner(encounter);
 perform pg_temp.seek_duardin_scanner_frame(encounter,25);
 perform pg_temp.expect_duardin_scanner_error(format('select public.chaotic_scan_duardin_frame(%L,%L,24)',
  encounter,gen_random_uuid()),'Tempo do scanner expirado');
 if public.chaotic_begin_duardin_scanner(encounter)->>'status' is distinct from 'expired'
  or exists(select 1 from chaotic_internal.duardin_capture_receipts where capture_id=encounter)
 then raise exception 'An expired scanner re-opened or issued DNA';end if;
end;
$timeout$;

select 'PASS: authorized scanner, frames and deadline, four hits, rollback, reconnect and one redeemed DNA receipt' as result;
rollback;
\endif
\endif
