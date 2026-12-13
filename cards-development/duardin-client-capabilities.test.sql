-- Run on the isolated database immediately after the complete release.
begin;

do $test$
begin
 if has_function_privilege('anon','public.chaotic_get_duardin_client_capabilities()','EXECUTE')
  or has_function_privilege('service_role','public.chaotic_get_duardin_client_capabilities()','EXECUTE')
  or has_function_privilege('anon','public.chaotic_begin_preview_duardin_1x1(uuid,integer)','EXECUTE')
  or not has_function_privilege('authenticated','public.chaotic_begin_preview_duardin_1x1(uuid,integer)','EXECUTE')
 then raise exception 'Unexpected access to the Duardin client protocol';end if;
 if (select enabled from chaotic_internal.duardin_capture_control where singleton) is distinct from false
 then raise exception 'Expected paused admission after installation';end if;
 set local role authenticated;
 if public.chaotic_get_duardin_client_capabilities() is not null
 then raise exception 'The Duardin protocol requires a session';end if;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 if public.chaotic_get_duardin_client_capabilities() is distinct from '{"protocol":1,"explicit_defense_1x1":true}'::jsonb
 then raise exception 'A paused release must keep its client protocol available';end if;
 reset role;
end;
$test$;

select 'PASS: the complete protocol requires authentication and remains available while admission is paused';
rollback;
