-- Run only in disposable PostgreSQL after duardin-scanner-map.sql.
\if :{?duardin_map_red}
do $red$
begin
 if to_regprocedure('public.chaotic_list_duardin_map_encounters()') is null then
  raise exception 'RED: o radar não consegue buscar o encontro autorizado de Duardin';
 end if;
end;
$red$;
\else
begin;

create function pg_temp.expect_map_error(query text,message text)
returns void language plpgsql as $test$
begin
 begin
  execute query;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return; end if;
  raise;
 end;
 raise exception 'Expected error (%): %',message,query;
end;
$test$;

do $map$
declare
 owner uuid:=gen_random_uuid();
 outsider uuid:=gen_random_uuid();
 encounter uuid:=gen_random_uuid();
 unlocated uuid:=gen_random_uuid();
 expired uuid:=gen_random_uuid();
 expiry timestamptz:=statement_timestamp()+interval '1 hour';
 started jsonb;
 snapshot jsonb;
begin
 insert into auth.users(id) values(owner),(outsider);
 if has_function_privilege('authenticated','public.chaotic_allow_duardin_map_encounter(uuid,uuid,timestamptz,double precision,double precision)','execute')
  or has_function_privilege('authenticated','chaotic_internal.chaotic_begin_duardin_scanner(uuid,boolean)','execute')
  or has_function_privilege('anon','public.chaotic_list_duardin_map_encounters()','execute')
  or has_function_privilege('anon','public.chaotic_begin_duardin_map_encounter(uuid,double precision,double precision)','execute')
 then raise exception 'Unexpected map privileges';end if;

 set local role service_role;
 if public.chaotic_allow_duardin_map_encounter(encounter,owner,expiry,0,179.999) is distinct from encounter
  or public.chaotic_allow_duardin_map_encounter(encounter,owner,expiry,0,179.999) is distinct from encounter
 then raise exception 'Marker registration changed on replay';end if;
 perform pg_temp.expect_map_error(format('select public.chaotic_allow_duardin_map_encounter(%L,%L,%L,0,179.998)',
  encounter,owner,expiry),'coordenadas diferentes');
 perform pg_temp.expect_map_error(format('select public.chaotic_allow_duardin_map_encounter(%L,%L,%L,91,0)',
  gen_random_uuid(),owner,expiry),'Coordenadas inválidas');
 perform public.chaotic_allow_duardin_scanner(unlocated,owner,expiry);
 perform public.chaotic_allow_duardin_map_encounter(expired,owner,expiry,90,180);
 reset role;
 update chaotic_internal.duardin_scanner_encounters set available_until=statement_timestamp()-interval '1 second'
  where encounter_id=expired;

 set local role authenticated;
 perform set_config('request.jwt.claim.sub',outsider::text,true);
 if public.chaotic_list_duardin_map_encounters() is distinct from '[]'::jsonb
 then raise exception 'An outsider could list another player''s marker';end if;
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,0,179.999)',encounter),'não autorizado');
 perform set_config('request.jwt.claim.sub',owner::text,true);
 if public.chaotic_list_duardin_map_encounters() is distinct from
  jsonb_build_array(jsonb_build_object('encounter_id',encounter,'latitude',0,'longitude',179.999,'status','ready'))
 then raise exception 'The radar did not show exactly the authorized, available marker';end if;
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_scanner(%L)',encounter),'radar');
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,0,0)',unlocated),'não autorizado');
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,90,180)',expired),'expirado');
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,null,null)',encounter),'posição GPS');
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,%L,0)',encounter,'NaN'),'posição GPS');
 perform pg_temp.expect_map_error(format('select public.chaotic_begin_duardin_map_encounter(%L,0,-179.991)',encounter),'1000 m');
 if public.chaotic_list_duardin_map_encounters() #>> '{0,status}' is distinct from 'ready'
 then raise exception 'The rejected start changed the encounter';end if;

 -- About 990 m across the antimeridian, inside the existing radar circle.
 started:=public.chaotic_begin_duardin_map_encounter(encounter,0,-179.9921);
 snapshot:=public.chaotic_begin_duardin_map_encounter(encounter,null,null);
 if started-'server_time' is distinct from snapshot-'server_time'
  or started->>'status' is distinct from 'active'
  or public.chaotic_list_duardin_map_encounters() #>> '{0,status}' is distinct from 'active'
 then raise exception 'Reloading did not recover the same active scanner';end if;
 raise notice 'PASS: owner, map grant, expired grant, bypass, GPS, distance and active replay';

 reset role;
 -- Arrange the last alignment and use the real scan RPC to issue the receipt.
 update chaotic_internal.duardin_scanner_encounters e set started_at=clock_timestamp()-interval '8 seconds',
  hit_targets='{0,1,2}',frames=jsonb_set(e.frames,'{19}',e.targets->3) where encounter_id=encounter;
 set local role authenticated;
 snapshot:=public.chaotic_scan_duardin_frame(encounter,gen_random_uuid(),19);
 if snapshot->>'status' is distinct from 'won'
  or public.chaotic_begin_duardin_map_encounter(encounter,null,null)->>'status' is distinct from 'won'
  or public.chaotic_list_duardin_map_encounters() #>> '{0,status}' is distinct from 'won'
 then raise exception 'Reloading did not expose the same unclaimed win';end if;
 perform public.chaotic_claim_duardin_capture(encounter);
 if public.chaotic_list_duardin_map_encounters() is distinct from '[]'::jsonb
 then raise exception 'A claimed encounter remained on the map';end if;
 raise notice 'PASS: winning scan, DNA recovery and claimed marker removal';
 reset role;
 delete from chaotic_internal.duardin_capture_receipts where capture_id=encounter;
 update chaotic_internal.duardin_scanner_encounters set won_at=null,
  started_at=clock_timestamp()-interval '11 seconds' where encounter_id=encounter;
 set local role authenticated;
 if public.chaotic_list_duardin_map_encounters() is distinct from '[]'::jsonb
  or public.chaotic_begin_duardin_map_encounter(encounter,null,null)->>'status' is distinct from 'expired'
 then raise exception 'A timed-out scanner was revived or remained on the map';end if;
 raise notice 'PASS: timed-out scanner is hidden and cannot start again';
 reset role;
end;
$map$;
rollback;
\endif
