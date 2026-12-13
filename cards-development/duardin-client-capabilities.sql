-- Install only at the end of the complete Duardin release transaction.
begin;

create function public.chaotic_get_duardin_client_capabilities()
returns jsonb language sql stable security invoker set search_path=''
as $fn$
 select case when (select auth.uid()) is not null then jsonb_build_object('protocol',1,'explicit_defense_1x1',true) end;
$fn$;
revoke all on function public.chaotic_get_duardin_client_capabilities() from public,anon,authenticated,service_role;
grant execute on function public.chaotic_get_duardin_client_capabilities() to authenticated;

commit;
