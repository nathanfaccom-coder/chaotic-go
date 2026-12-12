-- Run on a disposable database after the capture release bundle.
begin;

create function pg_temp.expect_duardin_paused(query text)
returns void language plpgsql as $test$
begin
 begin
  execute query;
 exception when raise_exception then
  if sqlerrm='Captura de Duardin temporariamente suspensa' then return;end if;
  raise;
 end;
 raise exception 'Expected Duardin capture to be paused';
end;
$test$;

do $test$
declare
 owner uuid:=gen_random_uuid();
 active_map uuid:=gen_random_uuid();
 ready_map uuid:=gen_random_uuid();
 ready_scanner uuid:=gen_random_uuid();
 pending_receipt uuid:=gen_random_uuid();
 redeemed_receipt uuid:=gen_random_uuid();
 fresh uuid:=gen_random_uuid();
 press uuid:=gen_random_uuid();
 expiry timestamptz:=now()+interval '1 hour';
 scan jsonb;
 settled jsonb;
 pending_card jsonb;
 redeemed jsonb;
 claimed jsonb;
begin
 if (select enabled from chaotic_internal.duardin_capture_control where singleton) is distinct from false
 then raise exception 'The bundle must commit with capture paused';end if;
 if has_table_privilege('authenticated','chaotic_internal.duardin_capture_control','UPDATE')
  or has_table_privilege('service_role','chaotic_internal.duardin_capture_control','UPDATE')
  or has_function_privilege('authenticated','chaotic_internal.issue_duardin_capture(uuid,uuid,timestamptz)','EXECUTE')
  or has_function_privilege('service_role','chaotic_internal.issue_duardin_capture(uuid,uuid,timestamptz)','EXECUTE')
 then raise exception 'An exposed role can bypass capture admission';end if;
 insert into auth.users(id) values(owner);

 set local role service_role;
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_allow_duardin_map_encounter(%L,%L,%L,0,0)',fresh,owner,expiry));
 reset role;
 update chaotic_internal.duardin_capture_control set enabled=true where singleton;
 set local role service_role;
 perform public.chaotic_allow_duardin_map_encounter(ready_map,owner,expiry,0,0);
 perform public.chaotic_allow_duardin_map_encounter(active_map,owner,expiry,0,0);
 perform public.chaotic_allow_duardin_scanner(ready_scanner,owner,expiry);
 perform public.chaotic_authorize_duardin_capture(pending_receipt,owner,expiry);
 perform public.chaotic_authorize_duardin_capture(redeemed_receipt,owner,expiry);
 reset role;
 set local role authenticated;
 perform set_config('request.jwt.claim.sub',owner::text,true);
 scan:=public.chaotic_begin_duardin_map_encounter(active_map,0,0);
 pending_card:=public.chaotic_preview_duardin_capture(pending_receipt)->'card';
 redeemed:=public.chaotic_claim_duardin_capture(redeemed_receipt);
 reset role;

 update chaotic_internal.duardin_capture_control set enabled=false where singleton;
 set local role service_role;
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_allow_duardin_scanner(%L,%L,%L)',fresh,owner,expiry));
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_allow_duardin_map_encounter(%L,%L,%L,0,0)',fresh,owner,expiry));
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_authorize_duardin_capture(%L,%L,%L)',fresh,owner,expiry));
 if public.chaotic_authorize_duardin_capture(pending_receipt,owner,expiry) is distinct from pending_receipt
 then raise exception 'An authorized receipt could not be retried';end if;
 reset role;

 set local role authenticated;
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_begin_duardin_map_encounter(%L,0,0)',ready_map));
 perform pg_temp.expect_duardin_paused(format('select public.chaotic_begin_duardin_scanner(%L)',ready_scanner));
 if public.chaotic_list_duardin_map_encounters() is distinct from jsonb_build_array(
  jsonb_build_object('encounter_id',active_map,'latitude',0,'longitude',0,'status','active'))
  or public.chaotic_begin_duardin_map_encounter(active_map,null,null)-'server_time' is distinct from scan-'server_time'
 then raise exception 'The pause changed an active scan or exposed a new marker';end if;
 if public.chaotic_claim_duardin_capture(redeemed_receipt) is distinct from redeemed
  or public.chaotic_claim_duardin_capture(pending_receipt)->'card' is distinct from pending_card
 then raise exception 'The pause changed an already issued card or its DNA';end if;
 reset role;

 -- Position the fixture on its last eligible frame using the real scan RPC.
 update chaotic_internal.duardin_scanner_encounters e set started_at=clock_timestamp()-interval '8 seconds',
  hit_targets='{0,1,2}',frames=jsonb_set(e.frames,'{19}',e.targets->3) where encounter_id=active_map;
 set local role authenticated;
 settled:=public.chaotic_scan_duardin_frame(active_map,press,19);
 if settled->>'status' is distinct from 'won'
  or public.chaotic_scan_duardin_frame(active_map,press,19) is distinct from settled
  or public.chaotic_list_duardin_map_encounters() #>> '{0,status}' is distinct from 'won'
 then raise exception 'An admitted scan did not finish and replay during the pause';end if;
 claimed:=public.chaotic_claim_duardin_capture(active_map);
 if claimed->>'claimed_at' is null or public.chaotic_claim_duardin_capture(active_map) is distinct from claimed
  or public.chaotic_list_duardin_map_encounters() is distinct from '[]'::jsonb
 then raise exception 'The admitted capture was not saved exactly once';end if;
 reset role;

 if exists(select 1 from chaotic_internal.duardin_capture_receipts where capture_id=fresh)
  or exists(select 1 from chaotic_internal.duardin_scanner_encounters where encounter_id=fresh
    or (encounter_id in (ready_map,ready_scanner) and started_at is not null))
  or (select jsonb_array_length(data) from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from 3
 then raise exception 'A paused request mutated capture state or duplicated a card';end if;

 update chaotic_internal.duardin_capture_control set enabled=true where singleton;
 set local role authenticated;
 if public.chaotic_list_duardin_map_encounters() #>> '{0,encounter_id}' is distinct from ready_map::text
  or public.chaotic_begin_duardin_map_encounter(ready_map,0,0)->>'status' is distinct from 'active'
 then raise exception 'Reopening capture did not restore a still-valid marker';end if;
 reset role;
end;
$test$;

select 'PASS: capture paused at install and recovery, admitted scans and claims settled exactly once, and reopening recovered eligible markers';
rollback;
